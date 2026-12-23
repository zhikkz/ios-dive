import Foundation

extension RouterSetup {
    /// The chosen model, counting the way its owner said.
    var fitted: RouterModel {
        var hands = hands
        hands.pixels = tuning.pixels ?? hands.pixels
        return hands
    }
    /// A whole request, the same for a call and for the test under Advanced. With
    /// `think`, a model that went in circles thinks one level harder, this once.
    func body(_ messages: [[String: Any]], hands: RouterModel, folds: Bool, think: Bool = false) -> [String: Any] {
        var body = options(for: hands)
        let reasoning = body["reasoning"] as? [String: Any]
        let effort = reasoning?["effort"] as? String ?? (reasoning?["enabled"] as? Bool == false ? "none" : "")
        if think, let more = ["none": "low", "minimal": "low", "low": "medium"][effort] {
            body["reasoning"] = ["effort": more]
            body["max_tokens"] = max(body["max_tokens"] as? Int ?? 0, 4000)
        }
        let added = tuning.words?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let manual = PhoneMove.manual(pixels: hands.pixels, folds: folds) + (added.isEmpty ? "" : "\nThe owner added: " + added)
        // The manual and the tools stay the same for a whole call. Claude reads
        // them once and keeps them, but only if asked to. Others do so by themselves.
        let system: Any = hands.id.hasPrefix("anthropic/") ? [["type": "text", "text": manual, "cache_control": ["type": "ephemeral"]] as [String: Any]] : manual
        body["messages"] = [["role": "system", "content": system] as [String: Any]] + messages
        body["tools"] = PhoneMove.tools(pixels: hands.pixels, chains: hands.chains == true).map { tool -> [String: Any] in
            ["type": "function", "function": tool.filter { $0.key != "type" }]
        }
        return body
    }
}
