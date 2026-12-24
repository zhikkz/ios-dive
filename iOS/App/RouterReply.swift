import Foundation

/// Reads a model's answer while it streams in. Servers differ in the details, so
/// this takes every form seen so far.
struct RouterReply {
    struct Call: Equatable { let index: Int; let id: String?; let name: String?; let arguments: String? }
    struct Piece: Equatable { var text: String?; var calls = [Call](); var cost: Double? }
    struct Broken: Error, Equatable { let status: Int; let words: String }
    /// Steps so far, for servers that don't number them.
    private var count = 0

    /// Nil for a line that says nothing.
    mutating func read(_ line: String) throws -> Piece? {
        // Without the prefix it is a whole answer, from a server that doesn't stream.
        guard line.hasPrefix("data:") || line.hasPrefix("{") else { return nil }
        let text = line.dropFirst(line.hasPrefix("{") ? 0 : 5).trimmingCharacters(in: .whitespaces)
        guard text != "[DONE]", let event = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
        if let error = event["error"], !(error is NSNull) {
            let code = (error as? [String: Any])?["code"]
            throw Broken(status: code as? Int ?? (code as? String).flatMap { Int($0) } ?? 500, words: OwnServer.reason(Data(text.utf8)))
        }
        // Some answer in one piece, although asked to stream.
        let choice = (event["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any] ?? choice?["message"] as? [String: Any]
        var piece = Piece(text: delta?["content"] as? String, cost: (event["usage"] as? [String: Any])?["cost"] as? Double)
        for call in delta?["tool_calls"] as? [[String: Any]] ?? [] {
            let function = call["function"] as? [String: Any], name = function?["name"] as? String
            // A name begins the next step.
            let index = call["index"] as? Int ?? (name?.isEmpty == false ? count : max(count - 1, 0))
            count = max(count, index + 1)
            let arguments = function?["arguments"] as? String ?? (function?["arguments"] as? [String: Any]).flatMap {
                (try? JSONSerialization.data(withJSONObject: $0)).map { String(decoding: $0, as: UTF8.self) }
            }
            piece.calls.append(Call(index: index, id: call["id"] as? String, name: name, arguments: arguments))
        }
        return piece
    }

    /// Words for the owner. Some models write down their thoughts first.
    static func spoken(_ text: String) -> String {
        var rest = text
        if let end = rest.range(of: "</think>", options: .backwards) { rest = String(rest[end.upperBound...]) }
        else if let start = rest.range(of: "<think>") { rest = String(rest[..<start.lowerBound]) }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Many models of one's own only take turns, so what the owner said and the
    /// picture after it become one message.
    static func joined(_ messages: [[String: Any]]) -> [[String: Any]] {
        func parts(_ content: Any?) -> [[String: Any]] {
            content as? [[String: Any]] ?? (content as? String).map { [["type": "text", "text": $0]] } ?? []
        }
        var result = [[String: Any]]()
        for message in messages {
            if message["role"] as? String == "user", let last = result.last, last["role"] as? String == "user" {
                result[result.count - 1]["content"] = parts(last["content"]) + parts(message["content"])
            } else { result.append(message) }
        }
        return result
    }
}
