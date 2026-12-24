import Foundation
import Security
import CryptoKit

/// Safe metadata can cross the Flutter bridge. It deliberately has no password.
public struct SchoolAccountMetadata {
    public let account: String
    public let accountLocalId: String
}

/// Keychain only. The API key and school login occupy distinct items.
/// No values are printed, synchronized to iCloud, or written to shared storage.
public final class ScheduleCredentialsStore {
    public static let shared = ScheduleCredentialsStore()
    public let service: String
    private let account: String
    private let lock = NSRecursiveLock()
    private var schoolItem: String { account + ".school.active" }
    private var legacyJwItem: String { account + ".legacy.jw" }

    public init(service: String = "com.sanqian.schedule.credentials", account: String = "deepseek.apiKey") {
        self.service = service
        self.account = account
    }

    public func saveDeepSeekAPIKey(_ key: String) throws {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw ScheduleCredentialsStoreError.invalidValue }
        try save(Data(value.utf8), item: account)
    }
    public func loadDeepSeekAPIKey() throws -> String? {
        guard let data = try load(item: account) else { return nil }
        guard let key = String(data: data, encoding: .utf8), !key.isEmpty else { throw ScheduleCredentialsStoreError.invalidValue }
        return key
    }
    public func hasDeepSeekAPIKey() throws -> Bool { try load(item: account) != nil }
    /// Redacted display text only. The full key never crosses the method channel.
    public func apiKeyPreview() throws -> String? {
        guard let key = try loadDeepSeekAPIKey() else { return nil }
        return SecretMask.apiKey(key)
    }
    public func deleteDeepSeekAPIKey() throws { try delete(item: account) }

    /// A random per-account local ID remains stable if the active account is
    /// switched or cleared. The identity map contains no password.
    @discardableResult
    public func saveSchoolCredentials(account username: String, password: String, keepExistingPassword: Bool = false) throws -> SchoolAccountMetadata {
        lock.lock(); defer { lock.unlock() }
        let username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret: String
        if keepExistingPassword {
            guard let existing = try schoolCredentials(), existing.account == username else {
                throw ScheduleCredentialsStoreError.invalidValue
            }
            secret = existing.password
        } else {
            secret = password
        }
        guard !username.isEmpty, !secret.isEmpty, keepExistingPassword || secret != SecretMask.placeholder else { throw ScheduleCredentialsStoreError.invalidValue }
        let digest = SHA256.hash(data: Data(username.utf8)).map { String(format: "%02x", $0) }.joined()
        let identityItem = account + ".school.identity." + digest
        let localId: String
        if let bytes = try load(item: identityItem), let saved = String(data: bytes, encoding: .utf8), UUID(uuidString: saved) != nil {
            localId = saved
        } else {
            localId = UUID().uuidString
            try save(Data(localId.utf8), item: identityItem)
        }
        let bytes = try JSONSerialization.data(withJSONObject: ["account": username, "password": secret, "accountLocalId": localId])
        try save(bytes, item: schoolItem)
        return SchoolAccountMetadata(account: username, accountLocalId: localId)
    }

    public func schoolAccountMetadata() throws -> SchoolAccountMetadata? {
        guard let value = try schoolCredentials() else { return nil }
        return SchoolAccountMetadata(account: value.account, accountLocalId: value.accountLocalId)
    }

    public func deleteSchoolCredentials() throws { try delete(item: schoolItem) }

    /// Legacy JW login form only. The password is returned so the form can
    /// autofill; callers must not log it.
    public func saveLegacyJw(username: String, password: String) throws {
        let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !account.isEmpty, !password.isEmpty else { throw ScheduleCredentialsStoreError.invalidValue }
        let bytes = try JSONSerialization.data(withJSONObject: ["username": account, "password": password])
        try save(bytes, item: legacyJwItem)
    }

    public func loadLegacyJw() throws -> (username: String, password: String)? {
        guard let data = try load(item: legacyJwItem) else { return nil }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let username = json["username"], !username.isEmpty,
              let password = json["password"], !password.isEmpty else {
            throw ScheduleCredentialsStoreError.invalidValue
        }
        return (username, password)
    }

    public func deleteLegacyJw() throws { try delete(item: legacyJwItem) }

    /// Native-only login injection callback. Never expose its password argument
    /// in a MethodChannel return value. The portal must verify the IAM origin
    /// and the explicitly requested login page before invoking this callback.
    func withSchoolCredentials(_ fill: (_ account: String, _ password: String) throws -> Void) throws {
        guard let value = try schoolCredentials() else { throw ScheduleCredentialsStoreError.notFound }
        try fill(value.account, value.password)
    }

    private func schoolCredentials() throws -> (account: String, password: String, accountLocalId: String)? {
        guard let data = try load(item: schoolItem) else { return nil }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let username = json["account"], !username.isEmpty,
              let password = json["password"], !password.isEmpty,
              let id = json["accountLocalId"], UUID(uuidString: id) != nil else {
            throw ScheduleCredentialsStoreError.invalidValue
        }
        return (username, password, id)
    }

    /// ThisDeviceOnly cannot be combined with kSecAttrSynchronizable. On iPhone,
    /// a query that includes the synchronizable key can miss an item that was
    /// just saved, so the next screen thinks the Key is absent.
    private enum KeychainSync {
        case omitted
        case legacyNotSynchronized
        case any
    }

    private func query(_ item: String, sync: KeychainSync) -> [String: Any] {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: item]
        switch sync {
        case .omitted:
            break
        case .legacyNotSynchronized:
            query[kSecAttrSynchronizable as String] = false
        case .any:
            query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        }
        return query
    }

    private func save(_ data: Data, item: String) throws {
        lock.lock(); defer { lock.unlock() }
        let values: [String: Any] = [kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(query(item, sync: .omitted) as CFDictionary, values as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query(item, sync: .omitted)
            values.forEach { insert[$0.key] = $0.value }
            status = SecItemAdd(insert as CFDictionary, nil)
        }
        if status == errSecDuplicateItem {
            // An older item can be invisible to the compatible query. Update its
            // secret only; do not reapply ThisDeviceOnly through a synchronizable query.
            let dataOnly: [String: Any] = [kSecValueData as String: data]
            for sync in [KeychainSync.legacyNotSynchronized, .any] {
                let next = SecItemUpdate(query(item, sync: sync) as CFDictionary, dataOnly as CFDictionary)
                if next == errSecItemNotFound { continue }
                status = next
                break
            }
        }
        guard status == errSecSuccess else { throw ScheduleCredentialsStoreError.status(status) }
    }

    private func load(item: String) throws -> Data? {
        lock.lock(); defer { lock.unlock() }
        for sync in [KeychainSync.omitted, .legacyNotSynchronized, .any] {
            var values = query(item, sync: sync)
            values[kSecReturnData as String] = true
            values[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: CFTypeRef?
            let status = SecItemCopyMatching(values as CFDictionary, &result)
            if status == errSecItemNotFound { continue }
            guard status == errSecSuccess else { throw ScheduleCredentialsStoreError.status(status) }
            guard let data = result as? Data else { throw ScheduleCredentialsStoreError.invalidValue }
            return data
        }
        return nil
    }

    private func delete(item: String) throws {
        lock.lock(); defer { lock.unlock() }
        for sync in [KeychainSync.omitted, .legacyNotSynchronized, .any] {
            let status = SecItemDelete(query(item, sync: sync) as CFDictionary)
            if status == errSecSuccess || status == errSecItemNotFound { continue }
            throw ScheduleCredentialsStoreError.status(status)
        }
    }
}

public enum ScheduleCredentialsStoreError: Error, Equatable {
    case invalidValue
    case notFound
    case status(OSStatus)
}
enum SecretMask {
    static let placeholder = "••••••••"
    static func apiKey(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count > 8 else { return placeholder }
        let head = value.prefix(3)
        let tail = value.suffix(4)
        return "\(head)••••\(tail)"
    }
}

extension ScheduleCredentialsStoreError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .invalidValue: return "凭据为空或格式无效"
        case .notFound: return "未保存学校账号"
        case .status(let status): return "无法访问安全凭据存储（\(status)）"
        }
    }
}
