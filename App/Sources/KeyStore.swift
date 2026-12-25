import Foundation
import Security

/// Where the player's OpenAI key is kept (S9.5). Never in the preferences, a log or an error.
@MainActor
protocol KeyStore: AnyObject {
    /// Looks without reading the key, so the Mac never asks for permission just for this.
    var hasKey: Bool { get }
    func save(_ key: String) throws
    func remove() throws
    /// The Mac may ask the player for permission first, and waits for the answer.
    func read() async throws -> String
}

/// The Mac's Keychain.
final class KeychainStore: KeyStore {
    /// Only the Keychain's own error number.
    struct Failure: Error { let status: OSStatus }

    private let item = KeychainStore.item

    private nonisolated static var item: [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword, kSecAttrService: "Tirando",
            kSecAttrAccount: "OpenAI key",
        ]
    }

    var hasKey: Bool {
        let question = item.merging([kSecReturnAttributes: true]) { $1 }
        var found: CFTypeRef?
        return SecItemCopyMatching(question as CFDictionary, &found) == errSecSuccess
    }

    func save(_ key: String) throws {
        let new = item.merging([
            kSecValueData: Data(key.utf8), kSecAttrLabel: "Tirando: OpenAI key",
        ]) { $1 }
        var status = SecItemAdd(new as CFDictionary, nil)
        if status == errSecDuplicateItem {
            try remove()
            status = SecItemAdd(new as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw Failure(status: status) }
    }

    func remove() throws {
        let status = SecItemDelete(item as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Failure(status: status)
        }
    }

    /// Away from the main thread, so the app goes on while the Mac asks.
    func read() async throws -> String {
        try await withCheckedThrowingContinuation { waiting in
            DispatchQueue.global(qos: .userInitiated).async {
                let question = Self.item.merging([kSecReturnData: true]) { $1 }
                var found: CFTypeRef?
                let status = SecItemCopyMatching(question as CFDictionary, &found)
                if status == errSecSuccess, let data = found as? Data {
                    waiting.resume(returning: String(decoding: data, as: UTF8.self))
                } else {
                    waiting.resume(throwing: Failure(status: status))
                }
            }
        }
    }
}

/// For tests, which must never touch the real Keychain (AppSettings.swift).
final class MemoryKeyStore: KeyStore {
    struct Failure: Error {}

    private(set) var secret: String?
    /// Refuses to keep, to delete or to give.
    var isBroken = false

    var hasKey: Bool { secret != nil }

    func save(_ key: String) throws {
        if isBroken { throw Failure() }
        secret = key
    }

    func remove() throws {
        if isBroken { throw Failure() }
        secret = nil
    }

    func read() async throws -> String {
        guard !isBroken, let secret else { throw Failure() }
        return secret
    }
}
