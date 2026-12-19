import Foundation

class ImportController {

    // Parse a .textexpandersettings or .textexpanderbackup bundle directory.
    // Loads only plain text (type 0), AppleScript (type 2), and JS (type 3) snippets.
    static func importBundle(at url: URL) throws -> [Snippet] {
        let fm = FileManager.default
        let files = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)
        let groupFiles = files.filter { $0.lastPathComponent.hasPrefix("group_") && $0.pathExtension == "xml" }

        var snippets: [Snippet] = []
        for file in groupFiles {
            let parsed = try parseGroup(at: file)
            snippets.append(contentsOf: parsed)
        }
        return snippets
    }

    private static func parseGroup(at url: URL) throws -> [Snippet] {
        let data = try Data(contentsOf: url)
        guard let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return []
        }
        let groupName = plist["name"] as? String ?? ""
        let expandAfterMode = plist["expandAfterMode"] as? Int ?? 0
        guard let snippetPlists = plist["snippetPlists"] as? [[String: Any]] else {
            return []
        }

        var result: [Snippet] = []
        for s in snippetPlists {
            guard let abbrev = s["abbreviation"] as? String, !abbrev.isEmpty,
                  let content = s["plainText"] as? String else { continue }

            let snippetType = s["snippetType"] as? Int ?? 0
            // Skip RTF (type 1) and any other unsupported types
            guard snippetType == 0 || snippetType == 2 || snippetType == 3 else { continue }

            let abbrevMode = s["abbreviationMode"] as? Int ?? 0
            let caseInsensitive = (abbrevMode == 0)

            let snippet = Snippet(
                id: s["uuidString"] as? String ?? UUID().uuidString,
                abbreviation: abbrev,
                content: content,
                label: s["label"] as? String ?? abbrev,
                caseInsensitive: caseInsensitive,
                snippetType: snippetType,
                groupName: groupName,
                isEnabled: true,
                expandAfterMode: expandAfterMode
            )
            result.append(snippet)
        }
        return result
    }
}
