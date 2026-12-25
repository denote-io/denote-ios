import Foundation
@testable import Denote

/// An in-memory core for one vault. Nothing in it is real data. Methods say `@MainActor` because
/// they would otherwise take the isolation of the protocol, which has none.
@MainActor
final class FakeBridge: DenoteBridge {
    var files: [String: String] = [:]
    var folders: Set<String> = []
    var status = SyncStatus(state: .notConfigured)
    var runSucceeds = true
    /// Thrown by the next call that changes or reads something.
    var failNext: BridgeError?
    /// Runs inside the next `read`, to act while the file is being read.
    var duringRead: (() -> Void)?
    private(set) var calls: [String] = []
    private var counters = EventCounters()

    func provide() async throws -> any DenoteBridge { self }

    /// A change that arrives through sync.
    func syncWrites(_ path: String, _ content: String) {
        files[path] = content
        counters.applied += 1
    }

    private func record(_ call: String) throws {
        calls.append(call)
        if let error = failNext {
            failNext = nil
            throw error
        }
    }

    private func note(_ path: String) throws -> Note {
        guard let content = files[path] else { throw BridgeError(kind: "not-found", message: "\(path) is gone") }
        return Note(path: path, content: content, revision: "r:\(content)")
    }

    @MainActor func events() async throws -> EventCounters { counters }

    @MainActor func vaults() async throws -> [VaultInfo] { [] }

    @MainActor func createVault(name: String) async throws -> VaultInfo {
        try record("createVault:\(name)")
        return VaultInfo(scopeId: name, name: name, path: "/vaults/\(name)", encrypted: false)
    }

    @MainActor func entries(vault: String) async throws -> [Entry] {
        folders.map { Entry(path: $0, name: $0.lastPathName, isFolder: true, modifiedMs: 0, size: 0) }
            + files.map { path, content in
                Entry(path: path, name: path.lastPathName, isFolder: false, modifiedMs: 0, size: UInt64(content.utf8.count))
            }
    }

    @MainActor func read(vault: String, path: String) async throws -> Note {
        try record("read:\(path)")
        let note = try note(path)
        duringRead?()
        duringRead = nil
        return note
    }

    @MainActor func write(vault: String, path: String, content: String, expectedRevision: String?) async throws -> Note {
        try record("write:\(path)")
        if let expectedRevision, try note(path).revision != expectedRevision {
            throw BridgeError(kind: "conflict", message: "\(path) changed")
        }
        files[path] = content
        return try note(path)
    }

    @MainActor func createNote(vault: String, path: String, content: String) async throws -> Note {
        try record("create:\(path)")
        guard files[path] == nil else { throw BridgeError(kind: "conflict", message: "\(path) already exists") }
        files[path] = content
        return try note(path)
    }

    @MainActor func createFolder(vault: String, path: String) async throws {
        try record("createFolder:\(path)")
        folders.insert(path)
    }

    @MainActor func rename(vault: String, from: String, to: String) async throws {
        try record("rename:\(from):\(to)")
        files[to] = files.removeValue(forKey: from)
    }

    @MainActor func trash(vault: String, path: String) async throws {
        try record("trash:\(path)")
        files[path] = nil
    }

    @MainActor func search(vault: String, query: String) async throws -> [SearchHit] {
        try record("search:\(query)")
        return files.keys.filter { $0.contains(query) }.map { SearchHit(path: $0, line: 0, snippet: $0) }
    }

    @MainActor func appendDaily(vault: String, date: String, text: String) async throws -> Note {
        try record("daily:\(date):\(text)")
        files["Daily/\(date).md", default: ""] += text
        return try note("Daily/\(date).md")
    }

    @MainActor func syncStatus() async throws -> SyncStatus { status }

    private func change(_ call: String, to state: SyncState? = nil) throws -> SyncStatus {
        try record(call)
        if let state { status.state = state }
        return status
    }

    @MainActor func syncConfigure(_ setup: SyncSetup) async throws -> SyncStatus { try change("configure", to: .idle) }
    @MainActor func syncPair(code: String, deviceName: String) async throws -> SyncStatus {
        try change("pair:\(code):\(deviceName)", to: .idle)
    }
    @MainActor func syncUnlock(passphrase: String) async throws -> SyncStatus { try change("unlock", to: .idle) }

    @MainActor func syncRun() async throws -> SyncStatus {
        try record("run")
        status.lastRun = SyncLastRun(finishedAt: "2026-01-05T10:00:00+00:00", ok: runSucceeds, message: "Synced")
        return status
    }

    @MainActor func syncCancel() async throws { try record("cancel") }
    @MainActor func syncSetOptions(_ options: SyncOptions) async throws -> SyncStatus {
        status.options = options
        return try change("options", to: options.paused ? .paused : .idle)
    }
    @MainActor func syncEnrollVault(scopeId: String) async throws -> SyncStatus { try change("enroll:\(scopeId)") }
    @MainActor func syncDownloadVault(syncId: String, name: String) async throws -> SyncStatus {
        try change("download:\(syncId):\(name)")
    }
    @MainActor func syncStopVault(syncId: String) async throws -> SyncStatus { try change("stop:\(syncId)") }
    @MainActor func syncConfirmDeletions(syncId: String) async throws -> SyncStatus { try change("confirm:\(syncId)") }
    @MainActor func syncResolve(conflictId: String, choice: ConflictChoice) async throws -> SyncStatus {
        try change("resolve:\(conflictId):\(choice.rawValue)")
    }
    @MainActor func syncDisconnect() async throws -> SyncStatus { try change("disconnect", to: .notConfigured) }
}

@MainActor
final class FakeLinkMemory: LinkMemory {
    var askBeforeOpening = true
}

/// Waits until `condition` holds, for work that runs on its own schedule.
@MainActor
func eventually(_ condition: () -> Bool) async -> Bool {
    for _ in 0..<200 {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
