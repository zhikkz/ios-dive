import Foundation
import Security

extension AgentServer {
    private static let slot = "agent-server"
    /// The one server this iPhone is paired with. Its key is in the vault below.
    static var saved: Self? {
        get { UserDefaults.standard.data(forKey: slot).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: slot) }
    }
    static var ready: Bool { saved != nil && AgentVault.read() != nil }

    /// Nothing is kept between requests, neither cookies nor answers.
    private static let http = {
        let settings = URLSessionConfiguration.ephemeral
        // The server answers within half a minute, also when there is nothing to do.
        settings.timeoutIntervalForRequest = 45
        settings.httpShouldSetCookies = false
        settings.tlsMinimumSupportedProtocolVersion = .TLSv12
        return URLSession(configuration: settings)
    }()
    /// Requests to this server alone. It can't send them on to another address.
    static func line(_ base: URL) -> AgentLink.Send {
        { path, headers, body in
            var request = URLRequest(url: OwnServer(base: base).address(path))
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            let (data, response) = try await http.data(for: request, delegate: Straight())
            let answer = response as? HTTPURLResponse
            return AgentLink.Answer(status: answer?.statusCode ?? 0, proof: answer?.value(forHTTPHeaderField: "Dive-Proof"), body: data)
        }
    }
}

/// The key this iPhone shares with its server. It stays in this phone's Keychain,
/// can only be read while it is unlocked and is never sent.
enum AgentVault {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "iOSDive") + ".agent-server",
         kSecAttrAccount as String: "key"]
    }
    static func read() -> Data? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let key = item as? Data, key.count == 32 else { return nil }
        return key
    }
    static func write(_ key: Data) throws {
        let fields: [String: Any] = [kSecValueData as String: key, kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        // In place, so that a failure leaves the one from before.
        var status = SecItemUpdate(query as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(query.merging(fields) { _, new in new } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw GlideError.account(L("Unlock your phone to save the key.")) }
    }
    static func clear() throws {
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw GlideError.account(L("Couldn’t remove the saved key. Unlock your iPhone and try again."))
        }
    }
}
