import Foundation

struct Snippet: Identifiable {
    let id: String
    let abbreviation: String
    let content: String
    let label: String
    let caseInsensitive: Bool
    let snippetType: Int        // 0=plain, 2=applescript, 3=js/jxa
    let groupName: String
    var isEnabled: Bool         // per-snippet toggle
    // Group-level "Expand when" setting from TextExpander:
    //   0 = whitespace precedes abbreviation (default)
    //   1 = immediately (no preceding-char requirement)
    //   2 = any non-alphabetic character precedes
    let expandAfterMode: Int
}

class SnippetStore {
    static let shared = SnippetStore()

    private(set) var snippets: [Snippet] = []
    private(set) var disabledGroups: Set<String> = []

    // normalized abbreviation -> Snippet (enabled ones only)
    private var index: [String: Snippet] = [:]
    private(set) var longestAbbreviationLength = 0

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: "TELite.disabledGroups") ?? []
        disabledGroups = Set(saved)
    }

    func load(_ newSnippets: [Snippet]) {
        snippets = newSnippets
        rebuildIndex()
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

    func setGroup(_ name: String, enabled: Bool) {
        if enabled { disabledGroups.remove(name) }
        else        { disabledGroups.insert(name) }
        UserDefaults.standard.set(Array(disabledGroups), forKey: "TELite.disabledGroups")
        rebuildIndex()
    }

    func isEffectivelyEnabled(_ snippet: Snippet) -> Bool {
        snippet.isEnabled && !disabledGroups.contains(snippet.groupName)
    }

    private func rebuildIndex() {
        index = [:]
        longestAbbreviationLength = 0
        for s in snippets {
            guard isEffectivelyEnabled(s), !s.abbreviation.isEmpty else { continue }
            let key = s.caseInsensitive ? s.abbreviation.lowercased() : s.abbreviation
            index[key] = s
            if s.abbreviation.count > longestAbbreviationLength {
                longestAbbreviationLength = s.abbreviation.count
            }
        }
    }
}
