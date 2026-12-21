import Foundation

struct Snippet: Identifiable, Codable {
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

    private static let storageURL: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = support.appendingPathComponent("TELite")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("snippets.json")
    }()

    private init() {
        let saved = UserDefaults.standard.stringArray(forKey: "TELite.disabledGroups") ?? []
        disabledGroups = Set(saved)
    }

    // MARK: - Persistence

    func loadFromDisk() {
        guard let data = try? Data(contentsOf: Self.storageURL),
              let decoded = try? JSONDecoder().decode([Snippet].self, from: data),
              !decoded.isEmpty else { return }
        snippets = decoded
        rebuildIndex()
    }

    private func saveToDisk() {
        guard let data = try? JSONEncoder().encode(snippets) else { return }
        try? data.write(to: Self.storageURL, options: .atomic)
    }

    // MARK: - Mutations (each saves to disk)

    func load(_ newSnippets: [Snippet]) {
        snippets = newSnippets
        rebuildIndex()
        saveToDisk()
    }

    func add(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        snippets.append(snippet)
        rebuildIndex()
        saveToDisk()
    }

    func remove(id: String) {
        snippets.removeAll { $0.id == id }
        rebuildIndex()
        saveToDisk()
    }

    func setGroup(_ name: String, enabled: Bool) {
        if enabled { disabledGroups.remove(name) }
        else        { disabledGroups.insert(name) }
        UserDefaults.standard.set(Array(disabledGroups), forKey: "TELite.disabledGroups")
        rebuildIndex()
    }

    // MARK: - Lookup

    func match(buffer: String) -> Snippet? {
        index[buffer.lowercased()] ?? index[buffer]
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
