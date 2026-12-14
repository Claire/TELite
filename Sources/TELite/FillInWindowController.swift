import AppKit
import WebKit

class FillInWindowController: NSWindowController, WKScriptMessageHandler, WKNavigationDelegate {

    private var webView: WKWebView?
    private var completion: (([String: String]?) -> Void)?
    private var fields: [FillField] = []

    // Show fill-in form for the given template and call completion with field values (or nil on cancel)
    func show(template: String, snippetLabel: String, completion: @escaping ([String: String]?) -> Void) {
        self.completion = completion
        self.fields = FillInParser.parse(template)

        let config = WKWebViewConfiguration()
        let contentController = WKUserContentController()

        // Receive form submit from JS
        contentController.add(self, name: "fillSubmit")
        contentController.add(self, name: "fillCancel")

        // Inject submit/cancel wiring after page loads
        let submitScript = """
        document.addEventListener('DOMContentLoaded', function() {
            var form = document.getElementById('telite-form');
            if (form) {
                form.addEventListener('submit', function(e) {
                    e.preventDefault();
                    var data = {};
                    var els = form.elements;
                    for (var i = 0; i < els.length; i++) {
                        var el = els[i];
                        if (el.name && el.type !== 'submit') {
                            data[el.name] = (el.type === 'select-one')
                                ? el.options[el.selectedIndex].text
                                : el.value;
                        }
                    }
                    window.webkit.messageHandlers.fillSubmit.postMessage(data);
                });
            }
            var cancelBtn = document.getElementById('telite-cancel');
            if (cancelBtn) {
                cancelBtn.addEventListener('click', function() {
                    window.webkit.messageHandlers.fillCancel.postMessage({});
                });
            }
        });
        """
        contentController.addUserScript(
            WKUserScript(source: submitScript, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        )

        config.userContentController = contentController

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 480, height: 400), configuration: config)
        webView.navigationDelegate = self
        self.webView = webView

        let html = buildHTML(fields: fields, label: snippetLabel)

        // Load with base URL pointing to Resources so OSX_Fill.js resolves
        let baseURL = Bundle.main.resourceURL
        webView.loadHTMLString(html, baseURL: baseURL)

        let window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 480, height: 400),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        window.title = snippetLabel.isEmpty ? "Fill In" : snippetLabel
        window.contentView = webView
        window.isReleasedWhenClosed = false
        window.level = .floating
        window.center()

        // Handle window close (cancel)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(windowWillClose(_:)),
            name: NSWindow.willCloseNotification,
            object: window
        )

        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func windowWillClose(_ notification: Notification) {
        NotificationCenter.default.removeObserver(self)
        let c = completion
        completion = nil
        c?(nil)
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController,
                                didReceive message: WKScriptMessage) {
        switch message.name {
        case "fillSubmit":
            let values = message.body as? [String: String] ?? [:]
            complete(with: values)
        case "fillCancel":
            complete(with: nil)
        default:
            break
        }
    }

    private func complete(with values: [String: String]?) {
        NotificationCenter.default.removeObserver(self)
        window?.close()
        let c = completion
        completion = nil
        c?(values)
    }

    // MARK: - HTML generation

    private func buildHTML(fields: [FillField], label: String) -> String {
        var rows = ""
        for field in fields {
            rows += buildRow(field)
        }
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <script src="OSX_Fill.js"></script>
        <style>
        body { font-family: -apple-system, sans-serif; font-size: 13px; padding: 16px; margin: 0; background: #f5f5f5; }
        h3 { margin: 0 0 12px 0; font-size: 14px; color: #333; }
        .row { margin-bottom: 10px; }
        label { display: block; font-weight: 500; margin-bottom: 3px; color: #444; }
        input[type=text], textarea, select {
            width: 100%; box-sizing: border-box; padding: 5px 7px;
            border: 1px solid #ccc; border-radius: 4px; font-size: 13px;
            font-family: -apple-system, sans-serif; background: white;
        }
        textarea { resize: vertical; min-height: 80px; }
        .buttons { margin-top: 14px; display: flex; gap: 8px; justify-content: flex-end; }
        button { padding: 5px 18px; border-radius: 5px; font-size: 13px; cursor: pointer; }
        button[type=submit] { background: #007AFF; color: white; border: none; }
        button[type=submit]:hover { background: #0066DD; }
        #telite-cancel { background: #eee; border: 1px solid #ccc; color: #333; }
        </style>
        </head>
        <body onload="setFocus()">
        <form id="telite-form">
        <h3>\(escapeHTML(label))</h3>
        \(rows)
        <div class="buttons">
          <button type="button" id="telite-cancel">Cancel</button>
          <button type="submit">Insert</button>
        </div>
        </form>
        </body>
        </html>
        """
    }

    private func buildRow(_ field: FillField) -> String {
        let nameAttr = escapeHTML(field.name)
        var input = ""
        switch field.kind {
        case .text(let def):
            let defVal = escapeHTML(def)
            input = """
            <input type="text" name="\(nameAttr)" value="\(defVal)"
                   oninput="handleDuplicates(this)">
            """
        case .area(let def):
            let defVal = escapeHTML(def)
            input = """
            <textarea name="\(nameAttr)" oninput="handleDuplicates(this)">\(defVal)</textarea>
            """
        case .popup(let options, let defaultOption):
            var optionTags = ""
            for opt in options {
                let sel = (opt == defaultOption) ? " selected" : ""
                optionTags += "<option\(sel)>\(escapeHTML(opt))</option>"
            }
            input = """
            <select name="\(nameAttr)" onchange="handleDuplicates(this)">\(optionTags)</select>
            """
        }
        return """
        <div class="row">
          <label>\(nameAttr)</label>
          \(input)
        </div>
        """
    }

    private func escapeHTML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
