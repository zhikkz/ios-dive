import Foundation

/// Which network the screen and voice of a Skydive call take. They don't go
/// where web requests go by themselves: WebRTC tries every network at once and
/// likes plain Wi-Fi better than a VPN. Whoever reaches OpenAI only through
/// their VPN could sign in, and then the call never opened.
enum CallWay: String, Sendable {
    /// Every network at once. The first that works wins.
    case open
    /// Only the VPN that carries everything else on this iPhone.
    case vpn
    /// Only the proxy that web requests go through.
    case proxy

    /// The way that opened last, until the app is closed.
    @MainActor static var worked: CallWay?

    /// The owner's way first, then any. What worked before comes first of all.
    static func order(vpn: Bool, proxy: Bool, worked: CallWay?) -> [CallWay] {
        let ways: [CallWay] = vpn ? [.vpn, .open] : proxy ? [.proxy, .open] : [.open]
        guard let worked, ways.contains(worked) else { return ways }
        return [worked] + ways.filter { $0 != worked }
    }

    /// Seconds to wait for the call to open. With another way left, not long
    /// for a network that lets nothing through.
    static func patience(linked: Bool, last: Bool) -> Double { linked || last ? 15 : 7 }

    /// Seconds a VPN has for the call before the proxy joins in. A call through
    /// a proxy waits for every lost packet, so it is only for where the VPN fails.
    static let lead = 1.5

    /// A server and its port. Never for the report.
    struct Door: Equatable, Sendable {
        let host: String, port: UInt16
        var socks = false
        /// Whether it runs on this iPhone, as a VPN app's proxy does. Another
        /// one is set for the Wi-Fi network.
        var here: Bool { host.lowercased() == "localhost" || host == "::1" || host.hasPrefix("127.") }
    }

    // MARK: What the two sides offer

    private static func fields(_ line: Substring) -> [Substring]? {
        guard line.hasPrefix("a=candidate:") else { return nil }
        let parts = line.split(separator: " ")
        return parts.count >= 8 && parts[6] == "typ" ? parts : nil
    }
    private static func lines(_ sdp: String) -> [Substring] {
        sdp.split(omittingEmptySubsequences: true) { $0.isNewline }
    }
    private static func listens(_ parts: [Substring]) -> Bool {
        guard parts[2].lowercased() == "tcp", let type = parts.firstIndex(of: "tcptype") else { return false }
        return parts.indices.contains(type + 1) && parts[type + 1] == "passive"
    }
    /// Where OpenAI also takes the call over TCP.
    static func door(in answer: String) -> Door? {
        lines(answer).compactMap(fields).first(where: listens).flatMap { parts in
            UInt16(parts[5]).map { Door(host: String(parts[4]), port: $0) }
        }
    }
    /// The addresses of this iPhone that the call may start from.
    static func addresses(in offer: String) -> [String] {
        lines(offer).compactMap(fields).reduce(into: []) { found, parts in
            let address = String(parts[4])
            guard parts[7] == "host", address.split(separator: ".").count == 4, !address.hasSuffix(".local"), !found.contains(address) else { return }
            found.append(address)
        }
    }
    /// "udp 3478, tcp 443", for the report.
    static func offered(in answer: String) -> String {
        let all = lines(answer).compactMap(fields).reduce(into: [String]()) { found, parts in
            let kind = parts[2].lowercased()
            guard ["udp", "tcp"].contains(kind), let port = UInt16(parts[5]) else { return }
            let one = "\(kind) \(port)"
            if !found.contains(one) { found.append(one) }
        }
        return all.isEmpty ? "nothing" : all.prefix(6).joined(separator: ", ")
    }
    /// Our own relay as a place to connect to.
    struct Spot: Equatable {
        let line: String, section: Int
        var mid: String?
    }
    /// One for each address, in every part of the answer that offers TCP.
    ///
    /// WebRTC compares what networks cost before anything else, and the way to
    /// the relay costs nothing, a VPN 50. So the relay says that it is dear.
    static func spots(in answer: String, relay port: UInt16, at addresses: [String]) -> [Spot] {
        var found = [Spot](), section = -1, start = 0, mid: String?
        for line in lines(answer) {
            if line.hasPrefix("m=") { section += 1; start = found.count; mid = nil }
            // Before or after the places.
            if line.hasPrefix("a=mid:") {
                mid = String(line.dropFirst(6))
                for index in start..<found.count { found[index].mid = mid }
            }
            guard section >= 0, found.count == start, let parts = fields(line), listens(parts), let rank = Int(parts[3]) else { continue }
            for (index, address) in addresses.prefix(6).enumerated() {
                var next = parts.map(String.init)
                next[0] = "candidate:7\(index)\(port)"
                next[3] = String(max(1, rank - 1000 - index))
                next[4] = address
                next[5] = String(port)
                found.append(Spot(line: (next + ["network-cost", "999"]).joined(separator: " "), section: section, mid: mid))
            }
        }
        return found
    }
    /// The answer with nothing but these places to connect to.
    static func answer(_ sdp: String, only spots: [Spot]) -> String {
        var result = [String](), section = -1
        func close() { result += spots.filter { $0.section == section }.map { "a=" + $0.line } }
        for line in lines(sdp) where !line.hasPrefix("a=candidate:") && line != "a=end-of-candidates" {
            if line.hasPrefix("m=") { close(); section += 1 }
            result.append(String(line))
        }
        close()
        return result.joined(separator: "\r\n") + "\r\n"
    }

    // MARK: What was tried, for the report

    /// One attempt between two addresses, without the addresses.
    struct Try {
        var network: String, kind: String, port: Int
        var asked = 0, answered = 0
        var used = false
    }
    static func note(_ way: CallWay, offered: String, tries: [Try], state: [String]) -> String {
        let networks = ["wifi", "cellular", "vpn", "ethernet", "proxy"]
        var sums = [(name: String, asked: Int, answered: Int, used: Bool)]()
        for one in tries {
            let name = "\(networks.contains(one.network) ? one.network : "other") \(one.kind == "tcp" ? "tcp" : "udp")" + (one.network == "proxy" ? "" : " \(one.port)")
            if let index = sums.firstIndex(where: { $0.name == name }) {
                sums[index].asked += one.asked
                sums[index].answered += one.answered
                sums[index].used = sums[index].used || one.used
            } else { sums.append((name, one.asked, one.answered, one.used)) }
        }
        let tried = sums.prefix(8).map { "\($0.name) \($0.answered)/\($0.asked)" + ($0.used ? " used" : "") }
        let words = state.filter { !$0.isEmpty && $0.utf8.count < 24 && $0.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 32 || $0 == 45 } }
        return (["way \(way.rawValue)", "offered \(offered)", tried.isEmpty ? "nothing tried" : tried.joined(separator: ", ")] + words).joined(separator: " · ")
    }
}
