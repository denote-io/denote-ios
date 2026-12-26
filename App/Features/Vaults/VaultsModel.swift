import Foundation
import Observation

@Observable
final class VaultsModel {
    private(set) var loading = true
    private(set) var vaults: [VaultInfo] = []
    private(set) var sync: SyncStatus?
    var error: String?

    @ObservationIgnored private let bridge: BridgeProvider

    init(bridge: @escaping BridgeProvider) { self.bridge = bridge }

    func refresh() async {
        do {
            let bridge = try await bridge()
            vaults = try await bridge.vaults()
            sync = try await bridge.syncStatus()
        } catch {
            report(error)
        }
        loading = false
    }

    func createVault(name: String) async {
        do {
            _ = try await bridge().createVault(name: name)
        } catch {
            report(error)
        }
        await refresh()
    }

    var syncSummary: String {
        guard let sync else { return "Sync is off. Tap to set it up." }
        return switch sync.state {
        case .notConfigured: "Sync is off. Tap to set it up."
        case .needsPassphrase: "Sync needs your passphrase."
        case .running: "Syncing…"
        case .paused: "Sync is paused."
        case .error: sync.lastRun?.message ?? "Sync failed."
        case .idle: sync.lastRun?.message ?? "Sync is on."
        }
    }

    private func report(_ error: any Error) {
        Log.app.error("Vaults: \(error.localizedDescription)")
        self.error = error.localizedDescription
    }
}
