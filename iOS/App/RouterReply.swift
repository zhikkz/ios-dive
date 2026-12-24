import Foundation

/// Reads a model's answer while it streams in. Servers differ in the details, so
/// this takes every form seen so far.
struct RouterReply {
    struct Call: Equatable { let index: Int; let id: String?; let name: String?; let arguments: String? }
    /// `ended` is why the answer is over, such as "length" when it had no more room.
    struct Piece: Equatable { var text: String?; var calls = [Call](); var cost: Double?; var ended: String? }
    struct Broken: Error, Equatable { let status: Int; let words: String }
    /// The steps so far, counted here. Servers leave their numbers out, begin
    /// anywhere or give every step the same one.
    private struct Place { let index: Int; var id = "", name = "", arguments = "" }
    private var places = [Int: Place](), last: Int?, count = 0

    /// Nil for a line that says nothing.
    mutating func read(_ line: String) throws -> Piece? {
        // Without the prefix it is a whole answer, from a server that doesn't stream.
        guard line.hasPrefix("data:") || line.hasPrefix("{") else { return nil }
        let text = line.dropFirst(line.hasPrefix("{") ? 0 : 5).trimmingCharacters(in: .whitespaces)
        guard text != "[DONE]", let event = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return nil }
        if let error = event["error"], !(error is NSNull) {
            let code = (error as? [String: Any])?["code"]
            throw Broken(status: OwnServer.meant(code as? Int ?? (code as? String).flatMap { Int($0) } ?? 500, Data(text.utf8)), words: OwnServer.reason(Data(text.utf8)))
        }
        // Some answer in one piece, although asked to stream.
        let choice = (event["choices"] as? [[String: Any]])?.first
        let delta = choice?["delta"] as? [String: Any] ?? choice?["message"] as? [String: Any]
        var piece = Piece(text: delta?["content"] as? String, cost: (event["usage"] as? [String: Any])?["cost"] as? Double,
                          ended: choice?["finish_reason"] as? String)
        for call in delta?["tool_calls"] as? [[String: Any]] ?? [] {
            let function = call["function"] as? [String: Any]
            let arguments = function?["arguments"] as? String ?? (function?["arguments"] as? [String: Any]).flatMap {
                (try? JSONSerialization.data(withJSONObject: $0)).map { String(decoding: $0, as: UTF8.self) }
            }
            piece.calls.append(placed(call["index"] as? Int, id: call["id"] as? String, name: function?["name"] as? String, arguments: arguments))
        }
        return piece
    }
    /// Which step a part belongs to, and what is new in it.
    private mutating func placed(_ number: Int?, id: String?, name: String?, arguments: String?) -> Call {
        let id = id ?? "", name = name ?? "", number = number.flatMap { $0 < 0 ? nil : $0 }
        let key = number ?? last ?? 0
        var place = places[key] ?? Place(index: count)
        if places[key] != nil, id.isEmpty || id != place.id {
            // Another id begins another step. So does a name, once the step before is complete or nothing is numbered.
            let another = !id.isEmpty && !place.id.isEmpty
            let next = !name.isEmpty && !place.name.isEmpty && (number == nil || Self.object(place.arguments) != nil)
            if another || next { place = Place(index: count) }
        }
        count = max(count, place.index + 1)
        // Some repeat the name with every part.
        let fresh = name == place.name ? "" : name
        if place.id.isEmpty { place.id = id }
        place.name += fresh
        place.arguments += arguments ?? ""
        places[key] = place
        last = key
        return Call(index: place.index, id: id.isEmpty ? nil : id, name: fresh.isEmpty ? nil : fresh, arguments: arguments)
    }
    static func object(_ json: String) -> [String: Any]? {
        guard json.hasSuffix("}") || json.last?.isWhitespace == true else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
    }
    /// Arguments for the history. Servers read old ones again, and turn down a
    /// whole request because of half a step in it.
    static func whole(_ arguments: String) -> String { object(arguments) == nil ? "{}" : arguments }

    /// Words for the owner. Some models write down their thoughts first.
    static func spoken(_ text: String) -> String {
        var rest = text
        if let end = rest.range(of: "</think>", options: .backwards) { rest = String(rest[end.upperBound...]) }
        else if let start = rest.range(of: "<think>") { rest = String(rest[..<start.lowerBound]) }
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Many models of one's own only take turns, so what the owner said and the
    /// picture after it become one message. Some also expect the model to speak
    /// after the result of a step, before anybody else does.
    static func joined(_ messages: [[String: Any]]) -> [[String: Any]] {
        func parts(_ content: Any?) -> [[String: Any]] {
            content as? [[String: Any]] ?? (content as? String).map { [["type": "text", "text": $0]] } ?? []
        }
        var result = [[String: Any]]()
        for message in messages {
            if message["role"] as? String == "user", let last = result.last, last["role"] as? String == "user" {
                result[result.count - 1]["content"] = parts(last["content"]) + parts(message["content"])
            } else {
                if message["role"] as? String == "user", result.last?["role"] as? String == "tool" { result.append(["role": "assistant", "content": "OK."]) }
                result.append(message)
            }
        }
        return result
    }
}

/// How long to go on asking when a request fails.
struct Patience {
    private var strikes = 0, slow = 0, since: Double?
    /// The model answered before in this call, so its address and settings are right.
    private var proven = false
    /// Seconds without any connection until it is given up.
    var gap = 20.0
    /// Seconds without any answer.
    func waited(at now: Double) -> Double { since.map { now - $0 } ?? 0 }
    /// Loading a model, or asked too often. Both pass.
    static func busy(_ status: Int?) -> Bool { status == 503 || status == 429 }

    /// Another request. Time in which nothing was asked doesn't count.
    mutating func begin() { strikes = 0; slow = 0; since = nil }
    mutating func worked() { begin(); proven = true }
    /// Seconds until the next try, or nil when that is no use. Without a status,
    /// nothing came back at all. `after` is what the server asked for.
    mutating func pause(own: Bool, status: Int?, after: Double? = nil, late: Bool = false, at now: Double) -> Double? {
        strikes += 1
        if since == nil { since = now }
        let waited = waited(at: now), growing = min(0.3 * Double(strikes), 2)
        guard let status else {
            // Waiting a minute, again and again, helps nobody.
            if own, late { slow += 1; return slow > 1 ? nil : growing }
            // A lift, or from Wi-Fi to cellular.
            return waited > gap ? nil : growing
        }
        if [401, 402, 403].contains(status) { return nil }
        if Self.busy(status) { return waited > 90 ? nil : min(max(after ?? Double(strikes), 0.3), after == nil ? 5 : 20) }
        // It doesn't take the request. One that it took before may only have held a bad step.
        if own, (400..<500).contains(status), ![408, 409, 425].contains(status) { return proven && strikes < 4 ? growing : nil }
        return strikes > 8 ? nil : growing
    }
}
