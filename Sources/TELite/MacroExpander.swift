import Foundation
import AppKit

class MacroExpander {

    static func expand(_ template: String, abbreviation: String, depth: Int = 0) -> String {
        guard depth < 5 else { return template }

        var result = template

        // %%date:format%% — explicit date token
        result = expandDateMacros(result)

        // Bare strftime content — TextExpander stores some date snippets as raw
        // strftime strings (e.g. "%A %b %e, %Y") without the %%date:...%% wrapper.
        // If the template consists entirely of strftime tokens and spaces/punctuation,
        // apply strftime expansion to the remaining %X tokens.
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
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        // Map common strftime tokens to DateFormatter patterns
        var fmt = strftimeFormat
        let mappings: [(String, String)] = [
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
        for (token, dfToken) in mappings {
            fmt = fmt.replacingOccurrences(of: token, with: dfToken)
        }
        df.dateFormat = fmt
        return df.string(from: Date())
    }

    // Expand bare strftime tokens that appear outside %%date:...%% wrappers.
    // TextExpander 5 stores some date snippets as raw format strings.
    private static func expandBareStrftimeTokens(_ input: String) -> String {
        // Only process if there are strftime-looking tokens and NO already-processed values
        let strftimeTokens: [String] = ["%A", "%a", "%B", "%b", "%Y", "%y", "%m", "%d",
                                         "%e", "%H", "%I", "%l", "%M", "%S", "%p", "%Z", "%1I"]
        guard strftimeTokens.contains(where: { input.contains($0) }) else { return input }
        // Skip if there are %% wrappers (already handled) or %key:/%clipboard/%snippet/%filltext
        guard !input.contains("%%") && !input.contains("%key:") &&
              !input.contains("%clipboard") && !input.contains("%snippet") &&
              !input.contains("%fill") else { return input }

        var result = input
        // Handle %1I (12-hour without leading zero) — not in DateFormatter natively
        result = result.replacingOccurrences(of: "%1I", with: "%I")  // map to padded, strip zero below
        // Map strftime to DateFormatter tokens
        let mappings: [(String, String)] = [
            ("%A", "EEEE"), ("%a", "EEE"),
            ("%B", "MMMM"), ("%b", "MMM"),
            ("%Y", "yyyy"), ("%y", "yy"),
            ("%m", "MM"), ("%d", "dd"), ("%e", "d"),
            ("%H", "HH"), ("%I", "hh"), ("%l", "hh"),
            ("%M", "mm"), ("%S", "ss"),
            ("%p", "a"), ("%Z", "zzz"),
        ]
        for (token, dfToken) in mappings {
            result = result.replacingOccurrences(of: token, with: dfToken)
        }
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US")
        df.dateFormat = result
        return df.string(from: Date())
    }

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
