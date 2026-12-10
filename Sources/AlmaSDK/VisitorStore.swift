import Foundation
import Security

/// Minimal secret storage so tests can swap the Keychain out.
protocol AlmaSecretStore: AnyObject {
    func read() -> String?
    func write(_ value: String)
    func delete()
}

/// Keychain-backed store (generic password, this-device-only, readable after first unlock).
final class KeychainSecretStore: AlmaSecretStore {
    private let service: String
    private let account: String

    init(service: String = "se.nomar.alma", account: String = "visitor-id") {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    func read() -> String? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func write(_ value: String) {
        let data = Data(value.utf8)
        let update = SecItemUpdate(
            baseQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary
        )
        if update == errSecItemNotFound {
            var add = baseQuery
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    func delete() {
        SecItemDelete(baseQuery as CFDictionary)
    }
}

/// Stable visitor id: 32 lowercase hex chars (a UUID without dashes).
final class VisitorIdentity {
    private let store: AlmaSecretStore
    private let lock = NSLock()
    private var cached: String?

    init(store: AlmaSecretStore = KeychainSecretStore()) {
        self.store = store
    }

    static func isValid(_ id: String) -> Bool {
        id.utf8.count == 32 && id.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    static func generate() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    var visitorId: String {
        lock.lock()
        defer { lock.unlock() }
        if let cached { return cached }
        if let stored = store.read(), Self.isValid(stored) {
            cached = stored
            return stored
        }
        return createLocked()
    }

    /// Forgets the stored id and makes a new one.
    @discardableResult
    func reset() -> String {
        lock.lock()
        defer { lock.unlock() }
        store.delete()
        return createLocked()
    }

    private func createLocked() -> String {
        let id = Self.generate()
        store.write(id)
        cached = id
        return id
    }
}
