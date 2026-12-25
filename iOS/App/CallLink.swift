import CFNetwork
import Foundation
@preconcurrency import WebRTC

/// The part of CallWay that needs WebRTC. Tests/Flight/Link.sh runs it on a Mac.
extension CallWay {
    /// The networks WebRTC may use. This list replaces its own, which leaves out
    /// only this iPhone's inner network. The relay is easiest to reach there.
    func options(relayed: Bool) -> RTCPeerConnectionFactoryOptions {
        let options = RTCPeerConnectionFactoryOptions()
        options.ignoreLoopbackNetworkAdapter = !relayed
        options.ignoreWiFiNetworkAdapter = self == .vpn
        options.ignoreCellularNetworkAdapter = self == .vpn
        options.ignoreEthernetNetworkAdapter = self == .vpn
        return options
    }

    /// Waits until the call is open, or until this way has had its time.
    /// `spots` lead to the relay and join in when nothing else got through.
    func open(_ channel: RTCDataChannel, of peer: RTCPeerConnection, spots: [Spot], last: Bool) async throws {
        let began = ProcessInfo.processInfo.systemUptime
        var spots = spots
        while channel.readyState == .connecting {
            let linked = [.connected, .completed].contains(peer.iceConnectionState), spent = ProcessInfo.processInfo.systemUptime - began
            guard spent < Self.patience(linked: linked, last: last) else { return }
            if !linked, spent >= Self.lead, !spots.isEmpty {
                Self.join(peer, spots)
                spots = []
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }

    private static func join(_ peer: RTCPeerConnection, _ spots: [Spot]) {
        for spot in spots { peer.add(RTCIceCandidate(sdp: spot.line, sdpMLineIndex: Int32(spot.section), sdpMid: spot.mid)) { _ in } }
    }

    /// How the attempt went, without addresses.
    func note(_ peer: RTCPeerConnection, answer: String, relay: CallRelay?) async -> String {
        let ice = switch peer.iceConnectionState {
        case .new: "ice new"
        case .checking: "ice checking"
        case .connected, .completed: "ice connected"
        case .failed: "ice failed"
        case .disconnected: "ice disconnected"
        default: "ice closed"
        }
        let port = relay.map { Int($0.port) }
        let tries = await withCheckedContinuation { (done: CheckedContinuation<[Try], Never>) in
            peer.statistics { done.resume(returning: Self.tries(in: $0.statistics, relay: port)) }
        }
        return Self.note(self, offered: Self.offered(in: answer), tries: tries, state: [ice, relay?.note ?? ""])
    }
    private static func tries(in all: [String: RTCStatistics], relay: Int?) -> [Try] {
        // A pair can carry the call before the other end has agreed to it.
        let chosen = Set(all.values.filter { $0.type == "transport" }.compactMap { $0.values["selectedCandidatePairId"] as? String })
        return all.values.filter { $0.type == "candidate-pair" }.sorted { $0.id < $1.id }.compactMap { pair in
            guard let near = all[pair.values["localCandidateId"] as? String ?? ""]?.values,
                  let far = all[pair.values["remoteCandidateId"] as? String ?? ""]?.values,
                  let port = far["port"] as? Int else { return nil }
            func count(_ name: String) -> Int { (pair.values[name] as? NSNumber)?.intValue ?? 0 }
            // From the inner network, only the relay can be reached.
            let inner = (near["address"] as? String ?? near["ip"] as? String ?? "").hasPrefix("127.")
            if inner, port != relay, count("responsesReceived") == 0 { return nil }
            return Try(network: port == relay ? "proxy" : near["networkType"] as? String ?? "", kind: far["protocol"] as? String ?? "", port: port,
                       asked: count("requestsSent"), answered: count("responsesReceived"),
                       used: chosen.contains(pair.id))
        }
    }

    /// The proxy a request to ChatGPT goes through, set by a VPN app or for a Wi-Fi network.
    static func systemProxy() -> Door? {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue(), let url = URL(string: "https://chatgpt.com"),
              let first = (CFNetworkCopyProxiesForURL(url as CFURL, settings).takeRetainedValue() as? [[String: Any]])?.first,
              let kind = first[kCFProxyTypeKey as String] as? String,
              let host = first[kCFProxyHostNameKey as String] as? String, !host.isEmpty,
              let port = (first[kCFProxyPortNumberKey as String] as? NSNumber).flatMap({ UInt16(exactly: $0.intValue) }) else { return nil }
        let socks = kind == kCFProxyTypeSOCKS as String
        guard socks || kind == kCFProxyTypeHTTPS as String || kind == kCFProxyTypeHTTP as String else { return nil }
        return Door(host: host, port: port, socks: socks)
    }
}
