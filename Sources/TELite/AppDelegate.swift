import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {

    private var statusItem: NSStatusItem?
    private var prefsWindowController: PreferencesWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusBarItem()
        autoImportIfNeeded()

        // Start the event tap. If Accessibility permission is not yet granted,
        // AXIsProcessTrustedWithOptions will show the system prompt; we'll retry on next launch.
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
        button.action = #selector(statusBarClicked)
        button.target = self
        updateButtonTitle()
    }

    private func updateButtonTitle() {
        statusItem?.button?.title = EventTap.shared.isEnabled ? "⌨" : "⌨̶"
    }

    @objc private func statusBarClicked() {
        buildMenu().popUp(positioning: nil, at: statusItem?.button?.frame.origin ?? .zero,
                         in: statusItem?.button?.window?.contentView)
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()

        let toggleItem = NSMenuItem(
            title: EventTap.shared.isEnabled ? "Disable Expansion" : "Enable Expansion",
            action: #selector(toggleExpansion),
            keyEquivalent: ""
        )
        toggleItem.target = self
        menu.addItem(toggleItem)

        menu.addItem(.separator())

        let prefsItem = NSMenuItem(title: "Snippets…", action: #selector(showPreferences), keyEquivalent: ",")
        prefsItem.target = self
        menu.addItem(prefsItem)

        let importItem = NSMenuItem(title: "Import TextExpander backup…", action: #selector(importBackup), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)

        menu.addItem(.separator())

        let countItem = NSMenuItem(title: "\(SnippetStore.shared.snippets.count) snippets loaded", action: nil, keyEquivalent: "")
        countItem.isEnabled = false
        menu.addItem(countItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit TELite", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        return menu
    }

    // MARK: - Actions

    @objc private func toggleExpansion() {
        let newState = !EventTap.shared.isEnabled
        EventTap.shared.toggleEnabled(newState)
        updateButtonTitle()
    }

    @objc private func showPreferences() {
        if prefsWindowController == nil {
            prefsWindowController = PreferencesWindowController()
        }
        prefsWindowController?.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func importBackup() {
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
                    alert.informativeText = "\(snippets.count) snippets loaded (plain text, AppleScript, JavaScript)."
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
        // On first launch, auto-import the most recent .textexpandersettings if found
        guard SnippetStore.shared.snippets.isEmpty else { return }

        let settingsPath = ("~/Library/Application Support/TextExpander" as NSString).expandingTildeInPath
        let settingsURL = URL(fileURLWithPath: settingsPath)

        // Also try the user's TextExpanderConvert folder
        let convertPath = ("~/code/myScripts/TextExpanderConvert" as NSString).expandingTildeInPath
        let convertURL = URL(fileURLWithPath: convertPath)

        for base in [convertURL, settingsURL] {
            guard FileManager.default.fileExists(atPath: base.path) else { continue }
            if let snippets = try? ImportController.importBundle(at: base), !snippets.isEmpty {
                SnippetStore.shared.load(snippets)
                return
            }
            // Scan for .textexpandersettings bundles inside this folder
            if let contents = try? FileManager.default.contentsOfDirectory(
                at: base, includingPropertiesForKeys: nil) {
                let bundles = contents.filter {
                    $0.pathExtension == "textexpandersettings" || $0.pathExtension == "textexpanderbackup"
                }.sorted { $0.lastPathComponent > $1.lastPathComponent }  // most recent first
                if let first = bundles.first,
                   let snippets = try? ImportController.importBundle(at: first),
                   !snippets.isEmpty {
                    SnippetStore.shared.load(snippets)
                    return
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
