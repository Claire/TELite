import Foundation
import AppKit

class MacroExpander {

    static func expand(_ template: String, abbreviation: String, depth: Int = 0) -> String {
        guard depth < 5 else { return template }

        var result = template

        // %%date:format%% — explicit date token
        result = expandDateMacros(result)

        // Bare strftime tokens (%B, %e, %Y, %I, %M, etc.)
        // Per-token substitution: each token is independently formatted and replaced,
        // so this works correctly even when mixed with fill-in macros or literal text.
        result = expandBareStrftimeTokens(result)

        // %clipboard
        if result.contains("%clipboard") {
            let clip = NSPasteboard.general.string(forType: .string) ?? ""
            result = result.replacingOccurrences(of: "%clipboard", with: clip)
        }

        // %%snippet:abbreviation%% — nested snippet expansion
        result = expandSnippetMacros(result, depth: depth)

        // %key: macros are left for the injection layer to emit as keystrokes

        return result
    }

    // For preview display: expand macros and render fill-in tokens as (name) placeholders
    // so the preview looks like TextExpander's own preview panel.
    static func expandForPreview(_ template: String, abbreviation: String) -> String {
        var result = expand(template, abbreviation: abbreviation)
        // Replace remaining fill tokens with (name) placeholders — modern and legacy formats
        // Modern: %filltext:name=NAME:...%  Legacy: %fill:NAME%
        for (pat, nameExtractor) in [
            (#"%fill(?:text|area|popup|part):([^%]*)%"#,
             { (s: String) -> String in
                 s.split(separator: ":").compactMap { p -> String? in
                     let str = String(p)
                     return str.hasPrefix("name=") ? String(str.dropFirst(5)) : nil
                 }.first ?? s
             } as (String) -> String),
            (#"%fill:([^%:]+)%"#,
             { (s: String) -> String in s } as (String) -> String),
        ] {
            guard let regex = try? NSRegularExpression(pattern: pat) else { continue }
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let paramsStr = ns.substring(with: match.range(at: 1))
                let name = nameExtractor(paramsStr)
                result = (result as NSString).replacingCharacters(in: match.range, with: "(\(name))")
            }
        }
        return result
    }

    // %%date:FORMAT%% where FORMAT is strftime-style
    private static func expandDateMacros(_ input: String) -> String {
        var result = input
        // Use .*? (non-greedy) so the format string inside %%date:...%% can itself
        // contain % characters (e.g. %%date:%A, %B %e, %Y%%).
        let pattern = #"%%date:(.*?)%%"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        // Replace in reverse so ranges stay valid
        for match in matches.reversed() {
            let fullRange = match.range
            let formatRange = match.range(at: 1)
            let format = ns.substring(with: formatRange)
            let expanded = formatDate(strftimeFormat: format)
            result = (result as NSString).replacingCharacters(in: fullRange, with: expanded)
        }
        return result
    }

    // Convert strftime-style format to DateFormatter and format now
    private static func formatDate(strftimeFormat: String) -> String {
        var fmt = strftimeFormat
        for (token, dfToken) in strftimeMappings {
            fmt = fmt.replacingOccurrences(of: token, with: dfToken)
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = fmt
        return df.string(from: Date())
    }

    // Expand bare strftime tokens that appear outside %%date:...%% wrappers.
    // Uses per-token substitution so it works correctly with mixed literal text,
    // fill-in macros, or any other non-strftime content in the same string.
    private static func expandBareStrftimeTokens(_ input: String) -> String {
        guard strftimeMappings.contains(where: { input.contains($0.0) }) || input.contains("%1I") else {
            return input
        }
        // Skip if there are %% wrappers (already handled) or other special macros
        guard !input.contains("%%") && !input.contains("%key:") &&
              !input.contains("%clipboard") && !input.contains("%snippet") else { return input }

        let now = Date()
        let locale = Locale(identifier: "en_US")

        // %1I — 12-hour without leading zero (non-standard, map to "h" format)
        var result = input
        if result.contains("%1I") {
            result = result.replacingOccurrences(of: "%1I", with: dateString(format: "h", date: now, locale: locale))
        }

        // Replace each strftime token with its formatted value independently
        for (token, dfFormat) in strftimeMappings {
            if result.contains(token) {
                result = result.replacingOccurrences(of: token, with: dateString(format: dfFormat, date: now, locale: locale))
            }
        }
        return result
    }

    private static func dateString(format: String, date: Date, locale: Locale) -> String {
        let df = DateFormatter()
        df.locale = locale
        df.dateFormat = format
        return df.string(from: date)
    }

    private static let strftimeMappings: [(String, String)] = [
        ("%A", "EEEE"), ("%a", "EEE"),
        ("%B", "MMMM"), ("%b", "MMM"),
        ("%Y", "yyyy"), ("%y", "yy"),
        ("%m", "MM"), ("%d", "dd"),
        ("%e", "d"),
        ("%H", "HH"), ("%I", "hh"), ("%l", "hh"),
        ("%M", "mm"), ("%S", "ss"),
        ("%p", "a"),
        ("%Z", "zzz"),
    ]

    private static func expandSnippetMacros(_ input: String, depth: Int) -> String {
        var result = input
        let pattern = #"%%snippet:([^%]+)%%"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        for match in matches.reversed() {
            let abbrevRange = match.range(at: 1)
            let abbrev = ns.substring(with: abbrevRange)
            if let nested = SnippetStore.shared.match(buffer: abbrev),
               nested.snippetType == 0 {
                let expanded = expand(nested.content, abbreviation: abbrev, depth: depth + 1)
                result = (result as NSString).replacingCharacters(in: match.range, with: expanded)
            }
        }
        return result
    }
}
