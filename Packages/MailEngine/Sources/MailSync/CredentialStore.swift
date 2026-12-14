import Foundation
import Security

/// Account secrets in the Keychain, one generic-password item per account.
/// Never written to the database, logs or defaults.
public struct CredentialStore: Sendable {
    public let service: String

    public init(service: String) {
        self.service = service
    }

    public func save(_ secret: String, for accountId: String) throws {
        let query = baseQuery(accountId)
        let attributes: [CFString: Any] = [
            kSecValueData: Data(secret.utf8),
            kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw KeychainError(status: status) }
    }

    public func secret(for accountId: String) throws -> String? {
        var query = baseQuery(accountId)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw KeychainError(status: status) }
        return String(decoding: data, as: UTF8.self)
    }

    public func delete(for accountId: String) throws {
        let status = SecItemDelete(baseQuery(accountId) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError(status: status) }
    }

    private func baseQuery(_ accountId: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: accountId]
    }
}

public struct KeychainError: Error, Equatable, Sendable {
    public let status: OSStatus
}
