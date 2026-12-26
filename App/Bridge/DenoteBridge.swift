import Foundation

/// A failure the shared core reported. `kind` is stable; `message` is ready to show.
nonisolated struct BridgeError: LocalizedError, Equatable {
    let kind: String
    let message: String

    var errorDescription: String? { message }
    var isConflict: Bool { kind == "conflict" }
}

/// Everything the app asks of the shared Denote core.
nonisolated protocol DenoteBridge: Sendable {
    func events() async throws -> EventCounters

    func vaults() async throws -> [VaultInfo]
    func createVault(name: String) async throws -> VaultInfo

    func entries(vault: String) async throws -> [Entry]
    func read(vault: String, path: String) async throws -> Note
    /// Refused with a conflict when the file is no longer at `expectedRevision`; nil always replaces it.
    func write(vault: String, path: String, content: String, expectedRevision: String?) async throws -> Note
    func createNote(vault: String, path: String, content: String) async throws -> Note
    func createFolder(vault: String, path: String) async throws
    func rename(vault: String, from: String, to: String) async throws
    func trash(vault: String, path: String) async throws
    func search(vault: String, query: String) async throws -> [SearchHit]
    /// Adds text to the daily note of `date` (`YYYY-MM-DD`), creating it when it is missing.
    func appendDaily(vault: String, date: String, text: String) async throws -> Note

    func syncStatus() async throws -> SyncStatus
    func syncConfigure(_ setup: SyncSetup) async throws -> SyncStatus
    /// Joins sync with the pairing code a computer shows.
    func syncPair(code: String, deviceName: String) async throws -> SyncStatus
    func syncUnlock(passphrase: String) async throws -> SyncStatus
    /// Runs one sync cycle and returns when it is done.
    func syncRun() async throws -> SyncStatus
    func syncCancel() async throws
    func syncSetOptions(_ options: SyncOptions) async throws -> SyncStatus
    func syncEnrollVault(scopeId: String) async throws -> SyncStatus
    func syncDownloadVault(syncId: String, name: String) async throws -> SyncStatus
    func syncStopVault(syncId: String) async throws -> SyncStatus
    func syncConfirmDeletions(syncId: String) async throws -> SyncStatus
    func syncResolve(conflictId: String, choice: ConflictChoice) async throws -> SyncStatus
    func syncDisconnect() async throws -> SyncStatus
}

/// Supplies the opened core; waits until it is ready.
typealias BridgeProvider = @MainActor () async throws -> any DenoteBridge
