import AppKit
import ServiceManagement

class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private var statusItem: NSStatusItem?
    private var prefsWindowController: PreferencesWindowController?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBarItem()
        autoImportIfNeeded()

        if !EventTap.shared.start() {
            showAccessibilityNeededAlert()
        }
    }

    // MARK: - Status Bar

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = statusItem?.button else { return }
        button.title = "⌨"
        button.toolTip = "TELite — Text Expander"
        // Assign a persistent menu; NSMenuDelegate rebuilds it before each display.
        let menu = NSMenu()
        menu.delegate = self
        statusItem?.menu = menu
        updateButtonTitle()
    }

    private func updateButtonTitle() {
        statusItem?.button?.title = EventTap.shared.isEnabled ? "⌨" : "⌨̶"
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

    // MARK: - Actions

    @objc private func toggleExpansion() {
        EventTap.shared.toggleEnabled(!EventTap.shared.isEnabled)
        updateButtonTitle()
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
        panel.allowsMultipleSelection = false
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
                    let alert = NSAlert()
                    alert.messageText = "Import failed"
                    alert.informativeText = error.localizedDescription
                    alert.runModal()
                }
            }
        }
    }

    // MARK: - Auto-import

    private func autoImportIfNeeded() {
        guard SnippetStore.shared.snippets.isEmpty else { return }

        let convertURL = URL(fileURLWithPath: ("~/code/myScripts/TextExpanderConvert" as NSString).expandingTildeInPath)
        let libraryURL  = URL(fileURLWithPath: ("~/Library/Application Support/TextExpander" as NSString).expandingTildeInPath)

        for base in [convertURL, libraryURL] {
            guard FileManager.default.fileExists(atPath: base.path) else { continue }
            if let snippets = try? ImportController.importBundle(at: base), !snippets.isEmpty {
                SnippetStore.shared.load(snippets); return
            }
            if let contents = try? FileManager.default.contentsOfDirectory(at: base, includingPropertiesForKeys: nil) {
                let bundles = contents
                    .filter { $0.pathExtension == "textexpandersettings" || $0.pathExtension == "textexpanderbackup" }
                    .sorted { $0.lastPathComponent > $1.lastPathComponent }
                if let first = bundles.first,
                   let snippets = try? ImportController.importBundle(at: first),
                   !snippets.isEmpty {
                    SnippetStore.shared.load(snippets); return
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
