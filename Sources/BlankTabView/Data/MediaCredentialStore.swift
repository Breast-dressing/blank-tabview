import Foundation
import Security

/// 媒体源凭据（WebDAV 用户名 / 密码）统一存 Keychain，不写进 UserDefaults 或 JSON。
enum MediaCredentialStore {
    private static let service = "com.breastdressing.blanktabview.media"

    private static func baseQuery(for id: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString
        ]
    }

    static func save(username: String, password: String, for id: UUID) {
        guard let data = try? JSONEncoder().encode(["username": username, "password": password]) else { return }
        let query = baseQuery(for: id)
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func credentials(for id: UUID) -> (username: String, password: String)? {
        var query = baseQuery(for: id)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data,
              let payload = try? JSONDecoder().decode([String: String].self, from: data) else {
            return nil
        }
        return (payload["username"] ?? "", payload["password"] ?? "")
    }

    static func delete(for id: UUID) {
        SecItemDelete(baseQuery(for: id) as CFDictionary)
    }

    /// 给图片下载 / AVPlayer 请求使用的 Authorization 头。
    static func authorizationHeaders(for id: UUID?) -> [String: String] {
        guard let id, let credentials = credentials(for: id) else { return [:] }
        guard !credentials.username.isEmpty || !credentials.password.isEmpty else { return [:] }
        let raw = "\(credentials.username):\(credentials.password)"
        return ["Authorization": "Basic " + Data(raw.utf8).base64EncodedString()]
    }
}
