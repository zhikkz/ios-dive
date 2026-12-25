import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Which network a Skydive call takes, what is changed in OpenAI's answer for
/// it, and what the report says. Ways.sh then drives the relay from outside.
@main struct WayChecks {
    static func main() {
        if CommandLine.arguments.contains("--relay") { return relay() }
        order()
        offers()
        notes()
        print("Passed network order, answers and report lines")
    }

    static func order() {
        precondition(CallWay.order(vpn: false, proxy: false, worked: nil) == [.open])
        precondition(CallWay.order(vpn: true, proxy: true, worked: nil) == [.vpn, .open])
        precondition(CallWay.order(vpn: true, proxy: false, worked: nil) == [.vpn, .open])
        precondition(CallWay.order(vpn: false, proxy: true, worked: nil) == [.proxy, .open])
        // What worked saves the next call the wait, but only while it still applies.
        precondition(CallWay.order(vpn: true, proxy: false, worked: .open) == [.open, .vpn])
        precondition(CallWay.order(vpn: false, proxy: false, worked: .vpn) == [.open])
        precondition(CallWay.order(vpn: true, proxy: false, worked: .proxy) == [.vpn, .open])
        precondition(CallWay.patience(linked: false, last: false) < 10)
        precondition(CallWay.patience(linked: true, last: false) == 15 && CallWay.patience(linked: false, last: true) == 15)
    }

    // The same shape as OpenAI's answer. The addresses are reserved for examples.
    static let answer = """
    v=0\r
    a=group:BUNDLE 0 1\r
    m=audio 9 UDP/TLS/RTP/SAVPF 111\r
    c=IN IP4 0.0.0.0\r
    a=mid:0\r
    a=candidate:993865896 1 udp 2130706431 203.0.113.9 3478 typ host ufrag kZ2q\r
    a=candidate:1432411780 1 tcp 1671430143 203.0.113.9 443 typ host tcptype passive ufrag kZ2q\r
    a=end-of-candidates\r
    a=ice-ufrag:kZ2q\r
    m=application 9 UDP/DTLS/SCTP webrtc-datachannel\r
    a=candidate:993865896 1 udp 2130706431 203.0.113.9 3478 typ host ufrag kZ2q\r
    a=candidate:1432411780 1 tcp 1671430143 203.0.113.9 443 typ host tcptype passive ufrag kZ2q\r
    a=mid:1\r

    """
    static func offers() {
        precondition(CallWay.door(in: answer) == .init(host: "203.0.113.9", port: 443))
        precondition(CallWay.offered(in: answer) == "udp 3478, tcp 443")
        precondition(CallWay.door(in: "v=0\r\na=candidate:1 1 udp 1 203.0.113.9 3478 typ host\r\n") == nil)
        precondition(CallWay.door(in: "a=candidate:1 1 tcp 1 203.0.113.9 9 typ host tcptype active\r\n") == nil)
        precondition(CallWay.offered(in: "v=0\r\na=candidate:1\r\na=candidate:1 1 udp 1 x 99999 typ host\r\n") == "nothing")
        let offer = """
        a=candidate:1 1 udp 2122260223 198.18.0.1 50000 typ host generation 0 network-id 1\r
        a=candidate:2 1 tcp 1518280447 198.18.0.1 9 typ host tcptype active generation 0\r
        a=candidate:3 1 udp 2122194687 127.0.0.1 50001 typ host generation 0\r
        a=candidate:4 1 udp 1 fd00::1 50002 typ host\r
        a=candidate:5 1 udp 1 0a1b.local 50003 typ host\r
        a=candidate:6 1 udp 1 203.0.113.77 50004 typ srflx raddr 0.0.0.0 rport 0\r

        """
        precondition(CallWay.addresses(in: offer) == ["198.18.0.1", "127.0.0.1"])

        let spots = CallWay.spots(in: answer, relay: 50100, at: ["198.18.0.1", "127.0.0.1"])
        precondition(spots.map(\.section) == [0, 0, 1, 1] && spots.map(\.mid) == ["0", "0", "1", "1"], "\(spots)") // Two addresses in each of two parts.
        precondition(spots.allSatisfy { $0.line.hasPrefix("candidate:7") && $0.line.contains(" 50100 typ host tcptype passive ufrag kZ2q") && $0.line.contains(" tcp 16714") })
        // The dearest there is, so WebRTC leaves it for any other that works.
        precondition(spots.allSatisfy { $0.line.hasSuffix(" network-cost 999") })
        let alone = CallWay.answer(answer, only: spots)
        precondition(!alone.contains("203.0.113.9") && !alone.contains("end-of-candidates") && alone.hasSuffix("\r\n"))
        // Each in its own part, and the rest as it was.
        let parts = alone.components(separatedBy: "m=")
        precondition(parts.count == 3 && !parts[0].contains(" 50100 ") && parts.dropFirst().allSatisfy { $0.components(separatedBy: "\r\na=candidate:").count == 3 }, alone)
        for line in answer.components(separatedBy: "\r\n") where !line.isEmpty && !line.contains("candidate") { precondition(alone.contains(line + "\r\n"), line) }
        precondition(CallWay.spots(in: answer, relay: 50100, at: []).isEmpty)
        precondition(CallWay.spots(in: "v=0\r\nm=audio 9 x 0\r\na=candidate:1 1 udp 1 203.0.113.9 3478 typ host\r\n", relay: 50100, at: ["127.0.0.1"]).isEmpty)
        let least = CallWay.spots(in: "m=audio 9 x 0\r\na=candidate:1 1 tcp 5 203.0.113.9 443 typ host tcptype passive\r\n", relay: 50100, at: ["127.0.0.1"])
        precondition(least.count == 1 && least[0].mid == nil && least[0].line.contains(" tcp 1 127.0.0.1 "))
        for (host, here) in [("127.0.0.1", true), ("localhost", true), ("::1", true), ("192.168.1.5", false), ("proxy.example", false)] {
            precondition(CallWay.Door(host: host, port: 1).here == here, host)
        }
    }

    static func notes() {
        let note = CallWay.note(.vpn, offered: "udp 3478, tcp 443", tries: [
            .init(network: "vpn", kind: "udp", port: 3478, asked: 9), .init(network: "vpn", kind: "tcp", port: 443, asked: 2, answered: 2, used: true),
            .init(network: "vpn", kind: "udp", port: 3478, asked: 3), .init(network: "proxy", kind: "tcp", port: 50100, asked: 0),
            .init(network: "Owner’s net", kind: "udp", port: 3478)], state: ["ice connected", "", "proxy refused 403", "203.0.113.9", "Name"])
        precondition(note == "way vpn · offered udp 3478, tcp 443 · vpn udp 3478 0/12, vpn tcp 443 2/2 used, proxy tcp 0/0, other udp 3478 0/0 · ice connected · proxy refused 403", note)
        precondition(CallWay.note(.open, offered: "nothing", tries: [], state: []) == "way open · offered nothing · nothing tried")
    }

    /// `target proxy socks`, then `note`, `files` or `close` on each line.
    static func relay() {
        setvbuf(stdout, nil, _IONBF, 0)
        let ports = readLine()!.split(separator: " ").compactMap { UInt16($0) }
        let relay = CallRelay(to: .init(host: "127.0.0.1", port: ports[0]), through: .init(host: "127.0.0.1", port: ports[1], socks: ports[2] == 1))!
        print(relay.port)
        while let line = readLine() {
            if line == "close" { relay.close(); usleep(200_000) }
            print(line == "files" ? String((0..<256).filter { fcntl($0, F_GETFD) != -1 }.count) : relay.note)
        }
    }
}
