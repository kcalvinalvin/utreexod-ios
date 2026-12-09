import Foundation
import Security

enum KeychainError: LocalizedError {
    case unexpectedStatus(OSStatus)
    case encodingFailed

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            if let message = SecCopyErrorMessageString(status, nil) as String? {
                return "Keychain error: \(message) (\(status))"
            }
            return "Keychain error (\(status))"
        case .encodingFailed:
            return "Failed to encode secret for Keychain storage."
        }
    }
}

final class KeychainStore {
    private let service = "org.utreexo.wallet.keys"

    private func accountKey(for network: BitcoinNetwork) -> String {
        "mnemonic.\(network.rawValue)"
    }

    func saveMnemonic(_ phrase: String, for network: BitcoinNetwork) throws {
        guard let data = phrase.data(using: .utf8) else {
            throw KeychainError.encodingFailed
        }

        let account = accountKey(for: network)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]

        // Overwrite any previous entry for this network.
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly

        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unexpectedStatus(status)
        }
    }

    func loadMnemonic(for network: BitcoinNetwork) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(for: network),
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    func deleteMnemonic(for network: BitcoinNetwork) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountKey(for: network),
        ]
        SecItemDelete(query as CFDictionary)
    }

    func hasMnemonic(for network: BitcoinNetwork) -> Bool {
        loadMnemonic(for: network) != nil
    }
}
