import AppKit
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private var statusItem: NSStatusItem?
    private var prefsWindowController: PreferencesWindowController?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        setupAppIcon()
        setupStatusBarItem()
        // Restore previously saved snippets (includes user-added ones) before auto-importing
        SnippetStore.shared.loadFromDisk()
        autoImportIfNeeded()

        if !EventTap.shared.start() {
            showAccessibilityNeededAlert()
        }

        showPreferences()
    }

    // Re-open from Dock: show Snippets window
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { showPreferences() }
        return true
    }

    // Keep running when all windows are closed (it's a utility)
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    // MARK: - App Icon

    private func setupAppIcon() {
        NSApp.applicationIconImage = AppDelegate.makeAppIcon(size: 1024)
    }

    static func makeAppIcon(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let blue = NSColor(red: 0.22, green: 0.60, blue: 0.90, alpha: 1)
            blue.setFill()
            NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.205, yRadius: rect.width * 0.205).fill()

            let grad = NSGradient(colors: [
                NSColor.white.withAlphaComponent(0.18),
                NSColor.white.withAlphaComponent(0.0)
            ])
            let highlight = NSRect(x: 0, y: rect.height * 0.45,
                                   width: rect.width, height: rect.height * 0.55)
            grad?.draw(in: NSBezierPath(roundedRect: highlight,
                                         xRadius: rect.width * 0.205, yRadius: rect.width * 0.205),
                       angle: 90)

            let pstyle = NSMutableParagraphStyle()
            pstyle.alignment = .center
            let font = NSFont.systemFont(ofSize: rect.width * 0.42, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.white,
                .paragraphStyle: pstyle,
            ]
            let str = NSAttributedString(string: "TE", attributes: attrs)
            let sz  = str.size()
            str.draw(at: NSPoint(x: (rect.width  - sz.width)  / 2,
                                  y: (rect.height - sz.height) / 2 + rect.width * 0.01))
            return true
        }
    }

    // MARK: - Menu bar icon (status item)

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem?.button else { return }

        // Template image: white "TE" on transparent — macOS tints for light/dark
        let templateImg = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: NSColor.black,
            ]
            let str = NSAttributedString(string: "TE", attributes: attrs)
            let sz  = str.size()
            str.draw(at: NSPoint(x: (rect.width - sz.width) / 2,
                                  y: (rect.height - sz.height) / 2))
            return true
        }
        templateImg.isTemplate = true
        button.image = templateImg
        button.toolTip = "TELite — Text Expander"

        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu
        updateButtonState()
    }

    private func updateButtonState() {
        // No-op — icon is static; enabled state shown via menu items
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let toggleItem = NSMenuItem(
            title: EventTap.shared.isEnabled ? "Disable Expansion" : "Enable Expansion",
            action: #selector(toggleExpansion),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let snippetsItem = NSMenuItem(title: "Snippets…", action: #selector(showPreferences), keyEquivalent: ",")
        snippetsItem.target = self
        menu.addItem(snippetsItem)

        let importItem = NSMenuItem(title: "Import TextExpander backup…", action: #selector(importBackup), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: "")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let countItem = NSMenuItem(title: "\(SnippetStore.shared.snippets.count) snippets loaded", action: nil, keyEquivalent: "")
        countItem.isEnabled = false
        menu.addItem(countItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit TELite", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
    }

    // MARK: - Main menu (shown in Dock mode)

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "About TELite", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Snippets…", action: #selector(showPreferences), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Settings…",  action: #selector(showSettings),    keyEquivalent: "").target = self
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit TELite", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)
        NSApp.mainMenu = mainMenu
    }

    // MARK: - Actions

    @objc private func toggleExpansion() {
        EventTap.shared.toggleEnabled(!EventTap.shared.isEnabled)
    }

    @objc func showPreferences() {
        if prefsWindowController == nil {
            prefsWindowController = PreferencesWindowController()
        }
        prefsWindowController?.showWindow(nil)
    }

    @objc func showSettings() {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController()
        }
        settingsWindowController?.showWindow(nil)
    }

    @objc private func importBackup() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Select a .textexpandersettings or .textexpanderbackup bundle"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let snippets = try ImportController.importBundle(at: url)
                SnippetStore.shared.load(snippets)
                DispatchQueue.main.async {
                    let alert = NSAlert()
                    alert.messageText = "Import complete"
                    alert.informativeText = "\(snippets.count) snippets loaded."
                    alert.runModal()
                }
            } catch {
                DispatchQueue.main.async {
                    let a = NSAlert(); a.messageText = "Import failed"
                    a.informativeText = error.localizedDescription; a.runModal()
                }
            }
        }
    }

    // MARK: - Auto-import

    private func autoImportIfNeeded() {
        guard SnippetStore.shared.snippets.isEmpty else { return }
        for base in [
            URL(fileURLWithPath: ("~/code/myScripts/TextExpanderConvert" as NSString).expandingTildeInPath),
            URL(fileURLWithPath: ("~/Library/Application Support/TextExpander" as NSString).expandingTildeInPath),
        ] {
            guard FileManager.default.fileExists(atPath: base.path) else { continue }
            if let s = try? ImportController.importBundle(at: base), !s.isEmpty {
                SnippetStore.shared.load(s); return
            }
            if let contents = try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
                let bundles = contents
                    .filter { $0.pathExtension == "textexpandersettings" || $0.pathExtension == "textexpanderbackup" }
                    .sorted { $0.lastPathComponent > $1.lastPathComponent }
                if let first = bundles.first,
                   let s = try? ImportController.importBundle(at: first), !s.isEmpty {
                    SnippetStore.shared.load(s); return
                }
            }
        }
    }

    // MARK: - Accessibility alert

    private func showAccessibilityNeededAlert() {
        let alert = NSAlert()
        alert.messageText = "Accessibility Permission Required"
        alert.informativeText = """
        TELite needs Accessibility access to intercept keystrokes and expand snippets.

        Grant access in:
        System Settings → Privacy & Security → Accessibility → enable TELite

        Then relaunch TELite.
        """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(
                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
            )
        }
    }
}
