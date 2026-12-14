import AppKit
import ServiceManagement

class PreferencesWindowController: NSWindowController, NSTableViewDelegate, NSTableViewDataSource {

    private var tableView: NSTableView!
    private var snippets: [Snippet] { SnippetStore.shared.snippets }

    static func show() {
        let wc = PreferencesWindowController()
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    override func showWindow(_ sender: Any?) {
        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 500),
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "TELite — Snippets"
            win.isReleasedWhenClosed = false
            win.center()
            self.window = win
            buildUI(in: win)
        }
        tableView.reloadData()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI(in window: NSWindow) {
        guard let contentView = window.contentView else { return }

        // Toolbar buttons
        let importBtn = NSButton(title: "Import from TextExpander…", target: self,
                                 action: #selector(importAction))
        importBtn.bezelStyle = .rounded
        importBtn.translatesAutoresizingMaskIntoConstraints = false

        let addBtn = NSButton(title: "+", target: self, action: #selector(addSnippet))
        addBtn.bezelStyle = .rounded
        addBtn.translatesAutoresizingMaskIntoConstraints = false

        let removeBtn = NSButton(title: "−", target: self, action: #selector(removeSnippet))
        removeBtn.bezelStyle = .rounded
        removeBtn.translatesAutoresizingMaskIntoConstraints = false

        // Table
        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .bezelBorder

        let tv = NSTableView()
        tv.translatesAutoresizingMaskIntoConstraints = false
        tv.delegate = self
        tv.dataSource = self
        tv.usesAlternatingRowBackgroundColors = true
        tv.rowHeight = 20
        tv.allowsMultipleSelection = false

        for (id, title, width) in [
            ("abbrev", "Abbreviation", 120),
            ("label",  "Label",        160),
            ("type",   "Type",          70),
            ("group",  "Group",        140),
            ("content","Content",      200),
        ] as [(String, String, CGFloat)] {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = width
            tv.addTableColumn(col)
        }

        scrollView.documentView = tv
        self.tableView = tv

        contentView.addSubview(scrollView)
        contentView.addSubview(importBtn)
        contentView.addSubview(addBtn)
        contentView.addSubview(removeBtn)

        NSLayoutConstraint.activate([
            importBtn.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            importBtn.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),

            addBtn.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            addBtn.trailingAnchor.constraint(equalTo: removeBtn.leadingAnchor, constant: -6),

            removeBtn.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            removeBtn.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),

            scrollView.topAnchor.constraint(equalTo: importBtn.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -10),
            scrollView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
    }

    // MARK: - NSTableViewDataSource

    func numberOfRows(in tableView: NSTableView) -> Int { snippets.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < snippets.count else { return nil }
        let s = snippets[row]
        let id = tableColumn?.identifier.rawValue ?? ""
        let text: String
        switch id {
        case "abbrev":  text = s.abbreviation
        case "label":   text = s.label
        case "type":    text = typeName(s.snippetType)
        case "group":   text = s.groupName
        case "content": text = s.content.prefix(80).replacingOccurrences(of: "\n", with: " ")
        default:        text = ""
        }
        let cell = NSTextField(labelWithString: text)
        cell.lineBreakMode = .byTruncatingTail
        return cell
    }

    private func typeName(_ t: Int) -> String {
        switch t {
        case 0: return "Plain"
        case 2: return "AppleScript"
        case 3: return "JavaScript"
        default: return "Unknown"
        }
    }

    // MARK: - Actions

    @objc private func importAction() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select a .textexpandersettings or .textexpanderbackup bundle"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let imported = try ImportController.importBundle(at: url)
                SnippetStore.shared.load(imported)
                DispatchQueue.main.async { self?.tableView.reloadData() }
                DispatchQueue.main.async {
                    self?.window?.title = "TELite — Snippets (\(imported.count) loaded)"
                }
            } catch {
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Import failed"
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
            }
        }
    }

    @objc private func addSnippet() {
        SnippetEditorWindowController.show(snippet: nil) { [weak self] newSnippet in
            guard let s = newSnippet else { return }
            SnippetStore.shared.add(s)
            self?.tableView.reloadData()
        }
    }

    @objc private func removeSnippet() {
        let row = tableView.selectedRow
        guard row >= 0, row < snippets.count else { return }
        let s = snippets[row]
        SnippetStore.shared.remove(id: s.id)
        tableView.reloadData()
    }
}

// MARK: - Simple add/edit sheet

class SnippetEditorWindowController: NSWindowController {

    private var completion: ((Snippet?) -> Void)?
    private var existingSnippet: Snippet?

    private var abbrevField = NSTextField()
    private var labelField = NSTextField()
    private var contentView2 = NSTextView()
    private var typePopup = NSPopUpButton()

    static func show(snippet: Snippet?, completion: @escaping (Snippet?) -> Void) {
        let wc = SnippetEditorWindowController()
        wc.existingSnippet = snippet
        wc.completion = completion
        wc.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    override func showWindow(_ sender: Any?) {
        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 360),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = existingSnippet == nil ? "New Snippet" : "Edit Snippet"
            win.isReleasedWhenClosed = false
            win.center()
            self.window = win
            buildForm(in: win)
            if let s = existingSnippet { populate(s) }
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildForm(in window: NSWindow) {
        guard let cv = window.contentView else { return }

        func label(_ s: String) -> NSTextField {
            let f = NSTextField(labelWithString: s)
            f.translatesAutoresizingMaskIntoConstraints = false
            return f
        }

        abbrevField.translatesAutoresizingMaskIntoConstraints = false
        abbrevField.placeholderString = "e.g. xbye"
        labelField.translatesAutoresizingMaskIntoConstraints = false
        labelField.placeholderString = "Display label (optional)"

        typePopup.translatesAutoresizingMaskIntoConstraints = false
        typePopup.addItems(withTitles: ["Plain text", "AppleScript", "JavaScript"])
        typePopup.selectItem(at: 0)

        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 440, height: 160))
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        contentView2.translatesAutoresizingMaskIntoConstraints = false
        contentView2.minSize = NSSize(width: 0, height: 160)
        contentView2.isRichText = false
        contentView2.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        scroll.documentView = contentView2

        let saveBtn = NSButton(title: "Save", target: self, action: #selector(save))
        saveBtn.bezelStyle = .rounded
        saveBtn.keyEquivalent = "\r"
        saveBtn.translatesAutoresizingMaskIntoConstraints = false

        let cancelBtn = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        cancelBtn.bezelStyle = .rounded
        cancelBtn.translatesAutoresizingMaskIntoConstraints = false

        let abbrevLabel = label("Abbreviation:")
        let labelLabel = label("Label:")
        let typeLabel = label("Type:")
        let contentLabel = label("Content / Script:")

        for v in [abbrevLabel, abbrevField, labelLabel, labelField, typeLabel,
                  typePopup, contentLabel, scroll, saveBtn, cancelBtn] {
            cv.addSubview(v)
        }

        NSLayoutConstraint.activate([
            abbrevLabel.topAnchor.constraint(equalTo: cv.topAnchor, constant: 16),
            abbrevLabel.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
            abbrevField.centerYAnchor.constraint(equalTo: abbrevLabel.centerYAnchor),
            abbrevField.leadingAnchor.constraint(equalTo: abbrevLabel.trailingAnchor, constant: 8),
            abbrevField.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),

            labelLabel.topAnchor.constraint(equalTo: abbrevLabel.bottomAnchor, constant: 10),
            labelLabel.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
            labelField.centerYAnchor.constraint(equalTo: labelLabel.centerYAnchor),
            labelField.leadingAnchor.constraint(equalTo: labelLabel.trailingAnchor, constant: 8),
            labelField.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),

            typeLabel.topAnchor.constraint(equalTo: labelLabel.bottomAnchor, constant: 10),
            typeLabel.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
            typePopup.centerYAnchor.constraint(equalTo: typeLabel.centerYAnchor),
            typePopup.leadingAnchor.constraint(equalTo: typeLabel.trailingAnchor, constant: 8),

            contentLabel.topAnchor.constraint(equalTo: typeLabel.bottomAnchor, constant: 10),
            contentLabel.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),

            scroll.topAnchor.constraint(equalTo: contentLabel.bottomAnchor, constant: 4),
            scroll.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
            scroll.heightAnchor.constraint(equalToConstant: 160),

            cancelBtn.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            cancelBtn.trailingAnchor.constraint(equalTo: saveBtn.leadingAnchor, constant: -8),
            cancelBtn.bottomAnchor.constraint(lessThanOrEqualTo: cv.bottomAnchor, constant: -12),

            saveBtn.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            saveBtn.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -16),
            saveBtn.bottomAnchor.constraint(lessThanOrEqualTo: cv.bottomAnchor, constant: -12),
        ])
    }

    private func populate(_ s: Snippet) {
        abbrevField.stringValue = s.abbreviation
        labelField.stringValue = s.label
        contentView2.string = s.content
        switch s.snippetType {
        case 2: typePopup.selectItem(at: 1)
        case 3: typePopup.selectItem(at: 2)
        default: typePopup.selectItem(at: 0)
        }
    }

    @objc private func save() {
        let abbrev = abbrevField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !abbrev.isEmpty else { return }
        let typeMap = [0, 2, 3]
        let snippet = Snippet(
            id: existingSnippet?.id ?? UUID().uuidString,
            abbreviation: abbrev,
            content: contentView2.string,
            label: labelField.stringValue.isEmpty ? abbrev : labelField.stringValue,
            caseInsensitive: true,
            snippetType: typeMap[typePopup.indexOfSelectedItem],
            groupName: existingSnippet?.groupName ?? "Manual"
        )
        window?.close()
        completion?(snippet)
    }

    @objc private func cancel() {
        window?.close()
        completion?(nil)
    }
}

// MARK: - Settings window (Open at Login, etc.)

class SettingsWindowController: NSWindowController {

    private var loginCheckbox: NSButton!

    override func showWindow(_ sender: Any?) {
        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 140),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            win.title = "TELite Settings"
            win.isReleasedWhenClosed = false
            win.center()
            self.window = win
            buildUI(in: win)
        }
        loginCheckbox?.state = openAtLoginEnabled ? .on : .off
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI(in window: NSWindow) {
        guard let cv = window.contentView else { return }

        loginCheckbox = NSButton(checkboxWithTitle: "Open at Login", target: self,
                                  action: #selector(toggleOpenAtLogin))
        loginCheckbox.translatesAutoresizingMaskIntoConstraints = false
        loginCheckbox.state = openAtLoginEnabled ? .on : .off

        let note = NSTextField(wrappingLabelWithString:
            "When enabled, TELite starts automatically each time you log in.")
        note.translatesAutoresizingMaskIntoConstraints = false
        note.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor

        cv.addSubview(loginCheckbox)
        cv.addSubview(note)

        NSLayoutConstraint.activate([
            loginCheckbox.topAnchor.constraint(equalTo: cv.topAnchor, constant: 24),
            loginCheckbox.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 20),

            note.topAnchor.constraint(equalTo: loginCheckbox.bottomAnchor, constant: 6),
            note.leadingAnchor.constraint(equalTo: cv.leadingAnchor, constant: 20),
            note.trailingAnchor.constraint(equalTo: cv.trailingAnchor, constant: -20),
        ])
    }

    @objc private func toggleOpenAtLogin() {
        let enable = loginCheckbox.state == .on
        setOpenAtLogin(enable)
        // Reflect the actual persisted state (in case registration failed)
        loginCheckbox.state = openAtLoginEnabled ? .on : .off
    }

    // MARK: - Open at Login implementation

    private var openAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        } else {
            return UserDefaults.standard.bool(forKey: "openAtLogin")
        }
    }

    private func setOpenAtLogin(_ enable: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enable {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                let alert = NSAlert()
                alert.messageText = "Could not \(enable ? "enable" : "disable") Open at Login"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        } else {
            // macOS 12: write / remove a LaunchAgent plist
            installLaunchAgent(enable)
        }
    }

    private func installLaunchAgent(_ enable: Bool) {
        let agentsDir = URL(fileURLWithPath: ("~/Library/LaunchAgents" as NSString).expandingTildeInPath)
        let plistURL  = agentsDir.appendingPathComponent("com.telite.textexpanderlite.plist")
        let fm = FileManager.default

        if !enable {
            try? fm.removeItem(at: plistURL)
            UserDefaults.standard.set(false, forKey: "openAtLogin")
            return
        }

        guard let execURL = Bundle.main.executableURL else { return }
        let plist: [String: Any] = [
            "Label": "com.telite.textexpanderlite",
            "ProgramArguments": [execURL.path],
            "RunAtLoad": true,
            "KeepAlive": false,
        ]
        try? fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist,
                                                          format: .xml, options: 0) {
            try? data.write(to: plistURL)
            UserDefaults.standard.set(true, forKey: "openAtLogin")
        }
    }
}
