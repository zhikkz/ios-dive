import Foundation

/// Asks a server which models it has, and OpenRouter what is left on the key.
enum RouterCatalog {
    /// Fails if the server can't be reached or doesn't take the key.
    static func load(_ server: OwnServer, key: String?) async throws -> ModelList.Offer {
        if server.market {
            // Its list is for everyone, so only this shows whether the key is right.
            let (status, reply) = try await get("key", server, key)
            guard status == 200 else { throw RouterReply.Broken(status: status, words: OwnServer.reason(reply)) }
            async let speech = try? get("models?output_modalities=transcription", server, key).1
            let (listed, models) = try await get("models", server, key)
            guard listed == 200 else { throw RouterReply.Broken(status: listed, words: OwnServer.reason(models)) }
            var offer = ModelList.read(models, at: server)
            offer.ears = ModelList.speech(await speech ?? Data())
            return offer
        }
        let (status, reply) = try await get("models", server, key)
        // Not every server has a list.
        if [404, 405, 501].contains(status) { return .init() }
        guard status == 200 else { throw RouterReply.Broken(status: status, words: OwnServer.reason(reply)) }
        return ModelList.read(reply, at: server)
    }
    /// What is left on an OpenRouter key, in dollars. Nil when it has no limit.
    static func credit() async -> Double? {
        guard let key = OwnVault.read(.openRouter), let (_, reply) = try? await get("key", .openRouter, key),
              let body = (try? JSONSerialization.jsonObject(with: reply) as? [String: Any])?["data"] as? [String: Any] else { return nil }
        return body["limit_remaining"] as? Double
    }
    private static func get(_ path: String, _ server: OwnServer, _ key: String?) async throws -> (Int, Data) {
        var request = URLRequest(url: server.address(path), timeoutInterval: 12)
        if let key, !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request, delegate: Straight())
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }
}
