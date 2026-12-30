import Foundation
import Security

public enum KeychainError: LocalizedError, Sendable {
    case osStatus(OSStatus, operation: String)

    public var errorDescription: String? {
        switch self {
        case .osStatus(let status, let operation):
            let message = (SecCopyErrorMessageString(status, nil) as String?) ?? "OSStatus \(status)"
            return "Keychain \(operation) failed: \(message)"
        }
    }
}

/// Stores user-supplied BYOK API keys exclusively in macOS Keychain (never plaintext UserDefaults or files).
/// Explicitly sets kSecAttrSynchronizable = false and propagates OSStatus errors.
public enum KeychainStore {
    private static let service = "com.crispvanelabs.tesselfold.apikeys"

    public static func saveSecret(_ secret: String, forAccount account: String) throws {
        let trimmed = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            try deleteSecret(forAccount: account)
            return
        }

        let encoded = Data(trimmed.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse!
        ]

        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: encoded,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus == errSecItemNotFound {
            var newItem = query
            newItem[kSecValueData as String] = encoded
            newItem[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            let addStatus = SecItemAdd(newItem as CFDictionary, nil)
            if addStatus != errSecSuccess {
                throw KeychainError.osStatus(addStatus, operation: "save")
            }
            return
        }
        throw KeychainError.osStatus(updateStatus, operation: "update")
    }

    public static func readSecret(forAccount account: String) throws -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse!,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        if status == errSecItemNotFound {
            return ""
        }
        guard status == errSecSuccess, let data = item as? Data else {
            throw KeychainError.osStatus(status, operation: "read")
        }
        return String(decoding: data, as: UTF8.self)
    }

    public static func deleteSecret(forAccount account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrSynchronizable as String: kCFBooleanFalse!
        ]
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            throw KeychainError.osStatus(status, operation: "delete")
        }
    }
}
