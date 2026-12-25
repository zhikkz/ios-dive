// Changed for iOS Dive. See NOTICE.
import Foundation
import Security

/// The keys for the owner's servers, if they want one. Each is kept under its
/// server's address, so no other server ever gets it.
enum OwnVault {
    private static var all: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "iOSDive") + ".own-server"]
    }
    static func read(_ server: OwnServer) -> String? { find(all.merging([kSecAttrAccount as String: server.origin]) { $1 }) }
    /// Replaces the key of this server. Without one, it has none.
    static func write(_ key: String?, for server: OwnServer) throws {
        try clear(server)
        guard let key, !key.isEmpty else { return }
        let fields: [String: Any] = [kSecAttrAccount as String: server.origin, kSecValueData as String: Data(key.utf8),
                                     kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        guard SecItemAdd(all.merging(fields) { _, new in new } as CFDictionary, nil) == errSecSuccess else { throw GlideError.account(L("Unlock your phone to save the key.")) }
    }
    /// The key of one server, or every one.
    static func clear(_ server: OwnServer? = nil) throws {
        try remove(server.map { all.merging([kSecAttrAccount as String: $0.origin]) { $1 } } ?? all)
    }

    fileprivate static func find(_ query: [String: Any]) -> String? {
        var item: CFTypeRef?
        guard SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    fileprivate static func remove(_ query: [String: Any]) throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GlideError.account(L("Couldn’t remove the saved key. Unlock your iPhone and try again."))
        }
    }
}

/// Earlier versions signed in with OpenRouter and kept it apart. Now it is a
/// server like any other, so its key and settings move over once.
enum FormerRouter {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "iOSDive") + ".openrouter",
         kSecAttrAccount as String: "key"]
    }
    /// Nothing is lost if this fails, such as before the phone was unlocked. The
    /// next time tries again.
    @MainActor static func move() {
        guard let key = OwnVault.find(query) else { return }
        let used = Brain.former
        do {
            if OwnVault.read(.openRouter) == nil { try OwnVault.write(key, for: .openRouter) }
            RouterSetup.adopt(.former(), first: used)
            if used { Brain.chosen = .own }
            try OwnVault.remove(query)
        } catch {}
    }
}
