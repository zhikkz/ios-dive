import Foundation

/// A model its owner runs or pays for directly: any address that speaks OpenAI's
/// chat format, also on the home network, and OpenRouter like any other. The key
/// isn't kept here.
struct OwnServer: Codable, Equatable, Sendable {
    /// Up to the version, such as http://192.168.1.20:11434/v1
    let base: URL
    /// Settings this server turned down, so they aren't sent again.
    var without = Set<Setting>()

    enum Setting: String, Codable, CaseIterable, Sendable {
        /// It wants `max_completion_tokens` instead.
        case length = "max_tokens"
        case temperature
        case choice = "tool_choice"
    }

    static let openRouter = Self(base: URL(string: "https://openrouter.ai/api/v1")!)
    /// OpenRouter passes requests on to many companies. It has prices, settings
    /// for that and speech that listens live, which other servers don't know.
    var market: Bool { base.host == "openrouter.ai" }
    /// With its port, as its owner knows it.
    var host: String {
        let name = base.host ?? "", shown = name.contains(":") && !name.hasPrefix("[") ? "[\(name)]" : name
        return shown + (base.port.map { ":\($0)" } ?? "")
    }
    /// The key belongs to this and is never sent anywhere else.
    var origin: String { (base.scheme ?? "") + "://" + host }
    /// Runs on the owner's own network.
    var near: Bool { Self.near(base.host ?? "") }
    func address(_ path: String) -> URL { URL(string: base.absoluteString + "/" + path) ?? base }

    // MARK: What its owner typed

    enum Wrong: Error, Equatable {
        case unreadable, thisPhone, tunnel
        /// Over the internet, anyone on the way could read the screen and the key.
        case open
        var message: String {
            switch self {
            case .unreadable: L("That isn’t an address. It looks like https://api.example.com/v1 or http://192.168.1.20:11434/v1.")
            case .thisPhone: L("That address means this iPhone. Use the one your computer has on your network, such as 192.168.1.20.")
            case .tunnel: L("iOS Dive uses 10.7.0.1 to reach this iPhone. Use the address your computer has on your network.")
            case .open: L("Without https, only addresses on your own network work. Your screen and key would be readable on the way.")
            }
        }
    }

    /// Takes what people paste: without a scheme, with the whole path to the chat,
    /// or typed on a Chinese keyboard.
    static func read(_ typed: String) throws -> Self {
        var text = plain(typed)
        if !text.contains("://") {
            guard let guess = URLComponents(string: "http://" + text)?.host, !guess.isEmpty else { throw Wrong.unreadable }
            text = (near(guess) || itself(guess) ? "http://" : "https://") + text
        }
        guard var parts = URLComponents(string: text), let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true, named(host) else { throw Wrong.unreadable }
        if itself(host) { throw Wrong.thisPhone }
        if host == "10.7.0.1" { throw Wrong.tunnel }
        guard scheme == "https" || near(host) else { throw Wrong.open }
        var path = parts.percentEncodedPath
        while true {
            if path.hasSuffix("/") { path.removeLast(); continue }
            guard let end = ["/chat/completions", "/completions", "/responses", "/models"].first(where: { path.lowercased().hasSuffix($0) }) else { break }
            path.removeLast(end.count)
        }
        parts.scheme = scheme
        parts.host = host
        parts.percentEncodedPath = path.isEmpty ? "/v1" : path
        // Its site is at the same address, so its own path is easily left out.
        if host == "openrouter.ai", ["", "/v1", "/api"].contains(path.lowercased()) { parts.percentEncodedPath = "/api/v1" }
        guard let base = parts.url else { throw Wrong.unreadable }
        return Self(base: base)
    }
    /// Without spaces, and with the letters of a Chinese keyboard made plain.
    static func plain(_ typed: String) -> String {
        String(String.UnicodeScalarView(typed.unicodeScalars.compactMap { mark -> Unicode.Scalar? in
            switch mark.value {
            case 0xFF01...0xFF5E: Unicode.Scalar(mark.value - 0xFEE0)
            case 0x3002: "."
            default: CharacterSet.whitespacesAndNewlines.contains(mark) || mark.value == 0x200B ? nil : mark
            }
        }))
    }
    /// A key as it goes into a header. Nil when it can't be one.
    static func key(_ typed: String) -> String? {
        var key = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if key.lowercased().hasPrefix("bearer ") { key = String(key.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
        return key.utf8.count <= 4096 && key.utf8.allSatisfy { (0x21...0x7E).contains($0) } ? key : nil
    }

    private static func bare(_ host: String) -> String { host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[]")) }
    private static func named(_ host: String) -> Bool {
        let name = bare(host)
        if name.contains(":") { return name.allSatisfy { $0.isHexDigit || $0 == ":" || $0 == "." } }
        if !name.contains(where: { !$0.isNumber && $0 != "." }) { return four(name) != nil }
        return !name.isEmpty && !name.hasPrefix(".") && !name.contains("..")
            && name.unicodeScalars.allSatisfy { $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "-_.".unicodeScalars.contains($0)) }
    }
    private static func four(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { $0.count <= 3 && ($0 == "0" || !$0.hasPrefix("0")) ? Int($0) : nil }
        return parts.count == 4 && numbers.count == 4 && numbers.allSatisfy { (0...255).contains($0) } ? numbers : nil
    }
    private static func itself(_ host: String) -> Bool {
        let name = bare(host)
        return ["localhost", "::1", "::", "0.0.0.0"].contains(name) || name.hasSuffix(".localhost") || four(name)?.first == 127
    }
    /// Addresses that can't leave the owner's own network, or Tailscale's. The
    /// same ones may use http in app.yml.
    static func near(_ host: String) -> Bool {
        let name = bare(host)
        if let part = four(name) {
            switch (part[0], part[1]) {
            case (10, _), (192, 168), (172, 16...31), (169, 254), (100, 64...127): return true
            default: return false
            }
        }
        if name.contains(":") { return ["fc", "fd", "fe8", "fe9", "fea", "feb"].contains(where: name.hasPrefix) && name.prefix(while: { $0 != ":" }).count == 4 }
        return name.hasSuffix(".local") || !name.isEmpty && !name.contains(".")
    }

    // MARK: What the server says

    /// This server without what it just turned down. Nil when its answer names
    /// nothing we could leave out.
    func after(_ status: Int, _ words: String) -> Self? {
        guard !market, [400, 422].contains(status) else { return nil }
        let words = words.lowercased()
        var next = self
        if words.contains("max_tokens") || words.contains("max_completion_tokens") { next.without.insert(.length) }
        if words.contains("temperature") { next.without.insert(.temperature) }
        if words.contains("tool_choice") { next.without.insert(.choice) }
        return next == self ? nil : next
    }
    /// Some say 429 for used-up credit too, which doesn't pass by itself like too
    /// many requests do. The same words with a time to wait are only a limit.
    static func meant(_ status: Int, _ reply: Data) -> Int {
        let words = String(decoding: reply, as: UTF8.self).lowercased()
        guard status == 429, !["retry in", "retrydelay", "try again in"].contains(where: words.contains) else { return status }
        return ["insufficient_quota", "insufficient balance", "insufficient_balance", "billing", "余额", "欠费"].contains(where: words.contains) ? 402 : status
    }
    /// The reason in an error, however the server wraps it.
    static func reason(_ reply: Data) -> String {
        guard let body = try? JSONSerialization.jsonObject(with: reply) else { return "" }
        func find(_ value: Any?) -> String? {
            switch value {
            case let text as String: text
            case let list as [Any]: list.lazy.compactMap(find).first
            case let part as [String: Any]: ["error", "message", "msg", "detail"].lazy.compactMap { find(part[$0]) }.first
            default: nil
            }
        }
        return String((find(body) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
    }
    /// What a speech model heard. Some write down what else they noticed, such as
    /// the language or the mood, in marks around it.
    static func heard(_ reply: Data) -> String? {
        let text: String
        if let body = try? JSONSerialization.jsonObject(with: reply) {
            guard let words = (body as? [String: Any])?["text"] as? String else { return nil }
            text = words
        } else {
            text = String(decoding: reply, as: UTF8.self)
            guard !text.hasPrefix("<!"), !text.lowercased().hasPrefix("<html") else { return nil }
        }
        return text.replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

extension RouterModel {
    /// A model on the owner's own server. How it counts is a guess until the test.
    static func own(_ id: String, at server: OwnServer) -> Self {
        let name = id.split(separator: "/").last.map(String.init) ?? id, small = name.lowercased()
        let gpt = small.hasPrefix("gpt-") && !small.hasPrefix("gpt-oss")
        return Self(id: id, name: name, maker: server.host, pixels: gpt || small.hasPrefix("claude"), chains: gpt ? true : nil)
    }
}
