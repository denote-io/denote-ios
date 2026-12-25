import Foundation
import Synchronization
import Testing
@testable import Denote

struct JSONBridgeTests {
    private func arguments(of json: String) throws -> NSDictionary {
        try #require(JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary)
    }

    @Test func errorsKeepTheirKindAndMessage() async {
        let bridge = JSONBridge { _, _ in #"{"error":{"kind":"conflict","message":"It changed"}}"# }
        let error = await #expect(throws: BridgeError.self) { try await bridge.trash(vault: "v", path: "a.md") }
        #expect(error?.isConflict == true)
        #expect(error?.localizedDescription == "It changed")
    }

    @Test func aMissingResultIsAnError() async {
        let bridge = JSONBridge { _, _ in #"{"ok":null}"# }
        await #expect(throws: BridgeError.self) { try await bridge.vaults() }
        await #expect(throws: Never.self) { try await bridge.syncCancel() }
    }

    @Test func storageSettingsUseTheCoresNames() async throws {
        let sent = Mutex("")
        let bridge = JSONBridge { _, args in
            sent.withLock { $0 = args }
            return #"{"error":{"kind":"state","message":""}}"#
        }
        let storage = SyncStorage.webDAV(.init(url: "https://dav.example.com", username: "u", password: "p"))
        let setup = SyncSetup(mode: .join, deviceName: "Phone", passphrase: "x", backend: storage)
        _ = try? await bridge.syncConfigure(setup)
        #expect(try arguments(of: sent.withLock { $0 }) == [
            "mode": "join", "deviceName": "Phone", "passphrase": "x", "rememberPassphrase": true,
            "backend": ["kind": "webdav", "url": "https://dav.example.com", "username": "u", "password": "p"],
        ])
    }
}

/// The app's Swift side against the real Rust core, in a temporary folder.
/// One test, because the core opens once per process.
struct NativeCoreTests {
    @Test func theRealCoreServesTheWholeProtocol() async throws {
        let account = "test-\(UUID().uuidString)"
        let key = try SecretKey.loadOrCreate(account: account)
        defer { try? SecretKey.delete(account: account) }
        #expect(key.count == SecretKey.byteCount)
        #expect(try SecretKey.loadOrCreate(account: account) == key, "the key is kept")

        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let bridge = JSONBridge()
        try await bridge.initialize(
            dataDir: folder.appending(path: "data").path(),
            vaultsDir: folder.appending(path: "vaults").path(),
            secretKey: key.base64EncodedString(),
            appVersion: "0.0.0-test"
        )

        let vault = try await bridge.createVault(name: "Notes")
        #expect(try await bridge.vaults() == [vault])
        try await bridge.createFolder(vault: vault.path, path: "Projects")
        let note = try await bridge.createNote(vault: vault.path, path: "Projects/è 🌱.md", content: "beds\n")
        let saved = try await bridge.write(
            vault: vault.path, path: note.path, content: "beds and peas\n", expectedRevision: note.revision
        )
        let error = await #expect(throws: BridgeError.self) {
            try await bridge.write(vault: vault.path, path: note.path, content: "x", expectedRevision: note.revision)
        }
        #expect(error?.isConflict == true)
        #expect(try await bridge.read(vault: vault.path, path: note.path) == saved)
        #expect(try await bridge.search(vault: vault.path, query: "PEAS").map(\.line) == [1])

        try await bridge.rename(vault: vault.path, from: note.path, to: "Projects/plan.md")
        #expect(try await bridge.entries(vault: vault.path).map(\.path) == ["Projects", "Projects/plan.md"])
        try await bridge.trash(vault: vault.path, path: "Projects/plan.md")
        #expect(try await bridge.entries(vault: vault.path).map(\.path) == ["Projects"])
        #expect(try await bridge.appendDaily(vault: vault.path, date: "2026-01-05", text: "hi").content.hasSuffix("hi\n"))

        #expect(try await bridge.syncStatus().state == .notConfigured)
        #expect(try await bridge.events().applied == 0)
        await #expect(throws: BridgeError.self) {
            try await bridge.syncPair(code: "denote-pair:not-a-code", deviceName: "Phone")
        }
    }
}
