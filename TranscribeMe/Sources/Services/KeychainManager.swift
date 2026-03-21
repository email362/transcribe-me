import Foundation
import Security
import os.log

protocol KeychainProtocol {
    func saveApiKey(_ key: String) throws
    func getApiKey() -> String?
    func deleteApiKey() throws
}

class KeychainManager: KeychainProtocol {
    static let shared = KeychainManager()
    private let logger = Logger(subsystem: "com.transcribe-me.app", category: "Keychain")
    private let serviceName = "com.transcribe-me.app"
    private let apiKeyAccount = "openAICompatibleKey"

    private init() {}

    func saveApiKey(_ key: String) throws {
        guard let data = key.data(using: .utf8) else { return }
        
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: apiKeyAccount,
            kSecValueData as String: data
        ]
        
        // Try to update first
        let status = SecItemUpdate(
            [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: serviceName,
                kSecAttrAccount as String: apiKeyAccount
            ] as CFDictionary,
            [kSecValueData as String: data] as CFDictionary
        )
        
        if status == errSecItemNotFound {
            let addStatus = SecItemAdd(query as CFDictionary, nil)
            if addStatus != errSecSuccess {
                logger.error("Failed to add API key to keychain: \(addStatus)")
                throw NSError(domain: NSOSStatusErrorDomain, code: Int(addStatus), userInfo: nil)
            }
        } else if status != errSecSuccess {
            logger.error("Failed to update API key in keychain: \(status)")
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: nil)
        }
    }

    func getApiKey() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: apiKeyAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        
        if status == errSecSuccess, let data = result as? Data {
            return String(data: data, encoding: .utf8)
        }
        
        if status != errSecItemNotFound {
            logger.error("Failed to fetch API key from keychain: \(status)")
        }
        
        return nil
    }

    func deleteApiKey() throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: apiKeyAccount
        ]
        
        let status = SecItemDelete(query as CFDictionary)
        if status != errSecSuccess && status != errSecItemNotFound {
            logger.error("Failed to delete API key from keychain: \(status)")
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status), userInfo: nil)
        }
    }
}
