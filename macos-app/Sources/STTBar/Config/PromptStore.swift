import CryptoKit
import Foundation

struct PromptVersion: Codable, Identifiable, Equatable {
    var id: String = UUID().uuidString
    var date: Date = Date()
    var note: String
    var body: String
}

struct Prompt: Codable, Identifiable, Equatable {
    let id: String
    var title: String
    var body: String
    var versions: [PromptVersion]

    init(id: String, title: String, body: String, versions: [PromptVersion] = []) {
        self.id = id
        self.title = title
        self.body = body
        self.versions = versions
    }

    private enum CodingKeys: String, CodingKey { case id, title, body, versions }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        body = try container.decode(String.self, forKey: .body)
        versions = (try? container.decode([PromptVersion].self, forKey: .versions)) ?? []
    }
}

struct PromptSeed: Equatable {
    var title: String
    var body: String
    var legacyTitles: [String] = []
    var legacyBodyMarkers: [String] = []
    /// Earlier built-ins this seed replaces, as title -> fingerprint of the
    /// body that shipped. Only an untouched copy is upgraded; a prompt the user
    /// edited keeps its title and text, and the seed is added next to it.
    var unmodifiedLegacy: [String: String] = [:]
    /// The prompt the second LLM hotkey starts with.
    var isSecondDefault = false

    static func fingerprint(_ body: String) -> String {
        let digest = SHA256.hash(data: Data(body.trimmingCharacters(in: .whitespacesAndNewlines).utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

/// Persists named prompts to `prompts.json` and mirrors the active prompt body
/// to `active-prompt.txt`, which `.env`'s STT_POSTPROCESS_PROMPT_FILE points at.
struct PromptStore {
    private let directory: URL
    private let jsonURL: URL
    let activeFileURL: URL
    private(set) var prompts: [Prompt]
    private(set) var activeId: String
    /// Prompt of the second LLM hotkey (`SttMode.second`).
    private(set) var secondId: String

    var activePrompt: Prompt? { prompts.first { $0.id == activeId } }
    var secondPrompt: Prompt? { prompts.first { $0.id == secondId } }

    /// `secondId` is missing in stores written before the second prompt existed.
    private struct Persisted: Codable { var activeId: String; var secondId: String?; var prompts: [Prompt] }

    init(directory: URL, defaultBody: String) throws {
        try self.init(directory: directory,
                      defaultPrompts: [PromptSeed(title: "Agent-Standard (DE)", body: defaultBody)])
    }

    init(directory: URL, defaultPrompts: [PromptSeed]) throws {
        self.init(loading: directory, defaultPrompts: defaultPrompts)
        try persist()
    }

    /// Loads the store, falling back to an in-memory copy of the seeds when the
    /// directory cannot be written (read-only container, full disk). A launch
    /// must never die on prompt persistence; edits surface their own errors.
    static func loadOrFallback(directory: URL, defaultPrompts: [PromptSeed]) -> PromptStore {
        (try? PromptStore(directory: directory, defaultPrompts: defaultPrompts))
            ?? PromptStore(loading: directory, defaultPrompts: defaultPrompts)
    }

    private init(loading directory: URL, defaultPrompts: [PromptSeed]) {
        self.directory = directory
        self.jsonURL = directory.appendingPathComponent("prompts.json")
        self.activeFileURL = directory.appendingPathComponent("active-prompt.txt")
        let seeds = defaultPrompts.isEmpty
            ? [PromptSeed(title: "Agent-Standard (DE)", body: "")]
            : defaultPrompts
        if let data = try? Data(contentsOf: jsonURL),
           let p = try? JSONDecoder().decode(Persisted.self, from: data), !p.prompts.isEmpty {
            self.prompts = p.prompts
            self.activeId = p.prompts.contains { $0.id == p.activeId } ? p.activeId : p.prompts[0].id
            self.secondId = p.secondId ?? ""
        } else {
            self.prompts = seeds.map { Prompt(id: UUID().uuidString, title: $0.title, body: $0.body) }
            let seed = prompts[0]
            self.activeId = seed.id
            self.secondId = ""
        }
        migrateBuiltIns(seeds)
    }

    @discardableResult
    mutating func add(title: String, body: String) throws -> String {
        let p = Prompt(id: UUID().uuidString, title: title, body: body)
        prompts.append(p); try persist(); return p.id
    }

    mutating func update(_ id: String, title: String, body: String, note: String = "") throws {
        guard let i = prompts.firstIndex(where: { $0.id == id }) else { return }
        if prompts[i].body != body {
            let versionNote = note.isEmpty ? L("Vorherige Version", "Previous version") : note
            prompts[i].versions.insert(PromptVersion(note: versionNote, body: prompts[i].body), at: 0)
            prompts[i].versions = Array(prompts[i].versions.prefix(20))
        }
        prompts[i].title = title; prompts[i].body = body; try persist()
    }

    mutating func remove(_ id: String) throws {
        guard prompts.count > 1 else { return }
        prompts.removeAll { $0.id == id }
        if activeId == id { activeId = prompts[0].id }
        if secondId == id { secondId = activeId }
        try persist()
    }

    mutating func setActive(_ id: String) throws {
        guard prompts.contains(where: { $0.id == id }) else { return }
        activeId = id; try persist()
    }

    mutating func setSecond(_ id: String) throws {
        guard prompts.contains(where: { $0.id == id }) else { return }
        secondId = id; try persist()
    }

    private mutating func migrateBuiltIns(_ seeds: [PromptSeed]) {
        for seed in seeds {
            if let legacyIndex = prompts.firstIndex(where: { prompt in
                seed.legacyTitles.contains(prompt.title) ||
                    seed.legacyBodyMarkers.contains(where: { prompt.body.contains($0) }) ||
                    seed.unmodifiedLegacy[prompt.title] == PromptSeed.fingerprint(prompt.body)
            }) {
                migrate(promptAt: legacyIndex, to: seed)
                continue
            }
            if prompts.contains(where: { $0.title == seed.title }) { continue }
            prompts.append(Prompt(id: UUID().uuidString, title: seed.title, body: seed.body))
        }
        if !prompts.contains(where: { $0.id == activeId }), let first = prompts.first {
            activeId = first.id
        }
        if !prompts.contains(where: { $0.id == secondId }) {
            let title = seeds.first(where: \.isSecondDefault)?.title
            secondId = prompts.first { $0.title == title }?.id ?? activeId
        }
    }

    private mutating func migrate(promptAt index: Int, to seed: PromptSeed) {
        guard prompts.indices.contains(index) else { return }
        if prompts[index].body != seed.body {
            prompts[index].versions.insert(PromptVersion(note: L("Vor ", "Before ") + seed.title, body: prompts[index].body), at: 0)
            prompts[index].versions = Array(prompts[index].versions.prefix(20))
        }
        prompts[index].title = seed.title
        prompts[index].body = seed.body
    }

    private func persist() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Persisted(activeId: activeId, secondId: secondId, prompts: prompts))
        try data.write(to: jsonURL, options: .atomic)
        try (activePrompt?.body ?? "").write(to: activeFileURL, atomically: true, encoding: .utf8)
    }
}
