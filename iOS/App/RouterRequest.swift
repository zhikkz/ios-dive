import Foundation

extension RouterSetup {
    /// A request to whoever answers. The key goes to its own server only.
    func request(_ path: String, key: String?, within seconds: Double) -> URLRequest {
        var request = URLRequest(url: server.address(path), timeoutInterval: seconds)
        if let key, !key.isEmpty { request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        if server.market { request.setValue("iOS Dive", forHTTPHeaderField: "X-Title") }
        return request
    }
    func ask(_ body: [String: Any], key: String?, within seconds: Double) throws -> URLRequest {
        var request = request("chat/completions", key: key, within: seconds)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // A dictionary has no order of its own, and a server only keeps what it has
        // read if the next request starts with exactly the same text.
        request.httpBody = try JSONSerialization.data(withJSONObject: body, options: .sortedKeys)
        return request
    }
    /// One sentence for a speech model, as 16 kHz mono Int16. The form is the one
    /// OpenAI started, and most servers that have such models take it.
    func transcribe(_ sound: Data, key: String?, within seconds: Double) -> URLRequest {
        var request = request("audio/transcriptions", key: key, within: seconds)
        let edge = "ios-dive-" + UUID().uuidString
        request.httpMethod = "POST"
        request.setValue("multipart/form-data; boundary=" + edge, forHTTPHeaderField: "Content-Type")
        var body = Data()
        var fields = [("model", ears ?? ""), ("response_format", "json")]
        if let language { fields.append(("language", language)) }
        for (name, value) in fields { body += Data("--\(edge)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8) }
        body += Data("--\(edge)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8)
        body += Self.wave(sound) + Data("\r\n--\(edge)--\r\n".utf8)
        request.httpBody = body
        return request
    }
    /// Sound as a file that every server can open.
    static func wave(_ sound: Data, rate: UInt32 = 16_000) -> Data {
        let size = UInt32(sound.count)
        var file = Data()
        func name(_ text: String) { file.append(contentsOf: text.utf8) }
        func small(_ values: UInt16...) { for value in values { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } } }
        func long(_ values: UInt32...) { for value in values { withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) } } }
        name("RIFF"); long(36 + size)
        name("WAVEfmt "); long(16); small(1, 1); long(rate, rate * 2); small(2, 16)
        name("data"); long(size)
        return file + sound
    }
    /// The chosen model, counting the way its owner said.
    var fitted: RouterModel {
        var hands = hands
        hands.pixels = tuning.pixels ?? hands.pixels
        return hands
    }
    /// A whole request, the same for a call and for the test under Advanced. With
    /// `think`, a model that went in circles thinks one level harder, this once.
    /// With `roomy`, its answer may be longer, because the last one was cut off.
    func body(_ messages: [[String: Any]], hands: RouterModel, folds: Bool, think: Bool = false, roomy: Bool = false) -> [String: Any] {
        var body = options(for: hands)
        let reasoning = body["reasoning"] as? [String: Any]
        let effort = reasoning?["effort"] as? String ?? (reasoning?["enabled"] as? Bool == false ? "none" : "")
        if !server.market {
            // Only where its owner said that this model thinks.
            if think, let more = ["minimal": "low", "low": "medium"][body["reasoning_effort"] as? String ?? ""] { body["reasoning_effort"] = more }
        } else if think, let more = ["none": "low", "minimal": "low", "low": "medium"][effort] {
            body["reasoning"] = ["effort": more]
            body["max_tokens"] = max(body["max_tokens"] as? Int ?? 0, 4000)
        }
        if roomy { for name in ["max_tokens", "max_completion_tokens"] { if let most = body[name] as? Int { body[name] = max(4 * most, 8000) } } }
        let added = tuning.words?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let manual = PhoneMove.manual(pixels: hands.pixels, folds: folds) + (added.isEmpty ? "" : "\nThe owner added: " + added)
        // The manual and the tools stay the same for a whole call. Claude reads
        // them once and keeps them, but only if asked to. Others do so by themselves.
        let system: Any = server.market && hands.id.hasPrefix("anthropic/") ? [["type": "text", "text": manual, "cache_control": ["type": "ephemeral"]] as [String: Any]] : manual
        body["messages"] = [["role": "system", "content": system] as [String: Any]] + (server.market ? messages : RouterReply.joined(messages))
        body["tools"] = PhoneMove.tools(pixels: hands.pixels, chains: hands.chains == true).map { tool -> [String: Any] in
            ["type": "function", "function": tool.filter { $0.key != "type" }]
        }
        return body
    }
}
