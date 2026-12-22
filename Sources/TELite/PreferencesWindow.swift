import AppKit
import ServiceManagement

// MARK: - Snippets Window

class PreferencesWindowController: NSWindowController,
                                    NSOutlineViewDelegate,
                                    NSOutlineViewDataSource,
                                    NSTextViewDelegate,
                                    NSTextFieldDelegate,
                                    NSSplitViewDelegate {

    // Left panel
    private var outlineView: NSOutlineView!
    private var filterField: NSSearchField!

    // Right panel content
    private var rightVSplit: NSSplitView!
    private var contentTypePopup: NSPopUpButton!
    private var contentTextView: NSTextView!

    // Right panel preview
    private var previewPane: NSView!
    private var previewTextView: NSTextView!
    private var previewToggleButton: NSButton!
    private var previewVisible = true

    // Right panel metadata
    private var labelField: NSTextField!
    private var abbreviationModePopup: NSPopUpButton!
    private var abbreviationField: NSTextField!

    // Data
    private var groups: [String] = []
    private var groupedSnippets: [String: [Snippet]] = [:]
    private var filterText = ""
    private var selectedSnippet: Snippet?

    // Persist which groups are collapsed across window open/close
    private var collapsedGroups: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: "TELite.collapsedGroups") ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: "TELite.collapsedGroups") }
    }

    // MARK: - showWindow

    override func showWindow(_ sender: Any?) {
        if window == nil { createWindow() }
        rebuildData()
        outlineView.reloadData()
        restoreExpansionState()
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

    // Expand groups that weren't collapsed; collapse the rest
    private func restoreExpansionState() {
        let collapsed = collapsedGroups
        for g in groups {
            if collapsed.contains(g) {
                outlineView.collapseItem(g)
            } else {
                outlineView.expandItem(g)
            }
        }
    }

    private func saveExpansionState() {
        var collapsed = Set<String>()
        for g in groups {
            if !outlineView.isItemExpanded(g) { collapsed.insert(g) }
        }
        collapsedGroups = collapsed
    }

    // MARK: - Build UI

    private func buildUI(in cv: NSView) {
        let toolbar = buildToolbar()
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        cv.addSubview(toolbar)

        let toolSep = makeSep()
        cv.addSubview(toolSep)

        let hSplit = NSSplitView()
        hSplit.isVertical = true
        hSplit.dividerStyle = .thin
        hSplit.delegate = self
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

        func toolItem(_ sfSymbol: String, _ label: String, _ action: Selector) -> NSView {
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

        let newSnippet  = toolItem("plus",                    "New Snippet",  #selector(addSnippet))
        let newGroup    = toolItem("folder.badge.plus",       "New Group",    #selector(addGroup))
        let deleteItem  = toolItem("trash",                   "Delete",       #selector(deleteSelected))
        let importItem  = toolItem("square.and.arrow.down",   "Import",       #selector(importAction))
        let expandAll   = toolItem("arrow.up.left.and.arrow.down.right",   "Expand All",   #selector(expandAll))
        let collapseAll = toolItem("arrow.down.right.and.arrow.up.left", "Collapse All", #selector(collapseAll))

        filterField = NSSearchField()
        filterField.placeholderString = "Filter"
        filterField.translatesAutoresizingMaskIntoConstraints = false
        filterField.target = self
        filterField.action = #selector(filterChanged(_:))

        let leftStack = NSStackView(views: [newSnippet, newGroup, deleteItem, importItem,
                                             NSView(), expandAll, collapseAll])
        leftStack.orientation = .horizontal
        leftStack.spacing = 10
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        // Flexible spacer
        if let spacer = leftStack.arrangedSubviews[4] as? NSView {
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        }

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

        func smallBtn(_ sym: String, _ tip: String, _ sel: Selector) -> NSButton {
            let b = NSButton(image: NSImage(systemSymbolName: sym, accessibilityDescription: tip) ?? NSImage(),
                             target: self, action: sel)
            b.bezelStyle = .roundRect
            b.toolTip = tip
            b.translatesAutoresizingMaskIntoConstraints = false
            b.widthAnchor.constraint(equalToConstant: 22).isActive = true
            b.heightAnchor.constraint(equalToConstant: 22).isActive = true
            return b
        }

        let addBtn  = smallBtn("plus",   "New Snippet", #selector(addSnippet))
        let expBtn  = smallBtn("arrow.up.left.and.arrow.down.right",   "Expand All",   #selector(expandAll))
        let colBtn  = smallBtn("arrow.down.right.and.arrow.up.left", "Collapse All", #selector(collapseAll))

        bar.addSubview(addBtn)
        bar.addSubview(expBtn)
        bar.addSubview(colBtn)

        NSLayoutConstraint.activate([
            addBtn.leadingAnchor.constraint(equalTo: bar.leadingAnchor, constant: 6),
            addBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            expBtn.leadingAnchor.constraint(equalTo: addBtn.trailingAnchor, constant: 4),
            expBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
            colBtn.leadingAnchor.constraint(equalTo: expBtn.trailingAnchor, constant: 4),
            colBtn.centerYAnchor.constraint(equalTo: bar.centerYAnchor),
        ])
        return bar
    }

    // MARK: Right pane

    private func buildRightPane() -> NSView {
        let pane = NSView()
        pane.translatesAutoresizingMaskIntoConstraints = false

        // Vertical split: content (top) and preview (bottom)
        rightVSplit = NSSplitView()
        rightVSplit.isVertical = false
        rightVSplit.dividerStyle = .thin
        rightVSplit.delegate = self
        rightVSplit.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(rightVSplit)

        rightVSplit.addArrangedSubview(buildContentSection())
        rightVSplit.addArrangedSubview(buildPreviewSection())

        // Fixed metadata area at bottom
        let metaSep = makeSep()
        metaSep.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(metaSep)

        let meta = buildMetaSection()
        meta.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(meta)

        NSLayoutConstraint.activate([
            rightVSplit.topAnchor.constraint(equalTo: pane.topAnchor),
            rightVSplit.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            rightVSplit.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            rightVSplit.bottomAnchor.constraint(equalTo: metaSep.topAnchor),

            metaSep.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            metaSep.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            metaSep.bottomAnchor.constraint(equalTo: meta.topAnchor),
            metaSep.heightAnchor.constraint(equalToConstant: 1),

            meta.leadingAnchor.constraint(equalTo: pane.leadingAnchor),
            meta.trailingAnchor.constraint(equalTo: pane.trailingAnchor),
            meta.bottomAnchor.constraint(equalTo: pane.bottomAnchor),
            meta.heightAnchor.constraint(equalToConstant: 110),
        ])

        // Set divider after layout: 68% of available height
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, let win = self.window else { return }
            let available = win.frame.height - 52 - 110 - 1  // minus toolbar, meta, sep
            self.rightVSplit.setPosition(available * 0.68, ofDividerAt: 0)
        }

        return pane
    }

    private func buildContentSection() -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false

        contentTypePopup = NSPopUpButton()
        contentTypePopup.addItems(withTitles: ["Content: Plain Text",
                                                "Content: AppleScript",
                                                "Content: JavaScript"])
        contentTypePopup.translatesAutoresizingMaskIntoConstraints = false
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
        contentTextView.textColor = .labelColor
        contentTextView.backgroundColor = .textBackgroundColor
        contentTextView.isEditable = true
        contentTextView.delegate = self
        contentTextView.textContainerInset = NSSize(width: 6, height: 6)
        contentTextView.isAutomaticQuoteSubstitutionEnabled = false
        contentTextView.isAutomaticDashSubstitutionEnabled = false
        contentTextView.isAutomaticTextReplacementEnabled = false
        contentTextView.isAutomaticSpellingCorrectionEnabled = false
        // Required for NSTextView to expand vertically inside NSScrollView
        contentTextView.isVerticallyResizable = true
        contentTextView.isHorizontallyResizable = false
        contentTextView.autoresizingMask = [.width]
        contentTextView.textContainer?.widthTracksTextView = true
        contentTextView.minSize = NSSize(width: 0, height: 0)
        contentTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                          height: CGFloat.greatestFiniteMagnitude)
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
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.controlBackgroundColor.withAlphaComponent(0.5).cgColor

        let sep = NSView()
        sep.translatesAutoresizingMaskIntoConstraints = false
        sep.wantsLayer = true
        sep.layer?.backgroundColor = NSColor.separatorColor.cgColor
        view.addSubview(sep)

        let titleLabel = NSTextField(labelWithString: "PREVIEW")
        titleLabel.font = .systemFont(ofSize: 10, weight: .semibold)
        titleLabel.textColor = .secondaryLabelColor
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(titleLabel)

        let scroll = NSScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.backgroundColor = .clear

        previewTextView = NSTextView()
        previewTextView.isEditable = false
        previewTextView.isSelectable = true
        previewTextView.font = .systemFont(ofSize: 13)
        previewTextView.textColor = .secondaryLabelColor
        previewTextView.backgroundColor = .clear
        previewTextView.textContainerInset = NSSize(width: 6, height: 4)
        previewTextView.isVerticallyResizable = true
        previewTextView.isHorizontallyResizable = false
        previewTextView.autoresizingMask = [.width]
        previewTextView.textContainer?.widthTracksTextView = true
        previewTextView.minSize = NSSize(width: 0, height: 0)
        previewTextView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude,
                                          height: CGFloat.greatestFiniteMagnitude)
        previewTextView.isRichText = false
        scroll.documentView = previewTextView
        view.addSubview(scroll)

        view.heightAnchor.constraint(greaterThanOrEqualToConstant: 60).isActive = true

        NSLayoutConstraint.activate([
            sep.topAnchor.constraint(equalTo: view.topAnchor),
            sep.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            sep.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            sep.heightAnchor.constraint(equalToConstant: 1),

            titleLabel.topAnchor.constraint(equalTo: sep.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),

            scroll.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        previewPane = view
        return view
    }

    private func buildMetaSection() -> NSView {
        let view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor

        // Eye toggle — matches TextExpander's placement in the bottom metadata bar
        previewToggleButton = NSButton(
            image: NSImage(systemSymbolName: "eye", accessibilityDescription: "Toggle Preview") ?? NSImage(),
            target: self, action: #selector(togglePreview))
        previewToggleButton.bezelStyle = .roundRect
        previewToggleButton.setButtonType(.toggle)
        previewToggleButton.state = .on
        previewToggleButton.toolTip = "Show/Hide Preview"
        previewToggleButton.translatesAutoresizingMaskIntoConstraints = false
        previewToggleButton.widthAnchor.constraint(equalToConstant: 24).isActive = true
        previewToggleButton.heightAnchor.constraint(equalToConstant: 22).isActive = true
        view.addSubview(previewToggleButton)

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

        abbreviationField = NSTextField()
        abbreviationField.placeholderString = "abbreviation"
        abbreviationField.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        abbreviationField.translatesAutoresizingMaskIntoConstraints = false
        abbreviationField.delegate = self
        abbreviationField.target = self
        abbreviationField.action = #selector(abbreviationCommitted(_:))
        view.addSubview(abbreviationField)

        NSLayoutConstraint.activate([
            // Eye toggle on the far left of the label row
            previewToggleButton.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            previewToggleButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),

            labelTitle.centerYAnchor.constraint(equalTo: previewToggleButton.centerYAnchor),
            labelTitle.leadingAnchor.constraint(equalTo: previewToggleButton.trailingAnchor, constant: 6),
            labelTitle.widthAnchor.constraint(equalToConstant: 42),

            labelField.centerYAnchor.constraint(equalTo: labelTitle.centerYAnchor),
            labelField.leadingAnchor.constraint(equalTo: labelTitle.trailingAnchor, constant: 6),
            labelField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),

            abbreviationModePopup.topAnchor.constraint(equalTo: previewToggleButton.bottomAnchor, constant: 8),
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

    // MARK: - NSSplitViewDelegate (minimum sizes so divider is draggable)

    func splitView(_ sv: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt idx: Int) -> CGFloat {
        if sv === rightVSplit { return max(proposed, 80) }
        return max(proposed, 180)
    }

    func splitView(_ sv: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt idx: Int) -> CGFloat {
        if sv === rightVSplit {
            guard previewVisible else { return proposed }
            return min(proposed, sv.frame.height - 60)
        }
        return min(proposed, 500)
    }

    func splitView(_ sv: NSSplitView, canCollapseSubview sub: NSView) -> Bool {
        return sv === rightVSplit && sub === previewPane
    }

    @objc private func togglePreview() {
        previewVisible = (previewToggleButton.state == .on)
        if previewVisible {
            let available = rightVSplit.frame.height
            rightVSplit.setPosition(available * 0.68, ofDividerAt: 0)
        } else {
            rightVSplit.setPosition(rightVSplit.frame.height, ofDividerAt: 0)
        }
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
        let groupEnabled = !SnippetStore.shared.disabledGroups.contains(name)

        let img = NSImageView()
        img.image = NSImage(systemSymbolName: "folder.fill", accessibilityDescription: "Group")
        img.contentTintColor = groupEnabled ? .systemBlue : .secondaryLabelColor
        img.translatesAutoresizingMaskIntoConstraints = false
        img.widthAnchor.constraint(equalToConstant: 16).isActive = true
        img.heightAnchor.constraint(equalToConstant: 14).isActive = true

        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = groupEnabled ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false

        // Enable/disable checkbox on the right
        let checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleGroup(_:)))
        checkbox.state = groupEnabled ? .on : .off
        checkbox.toolTip = groupEnabled ? "Disable group" : "Enable group"
        checkbox.translatesAutoresizingMaskIntoConstraints = false
        checkbox.tag = groups.firstIndex(of: name) ?? 0  // store index; use name via tag lookup
        // Store group name in identifier for retrieval in action
        checkbox.identifier = NSUserInterfaceItemIdentifier(name)

        let row = NSStackView(views: [img, label])
        row.orientation = .horizontal
        row.spacing = 5
        row.alignment = .centerY
        row.translatesAutoresizingMaskIntoConstraints = false

        cell.addSubview(row)
        cell.addSubview(checkbox)
        cell.textField = label

        NSLayoutConstraint.activate([
            checkbox.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            checkbox.centerYAnchor.constraint(equalTo: cell.centerYAnchor),

            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            row.trailingAnchor.constraint(lessThanOrEqualTo: checkbox.leadingAnchor, constant: -4),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    private func makeSnippetCell(_ snippet: Snippet) -> NSView {
        return SnippetRowView(snippet: snippet, store: SnippetStore.shared,
                              toggleAction: { [weak self] s in
            self?.toggleSnippet(s)
        })
    }

    func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
        return item is String ? 24 : 26
    }

    func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
        return item is Snippet
    }

    // Save collapsed state when items expand/collapse
    func outlineViewItemDidCollapse(_ notification: Notification) { saveExpansionState() }
    func outlineViewItemDidExpand(_ notification: Notification)   { saveExpansionState() }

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
        contentTextView.isEditable  = enabled
        labelField.isEnabled        = enabled
        abbreviationField.isEnabled = enabled
        contentTypePopup.isEnabled  = enabled
        abbreviationModePopup.isEnabled = enabled

        guard let s = selectedSnippet else {
            setContent("")
            previewTextView.string    = ""
            labelField.stringValue    = ""
            abbreviationField.stringValue = ""
            return
        }
        setContent(s.content)
        labelField.stringValue        = s.label
        abbreviationField.stringValue = s.abbreviation
        contentTypePopup.selectItem(at: s.snippetType == 2 ? 1 : s.snippetType == 3 ? 2 : 0)
        abbreviationModePopup.selectItem(at: s.caseInsensitive ? 0 : 1)
        updatePreview()
    }

    private func updatePreview() {
        guard let s = selectedSnippet else { return }
        let previewText: String
        switch s.snippetType {
        case 2, 3:
            // For scripts, preview shows the script source (can't expand at edit time)
            previewText = s.content
        default:
            previewText = MacroExpander.expandForPreview(s.content, abbreviation: s.abbreviation)
        }
        // Use textStorage for reliable NSTextView update
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        previewTextView.textStorage?.setAttributedString(
            NSAttributedString(string: previewText, attributes: attrs))
    }

    // Reliable content-textview setter: uses textStorage so the string always
    // appears even on first display, and preserves the monospace font.
    private func setContent(_ text: String) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
            .foregroundColor: NSColor.labelColor,
        ]
        contentTextView.textStorage?.setAttributedString(
            NSAttributedString(string: text, attributes: attrs))
    }

    // MARK: - Edit handlers

    func textDidChange(_ notification: Notification) {
        guard let tv = notification.object as? NSTextView, tv === contentTextView else { return }
        guard let s = selectedSnippet else { return }
        let updated = mutate(s, content: contentTextView.string)
        selectedSnippet = updated
        SnippetStore.shared.add(updated)
        updatePreview()
    }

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
        let updated = mutate(s, snippetType: [0, 2, 3][contentTypePopup.indexOfSelectedItem])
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

    // MARK: - Enable / Disable

    @objc private func toggleGroup(_ sender: NSButton) {
        let groupName = sender.identifier?.rawValue ?? ""
        guard !groupName.isEmpty else { return }
        let enabling = sender.state == .on
        SnippetStore.shared.setGroup(groupName, enabled: enabling)
        // Reload group row and all its children
        let idx = outlineView.row(forItem: groupName)
        if idx >= 0 {
            outlineView.reloadData(forRowIndexes: IndexSet(integer: idx),
                                   columnIndexes: IndexSet(integer: 0))
        }
        outlineView.reloadData()   // refresh snippet rows in this group too
    }

    private func toggleSnippet(_ snippet: Snippet) {
        let updated = mutate(snippet, isEnabled: !snippet.isEnabled)
        if selectedSnippet?.id == snippet.id { selectedSnippet = updated }
        SnippetStore.shared.add(updated)
        rebuildData()
        // Full reload required: reloadData(forRowIndexes:) passes the outline view's stale
        // internal item (old struct) to viewFor, ignoring our updated groupedSnippets.
        outlineView.reloadData()
        restoreExpansionState()
    }

    // MARK: - Snippet mutation

    private func mutate(_ s: Snippet, label: String? = nil, abbreviation: String? = nil,
                        content: String? = nil, snippetType: Int? = nil,
                        caseInsensitive: Bool? = nil, isEnabled: Bool? = nil) -> Snippet {
        Snippet(id: s.id,
                abbreviation:    abbreviation    ?? s.abbreviation,
                content:         content         ?? s.content,
                label:           label           ?? s.label,
                caseInsensitive: caseInsensitive ?? s.caseInsensitive,
                snippetType:     snippetType     ?? s.snippetType,
                groupName:       s.groupName,
                isEnabled:       isEnabled       ?? s.isEnabled,
                expandAfterMode: s.expandAfterMode)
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
        let row = outlineView.selectedRow
        let groupName: String
        if row >= 0, let item = outlineView.item(atRow: row) {
            if let g = item as? String { groupName = g }
            else if let s = item as? Snippet { groupName = s.groupName }
            else { groupName = groups.first ?? "Snippets" }
        } else { groupName = groups.first ?? "Snippets" }

        let new = Snippet(id: UUID().uuidString, abbreviation: "", content: "",
                          label: "New Snippet", caseInsensitive: true,
                          snippetType: 0, groupName: groupName, isEnabled: true,
                          expandAfterMode: 0)
        SnippetStore.shared.add(new)
        rebuildData()
        outlineView.reloadData()
        restoreExpansionState()
        for r in 0..<outlineView.numberOfRows {
            if let s = outlineView.item(atRow: r) as? Snippet, s.id == new.id {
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
        let placeholder = Snippet(id: UUID().uuidString, abbreviation: "", content: "",
                                   label: "New Snippet", caseInsensitive: true,
                                   snippetType: 0, groupName: name, isEnabled: true,
                                   expandAfterMode: 0)
        SnippetStore.shared.add(placeholder)
        rebuildData()
        outlineView.reloadData()
        outlineView.expandItem(name)
    }

    @objc private func deleteSelected() {
        let row = outlineView.selectedRow
        guard row >= 0, let item = outlineView.item(atRow: row) else { return }
        if let snippet = item as? Snippet {
            SnippetStore.shared.remove(id: snippet.id)
            if selectedSnippet?.id == snippet.id { selectSnippet(nil) }
        } else if let groupName = item as? String {
            (groupedSnippets[groupName] ?? []).forEach { SnippetStore.shared.remove(id: $0.id) }
            if let sel = selectedSnippet, sel.groupName == groupName { selectSnippet(nil) }
        }
        rebuildData()
        outlineView.reloadData()
        restoreExpansionState()
    }

    @objc private func expandAll() {
        for g in groups { outlineView.expandItem(g) }
        saveExpansionState()
    }

    @objc private func collapseAll() {
        for g in groups { outlineView.collapseItem(g) }
        saveExpansionState()
    }

    @objc private func filterChanged(_ sender: Any) {
        filterText = filterField.stringValue
        rebuildData()
        outlineView.reloadData()
        restoreExpansionState()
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
            restoreExpansionState()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Import failed"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

// MARK: - Snippet row view (label + badge + enable toggle)

class SnippetRowView: NSView {
    private let snippet: Snippet
    private let store: SnippetStore
    private let toggleAction: (Snippet) -> Void
    private var checkbox: NSButton!

    init(snippet: Snippet, store: SnippetStore, toggleAction: @escaping (Snippet) -> Void) {
        self.snippet      = snippet
        self.store        = store
        self.toggleAction = toggleAction
        super.init(frame: .zero)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        let effectivelyEnabled = store.isEffectivelyEnabled(snippet)
        let displayLabel = snippet.label.isEmpty ? snippet.abbreviation : snippet.label

        let label = NSTextField(labelWithString: displayLabel)
        label.font = .systemFont(ofSize: 13)
        label.lineBreakMode = .byTruncatingTail
        label.textColor = effectivelyEnabled ? .labelColor : .secondaryLabelColor
        label.translatesAutoresizingMaskIntoConstraints = false

        let badge = AbbreviationBadge(text: snippet.abbreviation,
                                       dimmed: !effectivelyEnabled)
        badge.translatesAutoresizingMaskIntoConstraints = false
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.setContentHuggingPriority(.required, for: .horizontal)

        checkbox = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleTapped))
        checkbox.state = snippet.isEnabled ? .on : .off
        checkbox.toolTip = snippet.isEnabled ? "Disable snippet" : "Enable snippet"
        checkbox.translatesAutoresizingMaskIntoConstraints = false

        addSubview(label)
        addSubview(badge)
        addSubview(checkbox)

        NSLayoutConstraint.activate([
            checkbox.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            checkbox.centerYAnchor.constraint(equalTo: centerYAnchor),

            badge.trailingAnchor.constraint(equalTo: checkbox.leadingAnchor, constant: -4),
            badge.centerYAnchor.constraint(equalTo: centerYAnchor),
            badge.widthAnchor.constraint(equalToConstant: badge.preferredWidth),
            badge.heightAnchor.constraint(equalToConstant: 16),

            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(lessThanOrEqualTo: badge.leadingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @objc private func toggleTapped() {
        toggleAction(snippet)
    }
}

// MARK: - Abbreviation badge

class AbbreviationBadge: NSView {
    private let text: String
    private let dimmed: Bool

    var preferredWidth: CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular)
        ]
        return max(24, (truncated as NSString).size(withAttributes: attrs).width + 10)
    }

    private var truncated: String {
        text.count > 10 ? String(text.prefix(9)) + "…" : text
    }

    init(text: String, dimmed: Bool = false) {
        self.text   = text
        self.dimmed = dimmed
        super.init(frame: .zero)
        wantsLayer = false
    }
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize {
        NSSize(width: preferredWidth, height: 16)
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8)
        if dimmed {
            NSColor.secondaryLabelColor.withAlphaComponent(0.18).setFill()
            path.fill()
            NSColor.secondaryLabelColor.withAlphaComponent(0.5).setStroke()
            path.lineWidth = 1
            path.stroke()
        } else {
            NSColor(white: 0.45, alpha: 0.75).setFill()
            path.fill()
        }

        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: dimmed ? NSColor.secondaryLabelColor : NSColor.white,
        ]
        let str = NSAttributedString(string: truncated, attributes: attrs)
        let sz  = str.size()
        str.draw(at: NSPoint(x: (bounds.width - sz.width) / 2,
                              y: (bounds.height - sz.height) / 2))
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
        if #available(macOS 13.0, *) { return SMAppService.mainApp.status == .enabled }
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
        if !enable {
            try? fm.removeItem(at: plistURL)
            UserDefaults.standard.set(false, forKey: "openAtLogin")
            return
        }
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
