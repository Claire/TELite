import Foundation

struct FillField {
    enum Kind {
        case text(defaultValue: String)
        case area(defaultValue: String)
        case popup(options: [String], defaultOption: String?)
    }
    let name: String
    let kind: Kind
    let marker: String   // original token to replace after submission
}

class FillInParser {

    static func hasFillIns(_ template: String) -> Bool {
        template.contains("%%filltext") || template.contains("%%fillarea") || template.contains("%%fillpopup")
    }

    static func parse(_ template: String) -> [FillField] {
        var fields: [FillField] = []
        var seen: Set<String> = []

        // %%filltext:name=NAME:default=VALUE%%  (default is optional)
        parsePattern(#"%%filltext:([^%]*)%%"#, in: template) { params, marker in
            let p = parseParams(params)
            guard let name = p["name"], !name.isEmpty else { return }
            if seen.contains(name) { return }
            seen.insert(name)
            fields.append(FillField(name: name, kind: .text(defaultValue: p["default"] ?? ""), marker: marker))
        }

        // %%fillarea:name=NAME:default=VALUE%%
        parsePattern(#"%%fillarea:([^%]*)%%"#, in: template) { params, marker in
            let p = parseParams(params)
            guard let name = p["name"], !name.isEmpty else { return }
            if seen.contains(name) { return }
            seen.insert(name)
            fields.append(FillField(name: name, kind: .area(defaultValue: p["default"] ?? ""), marker: marker))
        }

        // %%fillpopup:name=NAME:option1:option2:default=optionX:option3%%
        parsePopups(in: template, seen: &seen, into: &fields)

        return fields
    }

    // After user submits, replace all markers with collected values
    static func substitute(_ template: String, values: [String: String]) -> String {
        var result = template

        // Replace all filltext / fillarea markers (all occurrences of same name get same value)
        let patterns = [#"%%filltext:([^%]*)%%"#, #"%%fillarea:([^%]*)%%"#, #"%%fillpopup:([^%]*)%%"#]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let ns = result as NSString
            let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
            for match in matches.reversed() {
                let paramsStr = ns.substring(with: match.range(at: 1))
                let params = parseParams(paramsStr)
                guard let name = params["name"], let value = values[name] else { continue }
                result = (result as NSString).replacingCharacters(in: match.range, with: value)
            }
        }
        return result
    }

    // MARK: - Private helpers

    private static func parsePattern(_ pattern: String, in input: String,
                                      handler: (String, String) -> Void) {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let params = ns.substring(with: match.range(at: 1))
            let marker = ns.substring(with: match.range)
            handler(params, marker)
        }
    }

    // Parse "name=foo:default=bar" style param strings
    private static func parseParams(_ params: String) -> [String: String] {
        var result: [String: String] = [:]
        for part in params.split(separator: ":", omittingEmptySubsequences: false) {
            let str = String(part)
            if let eq = str.firstIndex(of: "=") {
                let key = String(str[str.startIndex..<eq])
                let value = String(str[str.index(after: eq)...])
                result[key] = value
            }
        }
        return result
    }

    private static func parsePopups(in input: String, seen: inout Set<String>, into fields: inout [FillField]) {
        let pattern = #"%%fillpopup:([^%]*)%%"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        for match in matches {
            let paramsStr = ns.substring(with: match.range(at: 1))
            let marker = ns.substring(with: match.range)
            let parts = paramsStr.split(separator: ":", omittingEmptySubsequences: false).map(String.init)

            var name = ""
            var options: [String] = []
            var defaultOption: String?

            for part in parts {
                if part.hasPrefix("name=") {
                    name = String(part.dropFirst(5))
                } else if part.hasPrefix("default=") {
                    let val = String(part.dropFirst(8))
                    defaultOption = val
                    options.append(val)
                } else if !part.isEmpty {
                    options.append(part)
                }
            }

            guard !name.isEmpty, !seen.contains(name) else { continue }
            seen.insert(name)
            _ = marker // marker captured per-occurrence but name is unique key
            fields.append(FillField(name: name, kind: .popup(options: options, defaultOption: defaultOption), marker: marker))
        }
    }
}
