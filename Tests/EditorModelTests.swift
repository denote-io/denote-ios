import Testing
@testable import Denote

@MainActor
struct EditorModelTests {
    private let bridge = FakeBridge()
    private let links = FakeLinkMemory()
    private let saves = Counter()

    private final class Counter { var count = 0 }

    init() { bridge.files["Ideas.md"] = "first draft" }

    private func editor(path: String = "Ideas.md", autosaveDelay: Duration = .seconds(60)) -> EditorModel {
        EditorModel(
            bridge: bridge.provide, vault: "/vaults/Demo", path: path, links: links, autosaveDelay: autosaveDelay
        ) { [saves] in saves.count += 1 }
    }

    private func loaded(autosaveDelay: Duration = .seconds(60)) async -> EditorModel {
        let editor = editor(autosaveDelay: autosaveDelay)
        await editor.load()
        return editor
    }

    private func conflicted() async -> EditorModel {
        let editor = await loaded()
        editor.edit("my phone text")
        bridge.syncWrites("Ideas.md", "laptop text")
        await editor.flush()
        return editor
    }

    @Test func opensANoteRenderedAndAnEmptyOneForTyping() async {
        #expect(await loaded().preview)
        bridge.files["Ideas.md"] = "  \n"
        #expect(await !loaded().preview)
    }

    @Test func nothingIsWrittenBeforeTheNoteWasRead() async {
        let editor = editor()
        editor.edit("too early")
        await editor.flush()
        #expect(bridge.files["Ideas.md"] == "first draft")
    }

    @Test func autosavesOnceAfterTypingPauses() async {
        let editor = await loaded(autosaveDelay: .milliseconds(50))
        editor.edit("a")
        editor.edit("ab")
        #expect(editor.dirty)
        #expect(await eventually { !editor.dirty })
        #expect(bridge.files["Ideas.md"] == "ab")
        #expect(bridge.calls.filter { $0 == "write:Ideas.md" }.count == 1)
        #expect(saves.count == 1)
    }

    @Test func flushSavesWithoutWaitingAndOnlyWhenNeeded() async {
        let editor = await loaded()
        editor.edit("leaving now")
        await editor.flush()
        await editor.flush()
        #expect(bridge.files["Ideas.md"] == "leaving now")
        #expect(saves.count == 1)
    }

    @Test func eachSaveBuildsOnTheOneBefore() async {
        let editor = await loaded()
        for text in ["one", "two", "three"] {
            editor.edit(text)
            await editor.flush()
        }
        #expect(bridge.files["Ideas.md"] == "three")
        #expect(!editor.conflict)
    }

    @Test func aSyncedChangeUnderUnsavedEditsBecomesAConflict() async {
        let editor = await conflicted()
        #expect(editor.conflict)
        #expect(bridge.files["Ideas.md"] == "laptop text")
        #expect(editor.content == "my phone text")
        #expect(saves.count == 0)
    }

    @Test func keepMineOverwritesTheSyncedVersion() async {
        let editor = await conflicted()
        await editor.keepMine()
        #expect(bridge.files["Ideas.md"] == "my phone text")
        #expect(!editor.conflict && !editor.dirty)
    }

    @Test func keepMineWorksAfterTheAlertClosedItself() async {
        let editor = await conflicted()
        editor.conflict = false
        await editor.keepMine()
        #expect(bridge.files["Ideas.md"] == "my phone text")
    }

    @Test func takeTheirsLoadsTheSyncedVersion() async {
        let editor = await conflicted()
        let loads = editor.loads
        await editor.takeTheirs()
        #expect(editor.content == "laptop text")
        #expect(editor.loads == loads + 1)
        #expect(!editor.conflict && !editor.dirty)
    }

    @Test func leavingDuringAConflictKeepsTheTextInACopy() async throws {
        bridge.files["Projects/plan.md"] = "first"
        let editor = editor(path: "Projects/plan.md")
        await editor.load()
        editor.edit("my phone text")
        bridge.syncWrites("Projects/plan.md", "laptop text")
        await editor.leave()

        #expect(bridge.files["Projects/plan.md"] == "laptop text")
        let copy = try #require(bridge.files.first { $0.value == "my phone text" }?.key)
        #expect(copy.hasPrefix("Projects/plan (unsaved ") && copy.hasSuffix(").md"))
        #expect(!editor.conflict && !editor.dirty && saves.count == 1)
    }

    @Test func leavingWithoutAConflictMakesNoCopy() async {
        let editor = await loaded()
        editor.edit("done")
        await editor.leave()
        #expect(bridge.files == ["Ideas.md": "done"])
    }

    @Test func reloadsACleanNoteWhenSyncAppliesChanges() async {
        let editor = await loaded()
        editor.preview = false
        await editor.reloadIfSyncApplied()
        bridge.syncWrites("Ideas.md", "laptop text")
        await editor.reloadIfSyncApplied()
        #expect(editor.content == "laptop text")
        #expect(!editor.preview, "a reload keeps the chosen mode")
    }

    @Test func keepsUnsavedTextWhenSyncAppliesChanges() async {
        let editor = await loaded()
        await editor.reloadIfSyncApplied()
        editor.edit("my phone text")
        bridge.syncWrites("Other.md", "unrelated")
        await editor.reloadIfSyncApplied()
        #expect(editor.content == "my phone text")
    }

    @Test func keepsTextTypedWhileASyncedVersionIsRead() async {
        let editor = await loaded()
        await editor.reloadIfSyncApplied()
        bridge.syncWrites("Ideas.md", "laptop text")
        bridge.duringRead = { editor.edit("typed meanwhile") }
        await editor.reloadIfSyncApplied()
        #expect(editor.content == "typed meanwhile")
        await editor.flush()
        #expect(editor.conflict, "the synced version is not lost either")
    }

    @Test func aFailedSaveKeepsTheTextAndReportsTheError() async {
        let editor = await loaded()
        bridge.failNext = BridgeError(kind: "io", message: "The disk is full")
        editor.edit("unsaved text")
        await editor.flush()
        #expect(editor.error == "The disk is full")
        #expect(editor.dirty)
        #expect(editor.content == "unsaved text")
    }

    @Test func aMissingNoteIsReportedAndCannotBeEdited() async {
        let editor = editor(path: "Gone.md")
        await editor.load()
        #expect(editor.error != nil)
        #expect(!editor.loading && !editor.canEdit)
    }

    @Test func aLinkOpensANoteOrSaysThatItIsMissing() async {
        bridge.files["Projects/Garden plan.md"] = "beds"
        let editor = await loaded()
        await editor.openLink(NoteLinks.wikiURI("Garden plan"))
        #expect(editor.openNote == "Projects/Garden plan.md")
        await editor.openLink(NoteLinks.wikiURI("Nowhere"))
        #expect(editor.error == "No note named Nowhere in this vault")
    }

    @Test func anExternalLinkAsksUntilToldNotTo() async {
        let editor = await loaded()
        await editor.openLink("https://example.com")
        #expect(editor.confirmLink == "https://example.com")
        #expect(editor.openExternal == nil)

        editor.allowLink("https://example.com", dontAskAgain: true)
        #expect(editor.confirmLink == nil)
        #expect(editor.openExternal == "https://example.com")

        await editor.openLink("https://example.org")
        #expect(editor.confirmLink == nil)
        #expect(editor.openExternal == "https://example.org")
    }
}
