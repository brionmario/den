// Ported from android/app/src/main/java/com/yeshandev/kinematv/data/SecretStore.kt at 5570daf.
import Foundation
import Perception
import Security

/** What the app keeps in the Keychain: only its pass to the paired computer, which holds every service key. */
public enum Secret: String, CaseIterable, Sendable {
    /** From pairing with the viewer's own folder server; never typed. */
    case folderToken = "folder_token"

    /** The name the value is stored under. */
    public var key: String { rawValue }
}

/** Where secrets are kept: the Keychain in the app, memory in tests. */
public protocol SecretBackend: Sendable {
    func read(_ key: String) -> String?
    func write(_ key: String, _ value: String?)
}

/**
 * Generic-password items in the Keychain, readable only on this device after
 * the first unlock (so background refreshes work) and never in a backup.
 */
public struct KeychainBackend: SecretBackend {
    public let service: String

    public init(service: String = "com.yeshandev.kinema") {
        self.service = service
    }

    private func query(_ key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
        ]
    }

    public func read(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    public func write(_ key: String, _ value: String?) {
        let q = query(key)
        guard let value else {
            SecItemDelete(q as CFDictionary)
            return
        }
        let data = Data(value.utf8)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        if SecItemUpdate(q as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var add = q
            for (k, v) in attributes { add[k] = v }
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}

/** Secrets in memory only, for tests and previews. */
public final class MemoryBackend: SecretBackend, @unchecked Sendable {
    private let values = Locked<[String: String]>([:])

    public init(_ initial: [String: String] = [:]) {
        values.withLock { $0 = initial }
    }

    public func read(_ key: String) -> String? { values.withLock { $0[key] } }
    public func write(_ key: String, _ value: String?) { values.withLock { $0[key] = value } }
}

/**
 * The user's tokens, kept in the Keychain. Each Keychain read is a call to the
 * system's security service and some screens ask dozens of times whether a
 * provider has its token, so values are kept in memory once read.
 */
public final class SecretStore: Perceptible, Sendable {
    private let backend: SecretBackend
    private let known = Locked<[Secret: String?]>([:])
    private let registrar = PerceptionRegistrar()
    private let revisionValue = Locked(0)

    /** Goes up with every change; SwiftUI views that read a secret update when one changes. */
    public var revision: Int {
        registrar.access(self, keyPath: \.revision)
        return revisionValue.current
    }

    public init(backend: SecretBackend = KeychainBackend()) {
        self.backend = backend
    }

    public func get(_ secret: Secret) -> String? {
        registrar.access(self, keyPath: \.revision)
        if let cached = known.withLock({ $0[secret] }) { return cached }
        let value = backend.read(secret.key)
        known.withLock { $0[secret] = .some(value) }
        return value
    }

    /** Reads every secret once, so screens never wait on the Keychain. Call off the main thread. */
    public func warm() {
        for s in Secret.allCases { _ = get(s) }
    }

    /**
     * Earlier versions kept service keys here. They belong on the computer's admin page now, so
     * what is left on this device is deleted. Nothing is sent anywhere.
     */
    public func forgetServiceKeys() {
        for key in ["tmdb", "real_debrid", "all_debrid", "torbox", "opensubtitles_key", "opensubtitles_user", "opensubtitles_password"] where backend.read(key) != nil {
            backend.write(key, nil)
        }
    }

    public func has(_ secret: Secret) -> Bool {
        guard let v = get(secret) else { return false }
        return !v.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func set(_ secret: Secret, _ value: String?) {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stored: String? = trimmed.isEmpty ? nil : trimmed
        backend.write(secret.key, stored)
        registrar.withMutation(of: self, keyPath: \.revision) {
            known.withLock { $0[secret] = .some(stored) }
            revisionValue.withLock { $0 += 1 }
        }
    }
}

@available(iOS 17, macOS 14, *)
extension SecretStore: Observable {}
