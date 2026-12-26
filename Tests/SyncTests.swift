import Foundation
import Testing
@testable import Denote

@MainActor
struct SyncModelTests {
    private let bridge = FakeBridge()

    private func model(onConfigured: @escaping () -> Void = {}, onDisconnected: @escaping () -> Void = {}) -> SyncModel {
        SyncModel(bridge: bridge.provide, onConfigured: onConfigured, onDisconnected: onDisconnected)
    }

    @Test func pairingTrimsTheCodeSyncsAndStartsBackgroundSync() async {
        var started = false
        let model = model(onConfigured: { started = true })
        await model.pair(code: " denote-pair:1?x\n", deviceName: "Phone ")
        #expect(bridge.calls == ["pair:denote-pair:1?x:Phone", "run"])
        #expect(model.status?.state == .idle)
        #expect(started && !model.busy)
    }

    @Test func aFailedPairingIsReportedAndStartsNothing() async {
        var started = false
        let model = model(onConfigured: { started = true })
        bridge.failNext = BridgeError(kind: "state", message: "The code expired")
        await model.pair(code: "denote-pair:1?x", deviceName: "Phone")
        #expect(model.error == "The code expired")
        #expect(model.status?.state == .notConfigured)
        #expect(!started && !model.busy)
    }

    @Test func downloadingAVaultFetchesItsFiles() async {
        let model = model()
        await model.download(SyncVault(syncId: "v1", name: "Notes", state: .pendingMapping))
        #expect(bridge.calls == ["download:v1:Notes", "run"])
    }

    @Test func pausingKeepsTheOtherOptions() async {
        bridge.status = SyncStatus(state: .idle, options: SyncOptions(intervalMinutes: 30))
        let model = model()
        await model.refresh()
        await model.setPaused(true)
        #expect(bridge.status.options == SyncOptions(intervalMinutes: 30, paused: true))
    }

    @Test func disconnectingStopsBackgroundSync() async {
        var stopped = false
        bridge.status.state = .idle
        await model(onDisconnected: { stopped = true }).disconnect()
        #expect(stopped)
    }

    @Test(arguments: [
        "2026-01-05T10:00:00+00:00", "2026-01-05T10:00:00.123+00:00", "2026-01-05T10:00:00.123456789+00:00",
        "2026-01-05T10:00:00Z",
    ])
    func readsWhenTheLastSyncFinished(text: String) {
        let run = SyncLastRun(finishedAt: text, ok: true, message: "")
        #expect(run.finished == Date(timeIntervalSince1970: 1_767_607_200))
    }
}

@MainActor
struct SyncCoordinatorTests {
    private let bridge = FakeBridge()

    private func coordinator() -> SyncCoordinator {
        SyncCoordinator(bridge: bridge.provide, delay: .milliseconds(20))
    }

    @Test func manyChangesLeadToOneSync() async {
        bridge.status.state = .idle
        let sync = coordinator()
        for _ in 0..<5 { sync.vaultChanged() }
        #expect(sync.hasUnsentChanges)
        #expect(await eventually { !sync.hasUnsentChanges })
        #expect(bridge.calls == ["run"])
    }

    @Test func changesWaitWhenSyncFails() async {
        bridge.status.state = .idle
        bridge.runSucceeds = false
        let sync = coordinator()
        sync.vaultChanged()
        #expect(await eventually { bridge.calls == ["run"] })
        #expect(await !sync.run())
        #expect(sync.hasUnsentChanges)
        bridge.runSucceeds = true
        #expect(await sync.run())
        #expect(!sync.hasUnsentChanges)
    }

    @Test(arguments: [SyncState.notConfigured, .needsPassphrase, .paused])
    func doesNothingUntilTheUserSetsSyncUp(state: SyncState) async {
        bridge.status.state = state
        #expect(await coordinator().run())
        #expect(bridge.calls.isEmpty)
    }
}
