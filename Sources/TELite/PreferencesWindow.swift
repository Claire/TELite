import AppKit
import ServiceManagement

// MARK: - Snippets Window

class PreferencesWindowController: NSWindowController,
                                    NSOutlineViewDelegate,
                                    NSOutlineViewDataSource,
                                    NSTextViewDelegate,
                                    NSTextFieldDelegate {

    // Left panel
    private var outlineView: NSOutlineView!
    private var filterField: NSSearchField!

    // Right panel — content
    private var contentTypePopup: NSPopUpButton!
    private var contentTextView: NSTextView!

    // Right panel — preview
    private var previewTextField: NSTextField!

    // Right panel — metadata
    private var labelField: NSTextField!
    private var abbreviationModePopup: NSPopUpButton!
    private var abbreviationField: NSTextField!

    // Data
    private var groups: [String] = []
    private var groupedSnippets: [String: [Snippet]] = [:]
    private var filterText = ""
    private var selectedSnippet: Snippet?

    // MARK: - showWindow

    override func showWindow(_ sender: Any?) {
        if window == nil { createWindow() }
        rebuildData()
        outlineView.reloadData()
        expandAllGroups()
        updateRightPanel()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func createWindow() {
        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 640),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered, defer: false
        )
        win.title = "TELite — Snippets"
        win.minSize = NSSize(width: 700, height: 460)
        win.isReleasedWhenClosed = false
        win.center()
        self.window = win
        buildUI(in: win.contentView!)
    }

    // MARK: - Data

    private func rebuildData() {
        var seen: [String] = []
        var dict: [String: [Snippet]] = [:]
        for s in SnippetStore.shared.snippets {
            guard filterText.isEmpty || matchesFilter(s) else { continue }
            let g = s.groupName.isEmpty ? "Ungrouped" : s.groupName
            if dict[g] == nil { dict[g] = []; seen.append(g) }
            dict[g]!.append(s)
        }
        groups = seen
        groupedSnippets = dict
    }

    private func matchesFilter(_ s: Snippet) -> Bool {
        let q = filterText.lowercased()
        return s.label.lowercased().contains(q)
            || s.abbreviation.lowercased().contains(q)
            || s.content.lowercased().contains(q)
    }

    private func expandAllGroups() {
        for g in groups { outlineView.expandItem(g) }
    }

    // MARK: - Build UI

    private func buildUI(in cv: NSView) {
        // Top toolbar
        let toolbar = buildToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        cv.addSubview(toolbar)

        // Thin separator below toolbar
        let toolSep = makeSep()
        cv.addSubview(toolSep)

        // Main horizontal split
        let hSplit = NSSplitView()
        hSplit.isVertical = true
        hSplit.dividerStyle = .thin
        hSplit.translatesAutoresizingMaskIntoConstraints = false
        cv.addSubview(hSplit)

        hSplit.addArrangedSubview(buildLeftPane())
        hSplit.addArrangedSubview(buildRightPane())
        hSplit.setHoldingPriority(.defaultLow + 1, forSubviewAt: 0)

        NSLayoutConstraint.activate([
            toolbar.topAnchor.constraint(equalTo: cv.topAnchor),
            toolbar.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            toolbar.heightAnchor.constraint(equalToConstant: 52),

            toolSep.topAnchor.constraint(equalTo: toolbar.bottomAnchor),
            toolSep.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            toolSep.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            toolSep.heightAnchor.constraint(equalToConstant: 1),

            hSplit.topAnchor.constraint(equalTo: toolSep.bottomAnchor),
            hSplit.leadingAnchor.constraint(equalTo: cv.leadingAnchor),
            hSplit.trailingAnchor.constraint(equalTo: cv.trailingAnchor),
            hSplit.bottomAnchor.constraint(equalTo: cv.bottomAnchor),
        ])

        DispatchQueue.main.async { hSplit.setPosition(300, ofDividerAt: 0) }
    }

    // MARK: Toolbar

    private func buildToolbar() -> NSView {
        let bar = NSView()

        func toolItem(sfSymbol: String, label: String, action: Selector) -> NSView {
            let img = NSImage(systemSymbolName: sfSymbol, accessibilityDescription: label)
            let btn = NSButton(image: img ?? NSImage(), target: self, action: action)
            btn.bezelStyle = .texturedRounded
            btn.imageScaling = .scaleProportionallyDown
            btn.toolTip = label
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.widthAnchor.constraint(equalToConstant: 28).isActive = true
            btn.heightAnchor.constraint(equalToConstant: 26).isActive = true

            let lbl = NSTextField(labelWithString: label)
            lbl.font = .systemFont(ofSize: 9)
            lbl.alignment = .center
            lbl.translatesAutoresizingMaskIntoConstraints = false

            let stack = NSStackView(views: [btn, lbl])
            stack.orientation = .vertical
            stack.spacing = 2
            stack.alignment = .centerX
            stack.translatesAutoresizingMaskIntoConstraints = false
            return stack
        }

        let newSnippet = toolItem(sfSymbol: "plus", label: "New Snippet", action: #selector(addSnippet))
        let newGroup   = toolItem(sfSymbol: "folder.badge.plus", label: "New Group", action: #selector(addGroup))
        let deleteItem = toolItem(sfSymbol: "trash", label: "Delete", action: #selector(deleteSelected))
        let importItem = toolItem(sfSymbol: "square.and.arrow.down", label: "Import", action: #selector(importAction))

        filterField = NSSearchField()
        filterField.placeholderString = "Filter"
        filterField.translatesAutoresizingMaskIntoConstraints = false
        filterField.target = self
        filterField.action = #selector(filterChanged(_:))

        let leftStack = NSStackView(views: [newSnippet, newGroup, deleteItem, importItem])
        leftStack.orientation = .horizontal
        leftStack.spacing = 12
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        bar.addSubview(leftStack)
        bar.addSubview(filterField)

        NSLayoutConstraint.activate([
            leftStack.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 12),
            leftStack.centerYAnchor.constraint(equalTo: bar.centerYAnchor),

            filterField.trailingAnchor.constraint(equalTo: bar.trailingAnchor, constant: -12),
            filterField.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            filterField.widthAnchor.constraint(equalToConstant: 180),
        ])
        return bar
    }

    // MARK: Left pane

    private func buildLeftPane() -> NSView {
        let pane = NSView()
        pane.translatesAutoresizingMaskIntoConstraints = false
        pane.widthAnchor.constraint(greaterThanOrEqualToConstant: 220).isActive = true

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        pane.addSubview(scroll)

        outlineView = NSOutlineView()
        outlineView.delegate = self
        outlineView.dataSource = self
        outlineView.usesAlternatingRowBackgroundColors = false
        outlineView.rowHeight = 26
        outlineView.headerView = nil
        outlineView.indentationPerLevel = 14
        outlineView.selectionHighlightStyle = .regular
        outlineView.allowsMultipleSelection = false
        outlineView.focusRingType = .none

        let col = NSTableColumn(identifier: .init("snippet"))
        col.resizingMask = .autoresizingMask
        outlineView.addTableColumn(col)
        outlineView.outlineTableColumn = col
        scroll.documentView = outlineView

        // Bottom bar
        let bottomBar = buildLeftBottomBar()
        bottomBar.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(bottomBar)

        let botSep = makeSep()
        pane.addSubview(botSep)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: pane.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: botSep.topAnchor),

            botSep.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            botSep.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            botSep.bottomAnchor.constraint(equalTo: bottomBar.topAnchor),
            botSep.heightAnchor.constraint(equalToConstant: 1),

            bottomBar.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            bottomBar.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            bottomBar.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
            bottomBar.heightAnchor.constraint(equalToConstant: 28),
        ])
        return pane
    }

    private func buildLeftBottomBar() -> NSView {
        let bar = NSView()
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let addBtn = NSButton(title: "", target: self, action: #selector(addSnippet))
        if let img = NSImage(systemSymbolName: "plus", accessibilityDescription: "New Snippet") {
            addBtn.image = img
        } else {
            addBtn.title = "+"
        }
        addBtn.bezelStyle = .roundRect
        addBtn.toolTip = "New Snippet"
        addBtn.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(addBtn)

        NSLayoutConstraint.activate([
            addBtn.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 6),
            addBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            addBtn.widthAnchor.constraint(equalToConstant: 22),
            addBtn.heightAnchor.constraint(equalToConstant: 22),
        ])
        return bar
    }

    // MARK: Right pane

    private func buildRightPane() -> NSView {
        let pane = NSView()
        pane.translatesAutoresizingMaskIntoConstraints = false

        // Content + preview in a vertical split; metadata fixed at bottom
        let vSplit = NSSplitView()
        vSplit.isVertical = false
        vSplit.dividerStyle = .thin
        vSplit.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(vSplit)

        let contentSection = buildContentSection()
        let previewSection  = buildPreviewSection()
        vSplit.addArrangedSubview(contentSection)
        vSplit.addArrangedSubview(previewSection)

        let metaSep = makeSep()
        metaSep.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(metaSep)

        let metaSection = buildMetaSection()
        metaSection.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(metaSection)

        NSLayoutConstraint.activate([
            vSplit.topAnchor.constraint(equalTo: pane.topAnchor),
            vSplit.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            vSplit.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            vSplit.bottomAnchor.constraint(equalTo: metaSep.topAnchor),

            metaSep.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            metaSep.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            metaSep.bottomAnchor.constraint(equalTo: metaSection.topAnchor),
            metaSep.heightAnchor.constraint(equalToConstant: 1),

            metaSection.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            metaSection.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            metaSection.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
            metaSection.heightAnchor.constraint(equalToConstant: 110),
        ])

        DispatchQueue.main.async {
            let h = pane.frame.height > 0 ? pane.frame.height - 110 : 400.0
            vSplit.setPosition(h * 0.68, ofDividerAt: 0)
        }

        return pane
    }

    private func buildContentSection() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false

        contentTypePopup = NSPopUpButton()
        contentTypePopup.addItems(withTitles: [
            "Content: Plain Text",
            "Content: AppleScript",
            "Content: JavaScript",
        ])
        contentTypePopup.translatesAutoresizingMaskIntoConstraints = false
        contentTypePopup.bezelStyle = .roundedDisclosure
        contentTypePopup.target = self
        contentTypePopup.action = #selector(contentTypeChanged(_:))
        view.addSubview(contentTypePopup)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder

        contentTextView = NSTextView()
        contentTextView.isRichText = false
        contentTextView.font = .monospacedSystemFont(ofSize: 12.5, weight: .regular)
        contentTextView.isEditable = true
        contentTextView.delegate = self
        contentTextView.textContainerInset = NSSize(width: 6, height: 6)
        contentTextView.isAutomaticQuoteSubstitutionEnabled = false
        contentTextView.isAutomaticDashSubstitutionEnabled = false
        contentTextView.isAutomaticTextReplacementEnabled = false
        contentTextView.isAutomaticSpellingCorrectionEnabled = false
        scroll.documentView = contentTextView

        view.addSubview(scroll)
        view.heightAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true

        NSLayoutConstraint.activate([
            contentTypePopup.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            contentTypePopup.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            contentTypePopup.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            scroll.topAnchor.constraint(equalTo: contentTypePopup.bottomAnchor, constant: 2),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        return view
    }

    private func buildPreviewSection() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false

        let titleLabel = NSTextField(labelWithString: "Preview")
        titleLabel.font = .systemFont(ofSize: 11, weight: .medium)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        previewTextField = NSTextField(labelWithString: "")
        previewTextField.translatesAutoresizingMaskIntoConstraints = false
        previewTextField.isSelectable = true
        previewTextField.font = .systemFont(ofSize: 13)
        previewTextField.lineBreakMode = .byWordWrapping
        previewTextField.cell?.wraps = true
        previewTextField.maximumNumberOfLines = 5
        previewTextField.textColor = .secondaryLabelColor
        view.addSubview(previewTextField)

        view.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true

        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),

            previewTextField.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            previewTextField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            previewTextField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
        ])
        return view
    }

    private func buildMetaSection() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        // Row 1: Label:  [______________]
        let labelTitle = NSTextField(labelWithString: "Label:")
        labelTitle.font = .systemFont(ofSize: 12)
        labelTitle.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(labelTitle)

        labelField = NSTextField()
        labelField.placeholderString = "Optional label"
        labelField.translatesAutoresizingMaskIntoConstraints = false
        labelField.delegate = self
        labelField.target = self
        labelField.action = #selector(labelCommitted(_:))
        view.addSubview(labelField)

        // Row 2: Abbreviation mode dropdown
        abbreviationModePopup = NSPopUpButton()
        abbreviationModePopup.addItems(withTitles: [
            "Abbreviation: Case Insensitive",
            "Abbreviation: Case Sensitive (aB, Ab, ab differ)",
            "Abbreviation: Adapt to Typed Case",
        ])
        abbreviationModePopup.translatesAutoresizingMaskIntoConstraints = false
        abbreviationModePopup.target = self
        abbreviationModePopup.action = #selector(abbreviationModeChanged(_:))
        view.addSubview(abbreviationModePopup)

        // Row 3: Abbreviation text field
        abbreviationField = NSTextField()
        abbreviationField.placeholderString = "abbreviation"
        abbreviationField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        abbreviationField.translatesAutoresizingMaskIntoConstraints = false
        abbreviationField.delegate = self
        abbreviationField.target = self
        abbreviationField.action = #selector(abbreviationCommitted(_:))
        view.addSubview(abbreviationField)

        NSLayoutConstraint.activate([
            labelTitle.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            labelTitle.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            labelTitle.widthAnchor.constraint(equalToConstant: 42),

            labelField.centerYAnchor.constraint(equalTo: labelTitle.centerYAnchor),
            labelField.leadingAnchor.constraint(equalTo: labelTitle.trailingAnchor, constant: 6),
            labelField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),

            abbreviationModePopup.topAnchor.constraint(equalTo: labelTitle.bottomAnchor, constant: 8),
            abbreviationModePopup.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            abbreviationModePopup.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),

            abbreviationField.topAnchor.constraint(equalTo: abbreviationModePopup.bottomAnchor, constant: 6),
            abbreviationField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            abbreviationField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
        ])
        return view
    }

    private func makeSep() -> NSView {
        let v = NSView()
        v.translatesAutoresizingMaskIntoConstraints = false
        v.wantsLayer = true
        v.layer?.backgroundColor = NSColor.separatorColor.cgColor
        return v
    }

    // MARK: - NSOutlineViewDataSource

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        if item == nil { return groups.count }
        if let g = item as? String { return groupedSnippets[g]?.count ?? 0 }
        return 0
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        return item is String
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        if item == nil { return groups[index] }
        if let g = item as? String { return groupedSnippets[g]![index] }
        return ""
    }

    // MARK: - NSOutlineViewDelegate

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        if let groupName = item as? String { return makeGroupCell(groupName) }
        if let snippet   = item as? Snippet { return makeSnippetCell(snippet) }
        return nil
    }

    private func makeGroupCell(_ name: String) -> NSView {
        let cell = NSTableCellView()

        let img = NSImageView()
        img.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: "Group")
        img.contentTintColor = .systemBlue
        img.translatesAutoresizingMaskIntoConstraints = false
        img.widthAnchor.constraint(equalToConstant: 16).isActive = true
        img.heightAnchor.constraint(equalToConstant: 14).isActive = true

        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        let row = NSStackView(views: [img, label])
        row.orientation = .horizontal
        row.spacing = 5
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        cell.textField = label
        return cell
    }

    private func makeSnippetCell(_ snippet: Snippet) -> NSView {
        return SnippetRowView(snippet: snippet)
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        return item is String ? 24 : 26
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        return item is Snippet
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        let row = outlineView.selectedRow
        if row < 0 { selectSnippet(nil); return }
        if let snippet = outlineView.item(atRow: row) as? Snippet {
            selectSnippet(snippet)
        }
    }

    // MARK: - Right panel population

    private func selectSnippet(_ snippet: Snippet?) {
        selectedSnippet = snippet
        updateRightPanel()
    }

    private func updateRightPanel() {
        let enabled = selectedSnippet != nil
        contentTextView.isEditable = enabled
        labelField.isEnabled = enabled
        abbreviationField.isEnabled = enabled
        contentTypePopup.isEnabled = enabled
        abbreviationModePopup.isEnabled = enabled

        guard let s = selectedSnippet else {
            contentTextView.string = ""
            previewTextField.stringValue = ""
            labelField.stringValue = ""
            abbreviationField.stringValue = ""
            return
        }
        contentTextView.string = s.content
        labelField.stringValue = s.label
        abbreviationField.stringValue = s.abbreviation
        contentTypePopup.selectItem(at: s.snippetType == 2 ? 1 : s.snippetType == 3 ? 2 : 0)
        abbreviationModePopup.selectItem(at: s.caseInsensitive ? 0 : 1)
        updatePreview()
    }

    private func updatePreview() {
        guard let s = selectedSnippet else { return }
        switch s.snippetType {
        case 2: previewTextField.stringValue = "(AppleScript — run to see result)"
        case 3: previewTextField.stringValue = "(JavaScript — run to see result)"
        default:
            let expanded = MacroExpander.expand(s.content, abbreviation: s.abbreviation)
            previewTextField.stringValue = expanded.trimmingCharacters(in: .newlines)
        }
    }

    // MARK: - Edit handlers

    // NSTextViewDelegate — fires on every keystroke in the content text view
    func textDidChange(_ notification: Notification) {
        guard let s = selectedSnippet else { return }
        commitContent(s, newContent: contentTextView.string)
    }

    // NSControlTextEditingDelegate — fires as user types in label/abbreviation fields
    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, let s = selectedSnippet else { return }
        if field === labelField {
            let updated = mutate(s, label: field.stringValue)
            selectedSnippet = updated
            SnippetStore.shared.add(updated)
            reloadRow(for: updated)
        } else if field === abbreviationField {
            let updated = mutate(s, abbreviation: field.stringValue)
            selectedSnippet = updated
            SnippetStore.shared.add(updated)
            reloadRow(for: updated)
        }
    }

    @objc private func labelCommitted(_ sender: Any) {
        guard let s = selectedSnippet else { return }
        let updated = mutate(s, label: labelField.stringValue)
        selectedSnippet = updated
        SnippetStore.shared.add(updated)
        reloadRow(for: updated)
    }

    @objc private func abbreviationCommitted(_ sender: Any) {
        guard let s = selectedSnippet else { return }
        let updated = mutate(s, abbreviation: abbreviationField.stringValue)
        selectedSnippet = updated
        SnippetStore.shared.add(updated)
        reloadRow(for: updated)
    }

    @objc private func contentTypeChanged(_ sender: Any) {
        guard let s = selectedSnippet else { return }
        let typeMap = [0, 2, 3]
        let updated = mutate(s, snippetType: typeMap[contentTypePopup.indexOfSelectedItem])
        selectedSnippet = updated
        SnippetStore.shared.add(updated)
        updatePreview()
    }

    @objc private func abbreviationModeChanged(_ sender: Any) {
        guard let s = selectedSnippet else { return }
        let updated = mutate(s, caseInsensitive: abbreviationModePopup.indexOfSelectedItem == 0)
        selectedSnippet = updated
        SnippetStore.shared.add(updated)
    }

    private func commitContent(_ s: Snippet, newContent: String) {
        let updated = mutate(s, content: newContent)
        selectedSnippet = updated
        SnippetStore.shared.add(updated)
        updatePreview()
    }

    // MARK: - Snippet mutation helpers

    private func mutate(_ s: Snippet, label: String? = nil, abbreviation: String? = nil,
                        content: String? = nil, snippetType: Int? = nil,
                        caseInsensitive: Bool? = nil) -> Snippet {
        Snippet(id: s.id,
                abbreviation: abbreviation ?? s.abbreviation,
                content:      content      ?? s.content,
                label:        label        ?? s.label,
                caseInsensitive: caseInsensitive ?? s.caseInsensitive,
                snippetType:  snippetType  ?? s.snippetType,
                groupName:    s.groupName)
    }

    private func reloadRow(for snippet: Snippet) {
        for row in 0..<outlineView.numberOfRows {
            if let s = outlineView.item(atRow: row) as? Snippet, s.id == snippet.id {
                outlineView.reloadData(forRowIndexes: IndexSet(integer: row),
                                       columnIndexes: IndexSet(integer: 0))
                return
            }
        }
    }

    // MARK: - Toolbar actions

    @objc private func addSnippet() {
        // Determine target group
        let row = outlineView.selectedRow
        let groupName: String
        if row >= 0, let item = outlineView.item(atRow: row) {
            if let g = item as? String { groupName = g }
            else if let s = item as? Snippet { groupName = s.groupName }
            else { groupName = groups.first ?? "Snippets" }
        } else {
            groupName = groups.first ?? "Snippets"
        }

        let newSnippet = Snippet(id: UUID().uuidString, abbreviation: "",
                                  content: "", label: "New Snippet",
                                  caseInsensitive: true, snippetType: 0,
                                  groupName: groupName)
        SnippetStore.shared.add(newSnippet)
        rebuildData()
        outlineView.reloadData()
        expandAllGroups()
        // Select new snippet
        for r in 0..<outlineView.numberOfRows {
            if let s = outlineView.item(atRow: r) as? Snippet, s.id == newSnippet.id {
                outlineView.selectRowIndexes(IndexSet(integer: r), byExtendingSelection: false)
                outlineView.scrollRowToVisible(r)
                break
            }
        }
    }

    @objc private func addGroup() {
        let alert = NSAlert()
        alert.messageText = "New Group"
        alert.addButton(withTitle: "Create")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 240, height: 24))
        field.placeholderString = "Group name"
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let placeholder = Snippet(id: UUID().uuidString, abbreviation: "",
                                   content: "", label: "New Snippet",
                                   caseInsensitive: true, snippetType: 0, groupName: name)
        SnippetStore.shared.add(placeholder)
        rebuildData()
        outlineView.reloadData()
        outlineView.expandItem(name)
    }

    @objc private func deleteSelected() {
        let row = outlineView.selectedRow
        guard row >= 0 else { return }
        let item = outlineView.item(atRow: row)

        if let snippet = item as? Snippet {
            SnippetStore.shared.remove(id: snippet.id)
            if selectedSnippet?.id == snippet.id { selectSnippet(nil) }
        } else if let groupName = item as? String {
            (groupedSnippets[groupName] ?? []).forEach { SnippetStore.shared.remove(id: $0.id) }
            if let sel = selectedSnippet, sel.groupName == groupName { selectSnippet(nil) }
        }
        rebuildData()
        outlineView.reloadData()
        expandAllGroups()
    }

    @objc private func filterChanged(_ sender: Any) {
        filterText = filterField.stringValue
        rebuildData()
        outlineView.reloadData()
        expandAllGroups()
    }

    @objc private func importAction() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Select a .textexpandersettings or .textexpanderbackup bundle"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let imported = try ImportController.importBundle(at: url)
            SnippetStore.shared.load(imported)
            rebuildData()
            outlineView.reloadData()
            expandAllGroups()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Import failed"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

// MARK: - Snippet row cell (label + abbreviation badge)

class SnippetRowView: NSView {
    private let snippet: Snippet

    init(snippet: Snippet) {
        self.snippet = snippet
        super.init(frame: .zero)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        let displayLabel = snippet.label.isEmpty ? snippet.abbreviation : snippet.label
        let labelField = NSTextField(labelWithString: displayLabel)
        labelField.font = .systemFont(ofSize: 13)
        labelField.lineBreakMode = .byTruncatingTail
        labelField.translatesAutoresizingMaskIntoConstraints = false

        let badge = AbbreviationBadge(text: snippet.abbreviation)
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.setContentHuggingPriority(.required, for: .horizontal)

        addSubview(labelField)
        addSubview(badge)

        NSLayoutConstraint.activate([
            badge.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: badge.preferredWidth),
            badge.heightAnchor.constraint(equalToConstant: 16),

            labelField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            labelField.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -4),
            labelField.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
}

// MARK: - Abbreviation badge (rounded grey pill)

class AbbreviationBadge: NSView {
    private let text: String

    var preferredWidth: CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        ]
        let w = (truncated as NSString).size(withAttributes: attrs).width
        return max(24, w + 10)
    }

    private var truncated: String {
        text.count > 10 ? String(text.prefix(9)) + "…" : text
    }

    init(text: String) {
        self.text = text
        super.init(frame: .zero)
        wantsLayer = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: preferredWidth, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Adapt to selection highlight (white text on blue vs dark text on white)
        let isSelected = (enclosingMenuItem?.isHighlighted ?? false)
            || (superview?.superview is NSTableRowView
                && (superview?.superview as? NSTableRowView)?.isSelected == true)

        let bgColor: NSColor = isSelected
            ? NSColor.white.withAlphaComponent(0.3)
            : NSColor(white: 0.45, alpha: 0.75)

        let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        bgColor.setFill()
        path.fill()

        let textColor: NSColor = .white
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: textColor,
        ]
        let str = NSAttributedString(string: truncated, attributes: attrs)
        let sz = str.size()
        let pt = NSPoint(x: (bounds.width - sz.width) / 2,
                         y: (bounds.height - sz.height) / 2)
        str.draw(at: pt)
    }
}

// MARK: - Settings window

class SettingsWindowController: NSWindowController {

    private var loginCheckbox: NSButton!

    override func showWindow(_ sender: Any?) {
        if window == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 360, height: 140),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            win.title = "TELite Settings"
            win.isReleasedWhenClosed = false
            win.center()
            self.window = win
            buildUI(in: win.contentView!)
        }
        loginCheckbox?.state = openAtLoginEnabled ? .on : .off
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func buildUI(in cv: NSView) {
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
        setOpenAtLogin(loginCheckbox.state == .on)
        loginCheckbox.state = openAtLoginEnabled ? .on : .off
    }

    private var openAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return UserDefaults.standard.bool(forKey: "openAtLogin")
    }

    private func setOpenAtLogin(_ enable: Bool) {
        if #available(macOS 13.0, *) {
            do {
                if enable { try SMAppService.mainApp.register() }
                else      { try SMAppService.mainApp.unregister() }
            } catch {
                let a = NSAlert(); a.messageText = "Could not update login item"
                a.informativeText = error.localizedDescription; a.runModal()
            }
        } else {
            installLaunchAgent(enable)
        }
    }

    private func installLaunchAgent(_ enable: Bool) {
        let agentsDir = URL(fileURLWithPath: ("~/Library/LaunchAgents" as NSString).expandingTildeInPath)
        let plistURL  = agentsDir.appendingPathComponent("com.telite.textexpanderlite.plist")
        let fm = FileManager.default
        if !enable { try? fm.removeItem(at: plistURL); UserDefaults.standard.set(false, forKey: "openAtLogin"); return }
        guard let exec = Bundle.main.executableURL else { return }
        let plist: [String: Any] = ["Label": "com.telite.textexpanderlite",
                                    "ProgramArguments": [exec.path],
                                    "RunAtLoad": true, "KeepAlive": false]
        try? fm.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
            try? data.write(to: plistURL)
            UserDefaults.standard.set(true, forKey: "openAtLogin")
        }
    }
}
