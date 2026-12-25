import Foundation
import WebRTC

/// Two real WebRTC ends on this Mac: ours and one that answers like OpenAI's
/// server, with a UDP and a TCP address. Link.sh builds it with the same code
/// WebRTC has on an iPhone, so networks are told apart as they are there.
@main struct LinkChecks {
    static let factory = RTCPeerConnectionFactory()
    static let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)

    struct End {
        let peer: RTCPeerConnection, channel: RTCDataChannel
        func gathered() async throws -> String {
            for _ in 0..<150 where peer.iceGatheringState != .complete { try await Task.sleep(for: .milliseconds(20)) }
            return peer.localDescription?.sdp ?? ""
        }
        func close() { channel.close(); peer.close() }
    }
    static func end(_ options: RTCPeerConnectionFactoryOptions? = nil) -> End {
        // As in PhoneSession: one factory, and other networks for the next call.
        factory.setOptions(options ?? CallWay.open.options(relayed: false))
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        let peer = factory.peerConnection(with: config, constraints: constraints, delegate: nil)!
        let how = RTCDataChannelConfiguration()
        how.isNegotiated = true
        how.channelId = 0
        return End(peer: peer, channel: peer.dataChannel(forLabel: "", configuration: how)!)
    }

    /// `mute` stands for a VPN that lets nothing through by itself: the answer
    /// then names an address where nobody listens instead of the real one.
    static func call(_ way: CallWay, proxy: UInt16?, mute: Bool = false) async throws -> (open: Bool, note: String, addresses: [String]) {
        let ours = end(way.options(relayed: proxy != nil)), theirs = end()
        defer { ours.close(); theirs.close() }
        try await ours.peer.setLocalDescription(ours.peer.offer(for: constraints))
        let offer = try await ours.gathered()
        try await theirs.peer.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: offer.components(separatedBy: "\r\n").filter { !$0.hasPrefix("a=candidate") }.joined(separator: "\r\n")))
        try await theirs.peer.setLocalDescription(theirs.peer.answer(for: constraints))
        var answer = try await theirs.gathered()
        guard let door = CallWay.door(in: answer) else { fatalError("No TCP address in the answer: \(CallWay.offered(in: answer))") }
        let addresses = CallWay.addresses(in: offer)
        if mute { answer = answer.replacingOccurrences(of: " \(door.host) ", with: " 203.0.113.9 ") }
        var relay: CallRelay?
        defer { relay?.close() }
        if let proxy {
            relay = CallRelay(to: door, through: .init(host: "127.0.0.1", port: proxy))
            answer = CallWay.answer(answer, relay: relay!.port, at: addresses, alone: way == .proxy)!
        }
        try await ours.peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
        let end = Date.now.addingTimeInterval(8)
        while ours.channel.readyState != .open, Date.now < end { try await Task.sleep(for: .milliseconds(25)) }
        let note = await way.note(ours.peer, answer: answer, relay: relay)
        print(way.rawValue, "addresses", addresses.count, "·", note)
        return (ours.channel.readyState == .open, note, addresses)
    }

    static func main() async throws {
        setvbuf(stdout, nil, _IONBF, 0)
        let proxy = UInt16(CommandLine.arguments[1])!, vpn = CommandLine.arguments.dropFirst(2).first

        let plain = try await call(.open, proxy: nil)
        precondition(plain.open && plain.note.hasPrefix("way open · offered ") && plain.note.contains(" used") && !plain.addresses.contains("127.0.0.1"))

        let relayed = try await call(.proxy, proxy: proxy)
        precondition(relayed.open && relayed.note.contains("proxy tcp") && relayed.note.contains(" used") && relayed.note.hasSuffix("proxy connected"))

        let deaf = try await call(.open, proxy: nil, mute: true)
        precondition(!deaf.open && !deaf.note.contains(" used") && !deaf.note.contains("ice connected"))

        guard let vpn else { print("Passed WebRTC on every network and through a proxy"); return }
        precondition(LoopbackProbe.carriesAll())
        // Only the VPN's address, and nothing goes past it.
        let inside = try await call(.vpn, proxy: nil, mute: true)
        precondition(!inside.open && inside.addresses == [vpn] && inside.note.contains("vpn udp"), "\(inside.addresses.count)")
        // A VPN that swallows both, with a proxy that carries the call anyway.
        let rescued = try await call(.vpn, proxy: proxy, mute: true)
        precondition(rescued.open && Set(rescued.addresses) == [vpn, "127.0.0.1"] && rescued.note.contains("proxy tcp") && rescued.note.contains(" used"))
        print("Passed WebRTC on every network, inside a VPN and through a proxy")
    }
}
