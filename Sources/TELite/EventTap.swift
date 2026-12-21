import Cocoa
import Carbon.HIToolbox
import os.log

// os_log wrapper — %{public} prevents the unified-logging system from masking our
// strings as <private> in Console.app, so debug messages are always readable.
private let teLog = OSLog(subsystem: "com.telite.textexpanderlite", category: "expansion")
private func TELLog(_ msg: @autoclosure () -> String) {
    // .default level is always visible in Console.app without enabling "Include Info Messages"
    os_log("%{public}@", log: teLog, type: .default, msg())
}

// CGEvent tap callback — must be a C function (global in Swift)
private func eventTapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passRetained(event) }
    let tap = Unmanaged<EventTap>.fromOpaque(refcon).takeUnretainedValue()
    return tap.handle(proxy: proxy, type: type, event: event)
}

class EventTap {
    static let shared = EventTap()

    private var tapPort: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private(set) var isEnabled = false

    // Rolling abbreviation accumulation buffer
    private var buffer = ""

    // Suppress re-entry while injecting text
    private var injecting = false

    private init() {}

    // MARK: - Start / Stop

    func start() -> Bool {
        guard checkAccessibility() else { return false }

        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
                              | (1 << CGEventType.leftMouseDown.rawValue)
                              | (1 << CGEventType.rightMouseDown.rawValue)
                              | (1 << CGEventType.tapDisabledByTimeout.rawValue)

        tapPort = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: eventTapCallback,
            userInfo: Unmanaged.passRetained(self).toOpaque()
        )
        guard let port = tapPort else { return false }
        runLoopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        isEnabled = true
        return true
    }

    func stop() {
        if let port = tapPort {
            CGEvent.tapEnable(tap: port, enable: false)
            if let src = runLoopSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes)
            }
        }
        tapPort = nil
        runLoopSource = nil
        isEnabled = false
        buffer = ""
    }

    func toggleEnabled(_ on: Bool) {
        guard let port = tapPort else { return }
        CGEvent.tapEnable(tap: port, enable: on)
        isEnabled = on
    }

    // MARK: - Event handling (called on main thread via run loop)

    func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        // Re-enable tap if macOS disabled it due to timeout
        if type == .tapDisabledByTimeout, let port = tapPort {
            CGEvent.tapEnable(tap: port, enable: true)
            return Unmanaged.passRetained(event)
        }

        // Mouse resets the buffer
        if type == .leftMouseDown || type == .rightMouseDown {
            buffer = ""
            return Unmanaged.passRetained(event)
        }

        guard type == .keyDown, !injecting else {
            return Unmanaged.passRetained(event)
        }

        // Don't expand inside TELite's own UI (filter, abbreviation field, content editor)
        if NSRunningApplication.current.isActive {
            buffer = ""
            return Unmanaged.passRetained(event)
        }

        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags

        // Reset buffer on navigation / modifier-combo keys
        if isNavigationKey(keyCode) || flags.contains(.maskCommand) || flags.contains(.maskControl) {
            buffer = ""
            return Unmanaged.passRetained(event)
        }

        // Backspace: remove last character from buffer
        if keyCode == kVK_Delete {
            if !buffer.isEmpty { buffer.removeLast() }
            return Unmanaged.passRetained(event)
        }

        // Escape: clear buffer
        if keyCode == kVK_Escape {
            buffer = ""
            return Unmanaged.passRetained(event)
        }

        guard let char = characterFor(event: event), !char.isEmpty else {
            return Unmanaged.passRetained(event)
        }

        // Append and trim to longest known abbreviation
        buffer.append(contentsOf: char)
        let maxLen = max(SnippetStore.shared.longestAbbreviationLength, 1)
        if buffer.count > maxLen {
            buffer = String(buffer.suffix(maxLen))
        }

        // Test every suffix of the buffer against the snippet index.
        // Apply the group's "Expand when" boundary rule (expandAfterMode) per snippet:
        //   0 = whitespace precedes: preceding char must be non-letter and non-digit
        //   1 = immediately: no preceding-char requirement
        //   2 = non-alphabetic precedes: preceding char must be non-letter
        for length in stride(from: buffer.count, through: 1, by: -1) {
            let candidate = String(buffer.suffix(length))
            guard let snippet = SnippetStore.shared.match(buffer: candidate) else { continue }
            let prefixCount = buffer.count - length
            if prefixCount > 0, snippet.expandAfterMode != 1 {
                let idx = buffer.index(buffer.startIndex, offsetBy: prefixCount - 1)
                let preceding = buffer[idx]
                switch snippet.expandAfterMode {
                case 2:  // non-alphabetic precedes
                    if preceding.isLetter { continue }
                default: // 0 = whitespace/non-word precedes
                    if preceding.isLetter || preceding.isNumber { continue }
                }
            }
            TELLog("[TELite] matched abbr='\(snippet.abbreviation)' mode=\(snippet.expandAfterMode) prefixCount=\(prefixCount)")
            let typed = candidate   // actual chars the user typed (before clearing buffer)
            buffer = ""
            injecting = true
            triggerExpansion(snippet: snippet, abbrevLength: length, typed: typed)
            return nil
        }

        return Unmanaged.passRetained(event)
    }

    // MARK: - Expansion orchestration

    private func triggerExpansion(snippet: Snippet, abbrevLength: Int, typed: String = "") {
        let snip = snippet
        // The trigger key was suppressed; abbrevLength-1 chars are in the focused field.
        let deleteCount = abbrevLength - 1

        // Brief delay so the focused app's AX accessibility tree reflects the
        // keystrokes that arrived just before this trigger (the abbreviation chars).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { [weak self] in
            guard let self else { return }

            switch snip.snippetType {
            case 0:
                let template = snip.content
                if FillInParser.hasFillIns(template) {
                    // Fill-ins: show form first, then AX-inject the result
                    self.handleFillIn(template: template, snippet: snip, deleteCount: deleteCount)
                } else {
                    let expanded = MacroExpander.expand(template, abbreviation: snip.abbreviation)
                    // Skip if the expansion is identical to what the user actually typed
                    // (e.g. case-insensitive autocorrect "THe"→"the" when user typed "the").
                    // Injecting the same text would just cause visible flicker with no benefit.
                    if expanded == typed {
                        TELLog("[TELite] skipped no-op expansion for '\(typed)'")
                        self.injecting = false
                        return
                    }
                    TELLog("[TELite] trigger abbr='\(snip.abbreviation)' template='\(template)' expanded='\(expanded)' deleteCount=\(deleteCount)")
                    self.injectExpansion(expanded, deleteCount: deleteCount)
                }
            case 2, 3:
                DispatchQueue.global(qos: .userInitiated).async {
                    do {
                        let result = try ScriptRunner.run(snip)
                        DispatchQueue.main.async {
                            // Script output may itself contain fill-in macros (e.g. --ndmlink
                            // outputs "[%fill:Link Text%](url)" — show the form before injecting)
                            if FillInParser.hasFillIns(result) {
                                self.handleFillIn(template: result, snippet: snip, deleteCount: deleteCount)
                            } else {
                                self.injectExpansion(result, deleteCount: deleteCount)
                            }
                        }
                    } catch {
                        DispatchQueue.main.async {
                            self.showError("Snippet '\(snip.label)' failed:\n\(error.localizedDescription)")
                        }
                    }
                }
            default:
                break
            }
        }
    }

    // MARK: - Fill-in form

    private func handleFillIn(template: String, snippet: Snippet, deleteCount: Int) {
        // Capture the editor app before the fill-in form steals focus
        let originalApp = NSWorkspace.shared.frontmostApplication
        let vc = FillInWindowController()
        vc.show(template: template, snippetLabel: snippet.label) { [weak self] values in
            guard let self else { return }
            guard let values else {
                // User cancelled — unlock injecting so normal typing resumes
                self.injecting = false
                return
            }
            var text = FillInParser.substitute(template, values: values)
            text = MacroExpander.expand(text, abbreviation: snippet.abbreviation)
            // Re-activate the original editor so AX/paste targets the right window
            originalApp?.activate(options: .activateIgnoringOtherApps)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                self.injectExpansion(text, deleteCount: deleteCount)
            }
        }
    }

    // MARK: - Text injection

    // Primary: AX API (reliable for native apps, TextEdit, etc.)
    // Fallback: Shift+Left select + Cmd+V paste (Chrome, Electron, etc.)
    // NOTE: injecting=true is already set by the caller (handle) before this runs.
    private func injectExpansion(_ text: String, deleteCount: Int) {
        // Handle %| cursor-placement marker: strip it out, remember how far back to move
        var injectText = text
        var cursorBack = 0
        if let pipeRange = injectText.range(of: "%|") {
            let after = String(injectText[pipeRange.upperBound...])
            injectText = String(injectText[..<pipeRange.lowerBound]) + after
            cursorBack = after.count
        }

        guard !injectText.isEmpty else { injecting = false; return }

        let (textParts, keyParts) = splitKeyMacros(injectText)
        let firstChunk = textParts.first ?? ""
        let remainingParts = Array(textParts.dropFirst())

        // 1st attempt: selection-based AX inject (native NSTextView, TextEdit, etc.)
        if tryAXInject(expansion: firstChunk, deleteCount: deleteCount) {
            processRemainingParts(remainingParts, keyParts: keyParts, cursorBack: cursorBack)
        // 2nd attempt: value-based AX inject (browsers, WKWebView apps, Drafts, etc.)
        // Sets kAXValueAttribute directly — works where kAXSelectedTextAttribute write is blocked.
        } else if remainingParts.isEmpty && keyParts.isEmpty,
                  tryAXInjectValue(expansion: injectText, deleteCount: deleteCount,
                                   cursorBack: cursorBack) {
            injecting = false
        } else {
            // Last resort: paste via clipboard
            pasteExpansion(text: injectText, deleteCount: deleteCount, cursorBack: cursorBack)
        }
    }

    // AX: extend selection backward by deleteCount, replace with expansion
    @discardableResult
    private func tryAXInject(expansion: String, deleteCount: Int) -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedAppRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide,
              kAXFocusedApplicationAttribute as CFString, &focusedAppRef) == .success,
              let focusedApp = focusedAppRef else { return false }

        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedApp as! AXUIElement,
              kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focused = focusedRef else { return false }

        let element = focused as! AXUIElement

        // Get current insertion-point range
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                            &rangeRef) == .success,
              let rv = rangeRef else { return false }

        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rv as! AXValue, .cfRange, &range) else { return false }

        // If the cursor is closer to the document start than the number of chars we
        // need to delete, the AX tree hasn't settled yet (stale position).  Bail out
        // so the caller falls through to the paste fallback instead of corrupting text
        // at the wrong position.
        guard range.location >= deleteCount else { return false }

        // Extend selection backward to cover the abbreviation chars already in the field
        let newLocation = range.location - deleteCount
        let newLength = deleteCount + range.length
        var newRange = CFRange(location: newLocation, length: newLength)
        guard let newRangeVal = AXValueCreate(.cfRange, &newRange) else { return false }
        guard AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                           newRangeVal) == .success else { return false }

        // Verify the range SET actually took effect. Safari/Chrome return .success for
        // kAXSelectedTextRangeAttribute SET but don't apply it to the web content —
        // "fake success". Detect this by reading the cursor back: if it didn't move to
        // newLocation, the web element isn't accepting AX writes → bail out so the caller
        // can try kAXValueAttribute injection instead.
        var checkRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                         &checkRef) == .success, let cr = checkRef {
            var checkRange = CFRange(location: 0, length: 0)
            AXValueGetValue(cr as! AXValue, .cfRange, &checkRange)
            if checkRange.location != newLocation {
                TELLog("[TELite] AX inject range-set unverified (fake success, browser?) — falling to value inject")
                return false
            }
        }

        // Replace the selection with the expansion text
        guard AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString,
                                           expansion as CFTypeRef) == .success else {
            TELLog("[TELite] AX inject FAILED for '\(expansion.prefix(40))'")
            return false
        }

        // Verify the text SET actually took effect. After real text replacement, the
        // selection collapses and the cursor advances past the expansion. If the selection
        // is still non-zero AND at the original newLocation (i.e., nothing moved), the
        // web content returned a fake success without applying the change.
        var postRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                          &postRef) == .success, let pr = postRef {
            var postRange = CFRange(location: 0, length: 0)
            AXValueGetValue(pr as! AXValue, .cfRange, &postRange)
            if postRange.length > 0 && postRange.location == newLocation {
                TELLog("[TELite] AX inject text-set fake-success (loc=\(postRange.location) sel=\(postRange.length)) — falling to value inject")
                return false
            }
        }

        TELLog("[TELite] AX inject OK cursor=\(range.location) delete=\(deleteCount)")
        return true
    }

    // Value-based AX injection: reads kAXValueAttribute, splices the expansion in at the
    // cursor position (removing deleteCount preceding chars), then writes it back.
    // Works in browsers (Safari/Chrome WebContent) and WKWebView apps where
    // kAXSelectedTextAttribute SET is not supported.
    // SKIPPED for text-area / document-level elements (NSTextView) where setting the
    // entire value would destroy existing document content.
    private func tryAXInjectValue(expansion: String, deleteCount: Int, cursorBack: Int) -> Bool {
        let systemWide = AXUIElementCreateSystemWide()
        var focusedAppRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide,
              kAXFocusedApplicationAttribute as CFString, &focusedAppRef) == .success,
              let focusedApp = focusedAppRef else { return false }
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedApp as! AXUIElement,
              kAXFocusedUIElementAttribute as CFString, &focusedRef) == .success,
              let focused = focusedRef else { return false }
        let element = focused as! AXUIElement

        // Only use value injection for single-line text field roles.
        // kAXTextAreaRole (NSTextView, browser <textarea>) stores whole document content —
        // setting kAXValueAttribute would replace everything, so we skip it.
        var roleRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleRef) == .success,
           let role = roleRef as? String {
            let safeRoles: Set<String> = [kAXTextFieldRole as String, kAXComboBoxRole as String,
                                          "AXSearchField"]
            guard safeRoles.contains(role) else {
                TELLog("[TELite] AX value inject skipped — role=\(role)")
                return false
            }
        }

        // Read cursor position and current field value (handle both String and NSAttributedString)
        var rangeRef: CFTypeRef?
        var valueRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString,
                                            &rangeRef) == .success, let rv = rangeRef,
              AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString,
                                            &valueRef) == .success
        else { return false }

        let currentValue: String
        if let str = valueRef as? String {
            currentValue = str
        } else if let attrStr = valueRef as? NSAttributedString {
            currentValue = attrStr.string
        } else {
            TELLog("[TELite] AX value inject — unreadable value type")
            return false
        }

        var range = CFRange(location: 0, length: 0)
        AXValueGetValue(rv as! AXValue, .cfRange, &range)
        guard range.location >= deleteCount else { return false }

        // Splice: remove deleteCount chars before cursor, insert expansion
        let ns = currentValue as NSString
        let before = ns.substring(to: range.location - deleteCount)
        let after  = ns.substring(from: range.location)
        let newValue = before + expansion + after

        guard AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString,
                                           newValue as CFTypeRef) == .success else {
            TELLog("[TELite] AX value inject FAILED")
            return false
        }

        // Position cursor: after expansion, then back for %| if needed
        let insertEnd = (before as NSString).length + (expansion as NSString).length - cursorBack
        var newRange = CFRange(location: max(0, insertEnd), length: 0)
        if let rangeVal = AXValueCreate(.cfRange, &newRange) {
            AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, rangeVal)
        }
        TELLog("[TELite] AX value inject OK cursor=\(range.location) delete=\(deleteCount)")
        return true
    }

    // After AX injection of the first chunk, send any %key: macros and append trailing text
    private func processRemainingParts(_ textParts: [String], keyParts: [String], cursorBack: Int = 0) {
        func doNext(_ idx: Int) {
            if idx >= keyParts.count && idx >= textParts.count {
                if cursorBack > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        self.moveCursorLeft(cursorBack)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                            self.injecting = false
                        }
                    }
                } else {
                    injecting = false
                }
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if idx < keyParts.count { self.sendKeyMacro(keyParts[idx]) }
                if idx < textParts.count, !textParts[idx].isEmpty {
                    self.tryAXInject(expansion: textParts[idx], deleteCount: 0)
                }
                doNext(idx + 1)
            }
        }
        if keyParts.isEmpty && textParts.isEmpty {
            if cursorBack > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                    self.moveCursorLeft(cursorBack)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) {
                        self.injecting = false
                    }
                }
            } else {
                injecting = false
            }
        } else {
            doNext(0)
        }
    }

    // Pasteboard fallback (Chrome, etc.): select backward then paste
    // NOTE: injecting=true already set by caller.
    private func pasteExpansion(text: String, deleteCount: Int, cursorBack: Int = 0) {
        let (textParts, keyParts) = splitKeyMacros(text)
        let pb = NSPasteboard.general
        let savedItems = pb.pasteboardItems?.map { item -> NSPasteboardItem in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        } ?? []

        // Select the abbreviation chars that are still in the field, then wait for the
        // target app's event loop (Notes WKWebView, IntelliJ Java/AWT, etc.) to actually
        // apply the selection before we paste — without this delay Cmd+V fires before the
        // Shift+Left events are processed, leaving the selection unset.
        if deleteCount > 0 { selectPrecedingChars(deleteCount) }
        let pasteDelay: DispatchTime = deleteCount > 0 ? .now() + 0.08 : .now()

        func doNextPart(_ idx: Int) {
            if idx >= textParts.count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    if cursorBack > 0 { self.moveCursorLeft(cursorBack) }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        pb.clearContents()
                        if !savedItems.isEmpty { pb.writeObjects(savedItems) }
                        self.injecting = false
                    }
                }
                return
            }
            let chunk = textParts[idx]
            if !chunk.isEmpty {
                pb.clearContents()
                pb.setString(chunk, forType: .string)
                sendCmdV()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if idx < keyParts.count { self.sendKeyMacro(keyParts[idx]) }
                doNextPart(idx + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: pasteDelay) { doNextPart(0) }
    }

    // Split "hello%key:tab%world" into (["hello","world"], ["tab"])
    private func splitKeyMacros(_ text: String) -> ([String], [String]) {
        var texts: [String] = []
        var keys: [String] = []
        let parts = text.components(separatedBy: "%key:")
        texts.append(parts[0])
        for part in parts.dropFirst() {
            if let end = part.range(of: "%") {
                keys.append(String(part[part.startIndex..<end.lowerBound]))
                texts.append(String(part[end.upperBound...]))
            } else {
                texts.append(part)
            }
        }
        return (texts, keys)
    }

    // MARK: - Keystrokes

    private func sendCmdV() {
        let src = CGEventSource(stateID: .combinedSessionState)
        if let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true) {
            down.flags = .maskCommand
            down.post(tap: .cgAnnotatedSessionEventTap)
        }
        if let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) {
            up.flags = .maskCommand
            up.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    // Extend selection leftward by N chars — Cmd+V then replaces the selection.
    // Works in Chrome, Safari, native fields, and Terminal (unlike CGEvent Delete).
    private func selectPrecedingChars(_ count: Int) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<count {
            if let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: true) {
                down.flags = .maskShift
                down.post(tap: .cgAnnotatedSessionEventTap)
            }
            if let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: false) {
                up.flags = .maskShift
                up.post(tap: .cgAnnotatedSessionEventTap)
            }
        }
    }

    private func sendBackspaces(_ count: Int) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<count {
            if let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Delete), keyDown: true) {
                down.flags = []
                down.post(tap: .cgAnnotatedSessionEventTap)
            }
            if let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Delete), keyDown: false) {
                up.flags = []
                up.post(tap: .cgAnnotatedSessionEventTap)
            }
        }
    }

    // Move insertion point left without selecting (implements %| cursor placement)
    private func moveCursorLeft(_ count: Int) {
        guard count > 0 else { return }
        let src = CGEventSource(stateID: .combinedSessionState)
        for _ in 0..<count {
            if let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: true) {
                down.flags = []
                down.post(tap: .cgAnnotatedSessionEventTap)
            }
            if let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_LeftArrow), keyDown: false) {
                up.flags = []
                up.post(tap: .cgAnnotatedSessionEventTap)
            }
        }
    }

    private func sendKeyMacro(_ key: String) {
        let src = CGEventSource(stateID: .combinedSessionState)
        let vk: CGKeyCode?
        switch key.lowercased() {
        case "tab":    vk = CGKeyCode(kVK_Tab)
        case "enter":  vk = CGKeyCode(kVK_Return)
        case "return": vk = CGKeyCode(kVK_Return)
        case "esc":    vk = CGKeyCode(kVK_Escape)
        default:       vk = nil
        }
        guard let code = vk else { return }
        if let down = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: true) {
            down.flags = []
            down.post(tap: .cgAnnotatedSessionEventTap)
        }
        if let up = CGEvent(keyboardEventSource: src, virtualKey: code, keyDown: false) {
            up.flags = []
            up.post(tap: .cgAnnotatedSessionEventTap)
        }
    }

    // MARK: - Helpers

    private func characterFor(event: CGEvent) -> String? {
        var actualLen = 0
        var buf = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &actualLen, unicodeString: &buf)
        guard actualLen > 0 else { return nil }
        return String(utf16CodeUnits: Array(buf.prefix(actualLen)), count: actualLen)
    }

    private func isNavigationKey(_ keyCode: Int64) -> Bool {
        let nav: Set<Int64> = [
            Int64(kVK_LeftArrow), Int64(kVK_RightArrow),
            Int64(kVK_UpArrow), Int64(kVK_DownArrow),
            Int64(kVK_Home), Int64(kVK_End),
            Int64(kVK_PageUp), Int64(kVK_PageDown),
            Int64(kVK_ForwardDelete),
        ]
        return nav.contains(keyCode)
    }

    private func checkAccessibility() -> Bool {
        // Check silently — our custom alert handles the guidance. Using prompt:true
        // would open System Settings AND return false, causing a redundant double-dialog.
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: false] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "TELite Script Error"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
