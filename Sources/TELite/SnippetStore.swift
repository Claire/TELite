import Foundation

struct Snippet: Identifiable {
    let id: String           // uuidString
    let abbreviation: String
    let content: String      // plainText or script source
    let label: String
    let caseInsensitive: Bool
    let snippetType: Int     // 0=plain, 2=applescript, 3=js/jxa
    let groupName: String
}

class SnippetStore {
    static let shared = SnippetStore()

    private(set) var snippets: [Snippet] = []

    // normalized-abbreviation -> Snippet
    private var index: [String: Snippet] = [:]
    private(set) var longestAbbreviationLength = 0

    private init() {}

    func load(_ newSnippets: [Snippet]) {
        snippets = newSnippets
        rebuildIndex()
        NSLog("TELite: loaded \(snippets.count) snippets, longestAbbrev=\(longestAbbreviationLength)")
    }

    func match(buffer: String) -> Snippet? {
        index[buffer.lowercased()] ?? index[buffer]
    }

    func add(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        snippets.append(snippet)
        rebuildIndex()
    }

    func remove(id: String) {
        snippets.removeAll { $0.id == id }
        rebuildIndex()
    }

    private func rebuildIndex() {
        index = [:]
        longestAbbreviationLength = 0
        for s in snippets {
            let key = s.caseInsensitive ? s.abbreviation.lowercased() : s.abbreviation
            index[key] = s
            if s.abbreviation.count > longestAbbreviationLength {
                longestAbbreviationLength = s.abbreviation.count
            }
        }
    }
}
