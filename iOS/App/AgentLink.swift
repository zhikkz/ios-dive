import Foundation

/// The owner's own MCP server, which lets agents elsewhere use this iPhone. The
/// phone only ever calls out to it. The key they share isn't kept here.
struct AgentServer: Codable, Equatable, Sendable {
    /// Its scheme, name and port, and nothing after them.
    let base: URL
    /// What the server calls this iPhone.
    let id: String
    /// Agents the owner allowed on this iPhone, and whether they may do more than look.
    var allowed = [String: Friend]()
    struct Friend: Codable, Equatable, Sendable { var name: String; var acts: Bool }

    var host: String { OwnServer(base: base).host }
    /// Exactly as the server writes it, because both sign it.
    var origin: String { Self.origin(base) }
    static func origin(_ base: URL) -> String { OwnServer(base: base).origin }

    /// The address its owner typed or pasted, down to the server itself.
    static func address(_ typed: String) throws -> URL {
        let text = OwnServer.plain(typed)
        guard let server = try? OwnServer.read(text.contains("://") ? text : "https://" + text), var parts = URLComponents(url: server.base, resolvingAgainstBaseURL: false) else {
            throw AgentFault.address
        }
        guard parts.scheme == "https" else { throw AgentFault.open }
        parts.percentEncodedPath = ""
        if parts.port == 443 { parts.port = nil }
        guard let base = parts.url else { throw AgentFault.address }
        return base
    }
    /// The code its owner typed, with dashes, spaces and look-alikes put right.
    static func code(_ typed: String) -> String? {
        let code = OwnServer.plain(typed).uppercased().filter { $0 != "-" }.replacingOccurrences(of: "O", with: "0")
            .replacingOccurrences(of: "I", with: "1").replacingOccurrences(of: "L", with: "1")
        return code.count == 25 && code.allSatisfy { "0123456789ABCDEFGHJKMNPQRSTVWXYZ".contains($0) } ? code : nil
    }
}

enum AgentFault: Error, Equatable {
    /// What was typed isn't an address, or not one with https.
    case address, open
    /// The code or this iPhone wasn't accepted.
    case code, stranger
    /// Whoever answered doesn't have the key, or changed something.
    case impostor
    /// The server started again or another session took over.
    case stale
    /// Not in the server's own words, so from something in front of it.
    case blocked
    case status(Int)

    var message: String {
        switch self {
        case .address: L("That isn’t an address. It looks like https://phone.example.com.")
        case .open: L("Use an https address. Anything else could be read and changed on the way.")
        case .code: L("The server didn’t accept this code. Codes work once and for a few minutes. Make a new one, and enter the address exactly as the server shows it.")
        case .stranger: L("Your server doesn’t know this iPhone anymore. Pair them again under Your AI.")
        case .impostor: L("The answer didn’t come from the server you paired with. Nothing was done.")
        case .blocked: L("Something in front of your server turned this iPhone away, such as a firewall rule. Let requests to its address through.")
        case .stale, .status: L("Your server didn’t answer as expected. Check that it runs and is up to date.")
        }
    }
}

/// What an agent asked for, as the server passes it on.
struct AgentStep {
    let id: String, tool: String, arguments: String
    let agent: (id: String, name: String, looks: Bool)

    init?(_ body: [String: Any]) {
        guard let id = body["id"] as? String, !id.isEmpty, id.count <= 64, let tool = body["tool"] as? String, let from = body["agent"] as? [String: Any],
              let agent = from["id"] as? String, !agent.isEmpty, agent.count <= 64, let args = body["args"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: args) else { return nil }
        self.id = id
        self.tool = tool
        arguments = String(decoding: data, as: UTF8.self)
        self.agent = (agent, Self.name(from["name"] as? String ?? ""), from["look"] as? Bool ?? false)
    }
    /// Without line breaks and invisible marks.
    static func line(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { mark in
            CharacterSet.controlCharacters.contains(mark) || CharacterSet.newlines.contains(mark) ? " " : mark
        })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    /// It stands in a question to the owner, so it can't break out of its line.
    static func name(_ text: String) -> String {
        let plain = line(text.replacing("“", with: " ").replacing("”", with: " "))
        return plain.isEmpty ? L("An agent") : String(plain.prefix(40))
    }
}

/// The line to that server. Both sides prove with every message that they have
/// the key, which never travels. Tools/mcp/proof.mjs is the other half.
@MainActor final class AgentLink {
    struct Answer: Sendable {
        let status: Int, proof: String?, body: Data
        /// Why, in the server's own words. A proxy in front of it has others.
        var word: String? { AgentLink.object(body)["error"] as? String }
    }
    typealias Send = @Sendable (_ path: String, _ headers: [String: String], _ body: Data) async throws -> Answer

    private let send: Send
    private let session: String, up: Data, down: Data
    private var count = 0
    private init(send: @escaping Send, session: String, up: Data, down: Data) { self.send = send; self.session = session; self.up = up; self.down = down }

    // MARK: Pairing

    /// Trades the code for a lasting key. The code itself is never sent. A server
    /// that knew this iPhone `before` lets it keep its place, and its agents theirs.
    static func pair(_ base: URL, code: String, name: String, before: (server: AgentServer, key: Data)? = nil, send: Send) async throws -> (server: AgentServer, key: Data) {
        let to = AgentServer.origin(base), name = AgentStep.name(name), mine = nonce(), code = Data(code.utf8)
        var asks = ["to": to, "name": name, "nonce": mine, "proof": proof(code, "ios-dive pair 1", to, name, mine).base64EncodedString()]
        // Another server has no business with the old key.
        let before = before?.server.origin == to ? before : nil
        if let before {
            asks["old"] = before.server.id
            asks["kept"] = proof(before.key, "ios-dive pair again 1", to, name, mine, before.server.id).base64EncodedString()
        }
        let answer = try await send("phone/pair", [:], json(asks))
        guard answer.status == 200 else { throw answer.status != 403 ? AgentFault.status(answer.status) : answer.word == "code" ? .code : .blocked }
        let said = object(answer.body)
        guard let id = said["id"] as? String, id.count == 8, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }), let theirs = said["nonce"] as? String,
              same(proof(code, "ios-dive paired 1", to, id, mine, theirs), said["proof"]) else { throw AgentFault.impostor }
        return (AgentServer(base: base, id: id, allowed: id == before?.server.id ? before?.server.allowed ?? [:] : [:]), proof(code, "ios-dive key 1", to, id, mine, theirs))
    }

    // MARK: A session

    /// New keys for every session, so nothing recorded earlier works again.
    static func open(_ server: AgentServer, key: Data, send: @escaping Send) async throws -> AgentLink {
        let to = server.origin, mine = nonce()
        let answer = try await send("phone/start", [:], json(["phone": server.id, "nonce": mine, "proof": proof(key, "ios-dive start 1", to, server.id, mine).base64EncodedString()]))
        guard answer.status == 200 else { throw answer.status != 403 ? AgentFault.status(answer.status) : answer.word == "phone" ? .stranger : .blocked }
        let said = object(answer.body)
        guard let session = said["session"] as? String, !session.isEmpty, session.utf8.allSatisfy({ (0x21...0x7E).contains($0) }), let theirs = said["nonce"] as? String,
              same(proof(key, "ios-dive started 1", to, server.id, mine, theirs, session), said["proof"]) else { throw AgentFault.impostor }
        let root = proof(key, "ios-dive session 1", to, server.id, mine, theirs, session)
        return AgentLink(send: send, session: session, up: proof(root, "up"), down: proof(root, "down"))
    }
    /// Hands in results and waits for the next step. There is none when nobody asked
    /// for a while. `took` names the results that an agent still waited for.
    func next(_ done: [[String: Any]]) async throws -> (step: AgentStep?, took: [String]) {
        let said = try await exchange(["done": done])
        if said["end"] as? Bool == true { throw AgentFault.stale }
        return ((said["do"] as? [String: Any]).flatMap(AgentStep.init), said["took"] as? [String] ?? [])
    }
    /// Nothing more may be asked of this iPhone.
    func bye() async { _ = try? await exchange(["bye": true]) }

    private func exchange(_ value: [String: Any]) async throws -> [String: Any] {
        count += 1
        let turn = count, body = Self.json(value)
        let answer = try await send("phone/next", ["Dive-Session": session, "Dive-Count": "\(turn)", "Dive-Proof": signed(up, turn, body).base64EncodedString()], body)
        switch answer.status {
        case 200: break
        case 401: throw AgentFault.stale
        case 403: throw answer.word == "phone" ? AgentFault.stranger : .blocked
        default: throw AgentFault.status(answer.status)
        }
        guard Self.same(signed(down, turn, answer.body), answer.proof) else { throw AgentFault.impostor }
        return Self.object(answer.body)
    }
    private func signed(_ key: Data, _ turn: Int, _ body: Data) -> Data { AgentProof.make(key, Data("\(session)\n\(turn)\n".utf8) + body) }

    // MARK: Parts

    private static func proof(_ key: Data, _ lines: String...) -> Data { AgentProof.make(key, Data(lines.joined(separator: "\n").utf8)) }
    /// From the system's own generator for secrets.
    private static func nonce() -> String { Data((0..<32).map { _ in UInt8.random(in: .min ... .max) }).base64EncodedString() }
    /// Takes as long for a near miss as for a wild guess.
    private static func same(_ mine: Data, _ theirs: Any?) -> Bool {
        guard let text = theirs as? String, let other = Data(base64Encoded: text), other.count == mine.count else { return false }
        return zip(mine, other).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }
    private static func json(_ value: [String: Any]) -> Data { (try? JSONSerialization.data(withJSONObject: value)) ?? Data() }
    nonisolated static func object(_ data: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:] }
}
