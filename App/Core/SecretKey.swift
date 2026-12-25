import Foundation
import Security

/// The 32-byte key that seals sync secrets in the core. It lives in the Keychain, never
/// leaves this device, and is readable after the first unlock so sync can run in the background.
nonisolated enum SecretKey {
    static let byteCount = 32

    static func loadOrCreate(account: String = "sync-secrets-v1") throws -> Data {
        if let key = try load(account) { return key }
        var key = Data(count: byteCount)
        let status = key.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, byteCount, $0.baseAddress!) }
        try check(status, "create the device key")

        var item = query(account)
        item[kSecValueData] = key
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        try check(SecItemAdd(item as CFDictionary, nil), "store the device key")
        return key
    }

    static func delete(account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status, "delete the device key") }
    }

    private static func load(_ account: String) throws -> Data? {
        var item = query(account)
        item[kSecReturnData] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status, "read the device key")
        guard let key = result as? Data, key.count == byteCount else {
            throw BridgeError(kind: "crypto", message: "The device key in the Keychain is damaged")
        }
        return key
    }

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "dev.mbianchi.denote", kSecAttrAccount: account]
    }

    private static func check(_ status: OSStatus, _ action: String) throws {
        guard status != errSecSuccess else { return }
        let reason = SecCopyErrorMessageString(status, nil) as String? ?? "error \(status)"
        throw BridgeError(kind: "crypto", message: "Unable to \(action): \(reason)")
    }
}
