import Foundation
import JavaScriptCore

enum ScriptError: Error, LocalizedError {
    case appleScript(String)
    case javaScript(String)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .appleScript(let m): return "AppleScript error: \(m)"
        case .javaScript(let m): return "JavaScript error: \(m)"
        case .emptyResult: return "Script returned empty result"
        }
    }
}

class ScriptRunner {

    // MARK: - AppleScript
    // Verified mechanism: NSAppleScript, entry point on textexpander(abbreviation)

    static func runAppleScript(_ source: String, abbreviation: String) throws -> String {
        // Sanitize abbreviation for embedding in a string literal
        let safeAbbrev = abbreviation.replacingOccurrences(of: "\\", with: "\\\\")
                                     .replacingOccurrences(of: "\"", with: "\\\"")
        let caller = """
        \(source)
        return textexpander("\(safeAbbrev)")
        """
        var errorDict: NSDictionary?
        guard let script = NSAppleScript(source: caller) else {
            throw ScriptError.appleScript("Could not create script object")
        }
        let descriptor = script.executeAndReturnError(&errorDict)
        if let err = errorDict {
            let msg = err["NSAppleScriptErrorMessage"] as? String
                   ?? err[NSAppleScript.errorMessage] as? String
                   ?? "Unknown AppleScript error"
            throw ScriptError.appleScript(msg)
        }
        return descriptor.stringValue ?? ""
    }

    // MARK: - JavaScript (in-process via JavaScriptCore)
    // Verified: JSContext with SMTEJavaScriptIOParam bridge

    static func runJavaScript(_ source: String, abbreviation: String) throws -> String {
        let ctx = JSContext()!
        var jsException: String?
        ctx.exceptionHandler = { _, ex in
            jsException = ex?.toString()
        }

        // Inject TextExpander's IO param object (TELite version)
        let ioParam = JSValue(newObjectIn: ctx)!
        ioParam.setValue(abbreviation, forProperty: "abbreviation")
        ctx.setObject(ioParam, forKeyedSubscript: "TextExpander" as NSString)

        let result = ctx.evaluateScript(source)
        if let ex = jsException {
            throw ScriptError.javaScript(ex)
        }
        return result?.toString() ?? ""
    }

    // MARK: - JavaScript for Automation (JXA via osascript subprocess)
    // Verified: "Terminating osascript JavaScript task" string in binary

    static func runJXA(_ source: String, abbreviation: String) throws -> String {
        let safeAbbrev = abbreviation.replacingOccurrences(of: "\\", with: "\\\\")
                                     .replacingOccurrences(of: "\"", with: "\\\"")
        // Wrap: inject abbreviation as a local variable before the user's script body
        let wrapped = "var theAbbreviation = \"\(safeAbbrev)\";\n\(source)"

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = ["-l", "JavaScript", "-e", wrapped]

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        try proc.run()

        // Timeout: kill after 10 seconds
        let deadline = DispatchTime.now() + .seconds(10)
        DispatchQueue.global().asyncAfter(deadline: deadline) {
            if proc.isRunning { proc.terminate() }
        }
        proc.waitUntilExit()

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

        guard proc.terminationStatus == 0 else {
            let msg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "JXA failed"
            throw ScriptError.javaScript(msg)
        }
        return String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // MARK: - Shell script (shebang-based: Ruby, Python, bash, etc.)

    static func runShellScript(_ source: String, abbreviation: String) throws -> String {
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("telite_\(UUID().uuidString)")
        try source.write(to: tmpURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: NSNumber(value: 0o755)],
                                               ofItemAtPath: tmpURL.path)
        defer { try? FileManager.default.removeItem(at: tmpURL) }

        let proc = Process()
        proc.executableURL = tmpURL
        proc.arguments = []
        // Pass abbreviation and inherit environment (needed for pbpaste, $HOME, etc.)
        var env = ProcessInfo.processInfo.environment
        env["TE_ABBREVIATION"] = abbreviation
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        try proc.run()
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(10)) {
            if proc.isRunning { proc.terminate() }
        }
        proc.waitUntilExit()

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()

        guard proc.terminationStatus == 0 else {
            let msg = String(data: errData, encoding: .utf8)?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "Shell script failed"
            throw ScriptError.javaScript(msg)
        }
        return String(data: outData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    // MARK: - Dispatch

    static func run(_ snippet: Snippet) throws -> String {
        switch snippet.snippetType {
        case 2:
            return try runAppleScript(snippet.content, abbreviation: snippet.abbreviation)
        case 3:
            // Shebang scripts (Ruby, Python, bash, etc.) — run as shell script
            if snippet.content.hasPrefix("#!") {
                return try runShellScript(snippet.content, abbreviation: snippet.abbreviation)
            }
            // JXA uses ObjC bridge APIs; otherwise pure JavaScript via JSContext
            let isJXA = snippet.content.contains("ObjC.") || snippet.content.contains("$.") ||
                        snippet.content.contains("Application(")
            if isJXA {
                return try runJXA(snippet.content, abbreviation: snippet.abbreviation)
            } else {
                return try runJavaScript(snippet.content, abbreviation: snippet.abbreviation)
            }
        default:
            throw ScriptError.emptyResult
        }
    }
}
