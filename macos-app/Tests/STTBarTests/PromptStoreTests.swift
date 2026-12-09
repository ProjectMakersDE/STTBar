import XCTest
@testable import STTBar

final class PromptStoreTests: XCTestCase {
    private func dir() -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    // An unwritable install dir (read-only container, full disk) used to hit a
    // `try!` fallback in SettingsModel.init and crash the app at every launch.
    // The store must come up in memory instead so the app can still start.
    func testFallsBackToInMemoryStoreWhenDirectoryIsUnwritable() throws {
        let d = dir()
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: d.path) }
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: d.path)
        XCTAssertThrowsError(try PromptStore(directory: d, defaultBody: "X"))
        let store = PromptStore.loadOrFallback(directory: d, defaultPrompts: DefaultPrompt.seeds)
        XCTAssertFalse(store.prompts.isEmpty)
        XCTAssertNotNil(store.activePrompt)
    }

    func testLoadOrFallbackPersistsNormallyWhenWritable() throws {
        let d = dir()
        let store = PromptStore.loadOrFallback(directory: d, defaultPrompts: [PromptSeed(title: "T", body: "BODY")])
        XCTAssertEqual(store.activePrompt?.body, "BODY")
        let mirrored = try String(contentsOf: d.appendingPathComponent("active-prompt.txt"), encoding: .utf8)
        XCTAssertEqual(mirrored, "BODY")
    }

    func testSeedsDefaultAndMirrorsActiveFile() throws {
        let d = dir()
        let store = try PromptStore(directory: d, defaultBody: "DEFAULT_BODY")
        XCTAssertEqual(store.prompts.count, 1)
        XCTAssertEqual(store.activePrompt?.body, "DEFAULT_BODY")
        let mirrored = try String(contentsOf: d.appendingPathComponent("active-prompt.txt"), encoding: .utf8)
        XCTAssertEqual(mirrored, "DEFAULT_BODY")
    }

    func testAddSwitchAndPersist() throws {
        let d = dir()
        var store = try PromptStore(directory: d, defaultBody: "A")
        let id = try store.add(title: "Second", body: "B")
        try store.setActive(id)
        XCTAssertEqual(store.activePrompt?.body, "B")
        let mirrored = try String(contentsOf: d.appendingPathComponent("active-prompt.txt"), encoding: .utf8)
        XCTAssertEqual(mirrored, "B")
        // Reload from disk preserves state
        let reloaded = try PromptStore(directory: d, defaultBody: "A")
        XCTAssertEqual(reloaded.activePrompt?.body, "B")
        XCTAssertEqual(reloaded.prompts.count, 2)
    }

    func testUpdateActiveBodyRewritesMirror() throws {
        let d = dir()
        var store = try PromptStore(directory: d, defaultBody: "A")
        let id = store.activePrompt!.id
        try store.update(id, title: "Renamed", body: "A2")
        let mirrored = try String(contentsOf: d.appendingPathComponent("active-prompt.txt"), encoding: .utf8)
        XCTAssertEqual(mirrored, "A2")
    }

    func testUpdateStoresPreviousPromptVersion() throws {
        let d = dir()
        var store = try PromptStore(directory: d, defaultBody: "A")
        let id = store.activePrompt!.id
        try store.update(id, title: "Renamed", body: "B", note: "Changed")
        XCTAssertEqual(store.activePrompt?.versions.count, 1)
        XCTAssertEqual(store.activePrompt?.versions.first?.body, "A")
        XCTAssertEqual(store.activePrompt?.versions.first?.note, "Changed")
    }

    func testSeedsMultipleBuiltInPrompts() throws {
        let d = dir()
        let store = try PromptStore(directory: d, defaultPrompts: [
            PromptSeed(title: "DE", body: "A"),
            PromptSeed(title: "EN", body: "B"),
        ])

        XCTAssertEqual(store.prompts.map(\.title), ["DE", "EN"])
        XCTAssertEqual(store.activePrompt?.title, "DE")
    }

    func testMigratesLegacyBuiltInPromptAndKeepsVersion() throws {
        let d = dir()
        var old = try PromptStore(directory: d, defaultPrompts: [
            PromptSeed(title: "Agent-Standard (DE)", body: "old body with endpoint marker"),
        ])
        let id = old.activePrompt!.id
        try old.update(id, title: "Agent-Standard (DE)", body: "legacy body with endpoint marker")

        let migrated = try PromptStore(directory: d, defaultPrompts: [
            PromptSeed(title: "Agent V4 (DE)",
                       body: "new body",
                       legacyTitles: ["Agent-Standard (DE)"],
                       legacyBodyMarkers: ["endpoint marker"]),
            PromptSeed(title: "Agent V4 (EN output)", body: "english body"),
        ])

        XCTAssertEqual(migrated.prompts.first(where: { $0.id == id })?.title, "Agent V4 (DE)")
        XCTAssertEqual(migrated.prompts.first(where: { $0.id == id })?.body, "new body")
        XCTAssertEqual(migrated.prompts.first(where: { $0.id == id })?.versions.first?.body, "legacy body with endpoint marker")
        XCTAssertTrue(migrated.prompts.contains { $0.title == "Agent V4 (EN output)" })
    }

    // A shipped prompt is replaced by its successor only while it is still the
    // text that shipped. An edited copy is the user's and must survive.
    func testUpgradesOnlyUnmodifiedBuiltIn() throws {
        let successor = PromptSeed(title: "Agent (DE)", body: "new body",
                                   unmodifiedLegacy: ["Agent V4 (DE)": PromptSeed.fingerprint("shipped body")])
        let untouched = dir()
        _ = try PromptStore(directory: untouched, defaultPrompts: [PromptSeed(title: "Agent V4 (DE)", body: "shipped body")])
        let upgraded = try PromptStore(directory: untouched, defaultPrompts: [successor])
        XCTAssertEqual(upgraded.prompts.map(\.title), ["Agent (DE)"])
        XCTAssertEqual(upgraded.activePrompt?.body, "new body")
        XCTAssertEqual(upgraded.activePrompt?.versions.first?.body, "shipped body")

        let edited = dir()
        _ = try PromptStore(directory: edited, defaultPrompts: [PromptSeed(title: "Agent V4 (DE)", body: "my own wording")])
        let kept = try PromptStore(directory: edited, defaultPrompts: [successor])
        XCTAssertEqual(kept.prompts.map(\.title), ["Agent V4 (DE)", "Agent (DE)"])
        XCTAssertEqual(kept.activePrompt?.body, "my own wording")
    }

    func testBuiltInSeedsAreConsistent() {
        XCTAssertEqual(DefaultPrompt.seeds.first?.title, DefaultPrompt.dictationGermanTitle)
        XCTAssertEqual(Set(DefaultPrompt.seeds.map(\.title)).count, DefaultPrompt.seeds.count)
        for seed in DefaultPrompt.seeds {
            XCTAssertFalse(seed.body.isEmpty)
            XCTAssertEqual(DefaultPrompt.builtInBody(forTitle: seed.title), seed.body)
            XCTAssertNotNil(DefaultPrompt.counterpartTitle(of: seed.title, for: .en))
        }
        XCTAssertEqual(DefaultPrompt.counterpartTitle(of: DefaultPrompt.agentGermanTitle, for: .en), DefaultPrompt.agentEnglishTitle)
        XCTAssertNil(DefaultPrompt.counterpartTitle(of: "Mine", for: .en))
    }

    func testSecondPromptDefaultsPersistsAndSurvivesRemoval() throws {
        let d = dir()
        let seeds = [PromptSeed(title: "A", body: "a"), PromptSeed(title: "B", body: "b", isSecondDefault: true)]
        var store = try PromptStore(directory: d, defaultPrompts: seeds)
        XCTAssertEqual(store.activePrompt?.title, "A")
        XCTAssertEqual(store.secondPrompt?.title, "B")

        let mine = try store.add(title: "Mine", body: "m")
        try store.setSecond(mine)
        XCTAssertEqual(try PromptStore(directory: d, defaultPrompts: seeds).secondPrompt?.title, "Mine")

        try store.remove(mine)
        XCTAssertEqual(store.secondPrompt?.title, "A")
    }

    // A store written before the second prompt existed has no secondId.
    func testStoreWithoutSecondIdGetsTheDefault() throws {
        let d = dir()
        let json = #"{"activeId":"1","prompts":[{"id":"1","title":"A","body":"a","versions":[]},{"id":"2","title":"B","body":"b","versions":[]}]}"#
        try Data(json.utf8).write(to: d.appendingPathComponent("prompts.json"))
        let store = try PromptStore(directory: d, defaultPrompts: [PromptSeed(title: "B", body: "b", isSecondDefault: true)])
        XCTAssertEqual(store.activePrompt?.title, "A")
        XCTAssertEqual(store.secondPrompt?.title, "B")
    }
}
