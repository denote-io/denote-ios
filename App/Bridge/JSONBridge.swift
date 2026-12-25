import DenoteBridgeFFI
import Foundation

/// `DenoteBridge` over the JSON envelopes of the Rust bridge:
/// `{"ok": value}` or `{"error": {"kind", "message"}}`.
nonisolated struct JSONBridge: DenoteBridge {
    /// Sends one method call and returns its envelope. Blocks until the call is done.
    typealias Transport = @Sendable (_ method: String, _ args: String) -> String

    private let transport: Transport

    init(transport: @escaping Transport = JSONBridge.native) {
        self.transport = transport
    }

    static let native: Transport = { method, args in
        let result = denote_call(method, args)
        defer { denote_free(result) }
        return String(cString: result)
    }

    /// Opens the core. Call once before anything else.
    func initialize(dataDir: String, vaultsDir: String, secretKey: String, appVersion: String) async throws {
        try await run("init", [
            "dataDir": dataDir, "vaultsDir": vaultsDir, "secretKey": secretKey, "appVersion": appVersion,
        ])
    }

    func events() async throws -> EventCounters { try await call("events") }

    func vaults() async throws -> [VaultInfo] { try await call("vaults.list") }

    func createVault(name: String) async throws -> VaultInfo {
        try await call("vaults.create", ["name": name])
    }

    func entries(vault: String) async throws -> [Entry] {
        try await call("files.list", ["vault": vault])
    }

    func read(vault: String, path: String) async throws -> Note {
        try await call("files.read", ["vault": vault, "path": path])
    }

    func write(vault: String, path: String, content: String, expectedRevision: String?) async throws -> Note {
        var args = ["vault": vault, "path": path, "content": content]
        args["expectedRevision"] = expectedRevision
        return try await call("files.write", args)
    }

    func createNote(vault: String, path: String, content: String) async throws -> Note {
        try await call("files.create", ["vault": vault, "path": path, "content": content])
    }

    func createFolder(vault: String, path: String) async throws {
        try await run("files.createFolder", ["vault": vault, "path": path])
    }

    func rename(vault: String, from: String, to: String) async throws {
        try await run("files.rename", ["vault": vault, "from": from, "to": to])
    }

    func trash(vault: String, path: String) async throws {
        try await run("files.trash", ["vault": vault, "path": path])
    }

    func search(vault: String, query: String) async throws -> [SearchHit] {
        try await call("files.search", ["vault": vault, "query": query])
    }

    func appendDaily(vault: String, date: String, text: String) async throws -> Note {
        try await call("files.appendDaily", ["vault": vault, "date": date, "text": text])
    }

    func syncStatus() async throws -> SyncStatus { try await call("sync.status") }

    func syncConfigure(_ setup: SyncSetup) async throws -> SyncStatus {
        try await call("sync.configure", setup)
    }

    func syncPair(code: String, deviceName: String) async throws -> SyncStatus {
        try await call("sync.pair", ["code": code, "deviceName": deviceName])
    }

    func syncUnlock(passphrase: String) async throws -> SyncStatus {
        struct Unlock: Encodable {
            let passphrase: String
            let remember = true
        }
        return try await call("sync.unlock", Unlock(passphrase: passphrase))
    }

    func syncRun() async throws -> SyncStatus { try await call("sync.run") }

    func syncCancel() async throws { try await run("sync.cancel") }

    func syncSetOptions(_ options: SyncOptions) async throws -> SyncStatus {
        try await call("sync.setOptions", options)
    }

    func syncEnrollVault(scopeId: String) async throws -> SyncStatus {
        try await call("sync.mapVault", ["action": "enroll", "scopeId": scopeId])
    }

    func syncDownloadVault(syncId: String, name: String) async throws -> SyncStatus {
        try await call("sync.downloadVault", ["syncId": syncId, "name": name])
    }

    func syncStopVault(syncId: String) async throws -> SyncStatus {
        try await call("sync.mapVault", ["action": "stop", "syncId": syncId])
    }

    func syncConfirmDeletions(syncId: String) async throws -> SyncStatus {
        try await call("sync.mapVault", ["action": "confirm-deletions", "syncId": syncId])
    }

    func syncResolve(conflictId: String, choice: ConflictChoice) async throws -> SyncStatus {
        try await call("sync.resolve", ["conflictId": conflictId, "choice": choice.rawValue])
    }

    func syncDisconnect() async throws -> SyncStatus { try await call("sync.disconnect") }
}

nonisolated private struct Envelope<Value: Decodable>: Decodable {
    struct Failure: Decodable {
        let kind: String
        let message: String
    }

    let ok: Value?
    let error: Failure?
}

/// Stands for the result of methods that return none.
nonisolated private struct Nothing: Codable {}

nonisolated extension JSONBridge {
    private func call<Value: Decodable & Sendable>(
        _ method: String,
        _ args: some Encodable & Sendable = [String: String]()
    ) async throws -> Value {
        guard let value: Value = try await send(method, args) else {
            throw BridgeError(kind: "state", message: "The native bridge returned no result")
        }
        return value
    }

    private func run(_ method: String, _ args: [String: String] = [:]) async throws {
        let _: Nothing? = try await send(method, args)
    }

    /// Calls block on files, key derivation or the network, so they stay off Swift's cooperative threads.
    private func send<Value: Decodable & Sendable>(
        _ method: String,
        _ args: some Encodable & Sendable
    ) async throws -> Value? {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    let json = String(decoding: try JSONEncoder().encode(args), as: UTF8.self)
                    let reply = Data(transport(method, json).utf8)
                    let envelope = try JSONDecoder().decode(Envelope<Value>.self, from: reply)
                    if let error = envelope.error {
                        throw BridgeError(kind: error.kind, message: error.message)
                    }
                    return envelope.ok
                })
            }
        }
    }
}
