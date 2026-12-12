/**
 * [INPUT]: Security 的系统钥匙串和 TVProtocol 的设备标识。
 * [OUTPUT]: PairingVault 按品牌、地址和端口读取、保存、删除配对凭据。
 * [POS]: 串行执行钥匙串操作。明文端口无法使用加密连接获得的令牌。
 * [PROTOCOL]: 变更时更新此头部，然后检查 CLAUDE.md
 */
import Foundation
import Security

actor PairingVault {
    static let shared = PairingVault()

    private func query(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "OpenBetterDisplay.Television",
            kSecAttrAccount as String: account
        ]
    }

    private func check(_ status: OSStatus) throws {
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
    }

    func read(_ account: String) throws -> String? {
        var request = query(account)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        try check(status)
        guard let data = result as? Data, let key = String(data: data, encoding: .utf8) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errSecDecode))
        }
        return key
    }

    func store(_ token: String, for account: String) throws {
        let request = query(account)
        let data = [kSecValueData as String: Data(token.utf8)]
        let status = SecItemUpdate(request as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            var item = request
            item[kSecValueData as String] = Data(token.utf8)
            item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            try check(SecItemAdd(item as CFDictionary, nil))
        } else {
            try check(status)
        }
    }

    func forget(_ account: String) throws {
        let status = SecItemDelete(query(account) as CFDictionary)
        if status != errSecItemNotFound { try check(status) }
    }
}
