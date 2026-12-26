import Foundation
import Observation

/// Sync setup and status.
@Observable
final class SyncModel {
    private(set) var status: SyncStatus?
    private(set) var busy = false
    var error: String?

    @ObservationIgnored private let bridge: BridgeProvider
    @ObservationIgnored private let onConfigured: () -> Void
    @ObservationIgnored private let onDisconnected: () -> Void

    /// The callbacks start and stop background sync.
    init(
        bridge: @escaping BridgeProvider,
        onConfigured: @escaping () -> Void,
        onDisconnected: @escaping () -> Void
    ) {
        self.bridge = bridge
        self.onConfigured = onConfigured
        self.onDisconnected = onDisconnected
    }

    /// Reads the current status without marking the screen busy.
    func refresh() async {
        do {
            status = try await bridge().syncStatus()
        } catch {
            report(error)
        }
    }

    func configure(_ setup: SyncSetup) async {
        if await change({ try await $0.syncConfigure(setup) }) { onConfigured() }
    }

    /// Joins with a pairing code, scanned or typed, and fetches the list of shared vaults.
    func pair(code: String, deviceName: String) async {
        let paired = await change { bridge in
            _ = try await bridge.syncPair(code: code.trimmed, deviceName: deviceName.trimmed)
            return try await bridge.syncRun()
        }
        if paired { onConfigured() }
    }

    func unlock(passphrase: String) async { await change { try await $0.syncUnlock(passphrase: passphrase) } }

    func runNow() async { await change { try await $0.syncRun() } }

    func cancel() async {
        do {
            try await bridge().syncCancel()
        } catch {
            report(error)
        }
    }

    func setPaused(_ paused: Bool) async {
        guard var options = status?.options else { return }
        options.paused = paused
        await change { [options] in try await $0.syncSetOptions(options) }
    }

    /// Shares a local vault with the other devices.
    func enroll(_ vault: SyncVault) async {
        guard let scopeId = vault.scopeId else { return }
        await change { bridge in
            _ = try await bridge.syncEnrollVault(scopeId: scopeId)
            return try await bridge.syncRun()
        }
    }

    /// Adds a vault from another device and fetches its files.
    func download(_ vault: SyncVault) async {
        guard let syncId = vault.syncId else { return }
        await change { bridge in
            _ = try await bridge.syncDownloadVault(syncId: syncId, name: vault.name)
            return try await bridge.syncRun()
        }
    }

    func stop(_ vault: SyncVault) async {
        guard let syncId = vault.syncId else { return }
        await change { try await $0.syncStopVault(syncId: syncId) }
    }

    func confirmDeletions(_ vault: SyncVault) async {
        guard let syncId = vault.syncId else { return }
        await change { try await $0.syncConfirmDeletions(syncId: syncId) }
    }

    func resolve(_ conflict: SyncConflict, _ choice: ConflictChoice) async {
        await change { try await $0.syncResolve(conflictId: conflict.id, choice: choice) }
    }

    func disconnect() async {
        if await change({ try await $0.syncDisconnect() }) { onDisconnected() }
    }

    @discardableResult
    private func change(_ action: (any DenoteBridge) async throws -> SyncStatus) async -> Bool {
        busy = true
        defer { busy = false }
        do {
            status = try await action(bridge())
            return true
        } catch {
            report(error)
            await refresh()
            return false
        }
    }

    private func report(_ error: any Error) {
        Log.sync.error("Sync: \(error.localizedDescription)")
        self.error = error.localizedDescription
    }
}

nonisolated enum PairingCode {
    static func isValid(_ text: String) -> Bool { text.trimmed.hasPrefix("denote-pair:") }
}

nonisolated extension SyncLastRun {
    /// `finishedAt` is RFC 3339 with an optional fraction of varying length.
    var finished: Date? {
        try? Date(finishedAt.replacing(/\.\d+/, with: ""), strategy: .iso8601)
    }
}
