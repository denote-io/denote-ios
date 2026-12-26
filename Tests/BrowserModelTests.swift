import Foundation
import Testing
@testable import Denote

@MainActor
struct BrowserModelTests {
    private let bridge = FakeBridge()

    init() {
        bridge.folders = ["Projects", "Projects/Old"]
        bridge.files = ["note 10.md": "", "note 2.md": "", "Projects/plan.md": "x"]
    }

    private func browser(_ folder: String = "", onChanged: @escaping () -> Void = {}) -> BrowserModel {
        BrowserModel(bridge: bridge.provide, vault: "/vaults/Demo", folder: folder, onChanged: onChanged)
    }

    @Test func listsAFoldersChildrenWithFoldersFirst() async {
        let root = browser()
        await root.refresh()
        #expect(root.children.map(\.name) == ["Projects", "note 2.md", "note 10.md"])
        let projects = browser("Projects")
        await projects.refresh()
        #expect(projects.children.map(\.path) == ["Projects/Old", "Projects/plan.md"])
    }

    @Test func createsANoteInTheOpenFolderAndOpensIt() async {
        var changes = 0
        let model = browser("Projects") { changes += 1 }
        await model.createNote(name: " Garden ")
        #expect(model.created == "Projects/Garden.md")
        #expect(model.children.contains { $0.name == "Garden.md" })
        #expect(changes == 1)
    }

    @Test func aFailedChangeIsReportedAndNotSynced() async {
        var changes = 0
        let model = browser("Projects") { changes += 1 }
        await model.createNote(name: "plan")
        #expect(model.error == "Projects/plan.md already exists")
        #expect(model.created == nil && changes == 0)
    }

    @Test func renamesWithinTheFolderAndTrashes() async throws {
        let model = browser("Projects")
        await model.refresh()
        let plan = try #require(model.children.first { $0.name == "plan.md" })
        await model.rename(plan, to: "roadmap.md")
        #expect(bridge.files["Projects/roadmap.md"] == "x")
        let roadmap = try #require(model.children.first { $0.name == "roadmap.md" })
        await model.trash(roadmap)
        #expect(bridge.files["Projects/roadmap.md"] == nil)
        #expect(model.notice == "roadmap.md moved to trash")
    }

    @Test func capturesIntoTheLocalDaysNote() async throws {
        let model = browser()
        let day = try #require(Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 23, minute: 50)))
        await model.capture("buy seeds", on: day)
        #expect(bridge.calls.contains("daily:2026-01-05:buy seeds"))
        #expect(model.notice == "Added to Daily/2026-01-05.md")
    }

    @Test func searchesAndClears() async {
        let model = browser()
        await model.search("plan")
        #expect(model.hits.map(\.path) == ["Projects/plan.md"])
        await model.search("  ")
        #expect(model.hits.isEmpty && !model.searching)
    }

    @Test func showsFilesThatSyncBrought() async {
        let model = browser()
        await model.refresh()
        await model.reloadIfSyncApplied()
        bridge.syncWrites("new.md", "hello")
        await model.reloadIfSyncApplied()
        #expect(model.children.contains { $0.name == "new.md" })
    }
}
