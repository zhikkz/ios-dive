// Changed for iOS Dive. See NOTICE.
#if !targetEnvironment(simulator)
#error("Never build the isolated Flight doubles on a device")
#endif
import SwiftUI

// No account, browser, microphone, screen share, network or native input code.
struct AuthorizationPage: Identifiable {
    let url: URL
    let id = UUID()
}
struct LoginSheet: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button("Close offline sign-in") { dismiss() }.accessibilityIdentifier("test.closeLogin")
    }
}
@MainActor @Observable final class OfflineAccount {
    var browserURL: URL?
}
// The device self-check is not part of this target.
struct SelfCheckView: View {
    let kind: Int
    let model: FlightModel
    let live: FlightLive
    var body: some View {
        if kind == 1 {
            NavigationStack {
                FlightView(model: model).navigationTitle("Test one tap").navigationBarTitleDisplayMode(.inline)
            }.task { try? await Task.sleep(for: .milliseconds(500)); model.test() }
        } else if kind == 5 {
            Color.white.sheet(isPresented: .constant(true)) { AgentPage(save: { _, _ in nil }) {} }
        } else if kind == 3 || kind == 4 {
            Color.white.sheet(isPresented: .constant(true)) { YourAIPage(brain: .own, use: { _ in }, connect: live.connect, forget: live.forget, pairServer: live.connect) {} }
        } else if kind == 6 || kind == 7 {
            Color.white.sheet(isPresented: .constant(true)) { PickerPage(ears: kind == 7) }
        } else {
            Color.white.sheet(isPresented: .constant(true)) { FaultSheet(fault: .notFound, report: FlightPath.sample(.notFound)) }
        }
    }
}
/// One of the two lists by itself, with a test of each kind.
private struct PickerPage: View {
    let ears: Bool
    @State private var list: ModelList = {
        var list = ModelList()
        list.take(RouterCatalog.home)
        _ = list.add("my/seer-pro:32b", at: RouterCatalog.server)
        list.note(.init(end: .hit, seconds: 1.4, pixels: false), for: "qwen3-vl:32b")
        list.note(.init(end: .missed), for: "blind")
        return list
    }()
    var body: some View {
        FlightPage(title: ears ? "Hears you" : "Sees and taps", close: {}) {
            let setup = RouterSetup(hands: .own("qwen3-vl:32b", at: RouterCatalog.server), server: RouterCatalog.server)
            if ears { EarsPicker(setup: setup, list: $list) { _ in } } else { ModelPicker(setup: setup, chosen: setup.hands.id, list: $list) { _ in } }
        }
    }
}
/// Stills of screens that otherwise need taps to reach.
enum SelfCheck {
    static var requested: Int? {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--test-open-tap") ? 1 : args.contains("--test-open-report") ? 2
            : args.contains("--test-open-own") ? 3 : args.contains("--test-open-ai") ? 4 : args.contains("--test-open-agent") ? 5
            : args.contains("--test-open-models") ? 6 : args.contains("--test-open-ears") ? 7 : nil
    }
}

/// No key and no network here.
enum AgentVault { static func read() -> Data? { nil } }
extension AgentServer {
    static var saved: Self?
    static var ready: Bool { saved != nil }
    /// The other half of the pairing, for the one code the test types.
    static func line(_ base: URL) -> AgentLink.Send {
        { _, _, body in
            let asked = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:], code = Data("ABCDEFGHJKMNPQRSTVWXYZ012".utf8)
            func proof(_ lines: String...) -> String { AgentProof.make(code, Data(lines.joined(separator: "\n").utf8)).base64EncodedString() }
            guard let to = asked["to"] as? String, let name = asked["name"] as? String, let nonce = asked["nonce"] as? String,
                  proof("ios-dive pair 1", to, name, nonce) == asked["proof"] as? String else { return .init(status: 403, proof: nil, body: Data(#"{"error":"code"}"#.utf8)) }
            let mine = Data(repeating: 7, count: 32).base64EncodedString()
            return .init(status: 200, proof: nil, body: try JSONSerialization.data(withJSONObject: ["id": "phone123", "nonce": mine, "proof": proof("ios-dive paired 1", to, "phone123", nonce, mine)]))
        }
    }
}
enum OwnVault { static func read(_ server: OwnServer) -> String? { nil } }
enum PhoneSpeech { @discardableResult static func ready(_ language: String?) async throws -> Bool { true } }
enum RouterProbe {
    enum Outcome { case hit(seconds: Double), turned(pixels: Bool, seconds: Double), missed, idle, refused(String), failed(String) }
    static func run(_ setup: RouterSetup, key: String? = nil) async -> (outcome: Outcome, setup: RouterSetup) {
        try? await Task.sleep(for: .milliseconds(200))
        return (setup.hands.id == "blind" ? .idle : .hit(seconds: 1.2), setup)
    }
}
enum EarsProbe {
    enum Outcome { case heard(String, seconds: Double), nothing, failed(String) }
    static func run(_ setup: RouterSetup) async -> Outcome {
        try? await Task.sleep(for: .milliseconds(200))
        return setup.ears == "deaf" ? .nothing : .heard("Open Maps.", seconds: 0.6)
    }
}
// The real ones belong to files that use the network.
extension RouterSetup {
    var fitted: RouterModel {
        var hands = hands
        hands.pixels = tuning.pixels ?? hands.pixels
        return hands
    }
}
extension FlightFault {
    static func silent(_ server: OwnServer, _ error: Error) -> Self { .silent(server.host, near: server.near) }
}
enum RouterCatalog {
    static let server = try! OwnServer.read("192.168.1.20:11434")
    static var home: ModelList.Offer { .init(hands: ["blind", "llama4:scout", "qwen3-vl:32b"].map { .own($0, at: server) }, ears: ["whisper-1"]) }
    static func load(_ server: OwnServer, key: String?) async throws -> ModelList.Offer {
        try? await Task.sleep(for: .milliseconds(200))
        if server.market { return .init(hands: RouterModel.tested, ears: RouterSetup.live + ["openai/whisper-1"]) }
        guard server.near else { throw RouterReply.Broken(status: 401, words: "") }
        return home
    }
    static func credit() async -> Double? { nil }
}

@MainActor final class FlightLive: ObservableObject {
    let account = OfflineAccount()
    @Published var phase: SoloPhase = .idle
    @Published var brain = Brain.own
    /// The signed-in states have a model of their own.
    func use(_ next: Brain) { brain = next; signedIn = next == .own ? RouterSetup.own != nil : next == .agent ? AgentServer.ready : ProcessInfo.processInfo.arguments.contains("--test-signed-in") }
    func connect(_ setup: RouterSetup, key: String?) -> String? { RouterSetup.own = setup; brain = .own; signedIn = true; return nil }
    func forget(_ server: OwnServer) -> String? {
        RouterSetup.known.removeAll { $0.server.base == server.base }
        signedIn = RouterSetup.own != nil
        return nil
    }
    func connect(_ server: AgentServer, key: Data) -> String? {
        AgentServer.saved = server
        // As if a session had been there already.
        AgentServer.saved?.allowed["claude12"] = .init(name: "Claude", acts: true)
        brain = .agent
        signedIn = true
        return nil
    }
    @Published var signedIn = ProcessInfo.processInfo.arguments.contains("--test-signed-in")
    @Published var signingIn = false
    @Published var fault: FlightFault? = ProcessInfo.processInfo.arguments.contains("--test-error") ? .vpnLost : nil
    var report: String { FlightPath.sample(fault) }
    var status = ""
    var level: Float = 0
    var events = 0
    var activeSeconds = 0
    var lastAnswer: String?
    @Published var ask: OwnerAsk?
    func allow(_ yes: Bool) { ask = nil; lastAnswer = yes ? "You said yes." : "You said no." }
    func reply(_ words: String) -> Bool { lastAnswer = "You wrote: " + words; objectWillChange.send(); return true }
    @Published var needsPairing=false
    private var didRepair=false
    private var didFail=false
    /// The guide checks the connection by itself, which would clear the fault to show.
    private var frozen=false
    @Published var installedHere=false
    @Published var checked=false
    var aloft=false
    var checking=false
    @Published var readyForLogin=false
    @Published var supportStep:SupportStep = .idle
    // Frozen presentation states for the disposable simulator. The production
    // target does not include this file or any launch-argument handlers.
    init() {
        let args = ProcessInfo.processInfo.arguments
        ModelList.clear()
        RouterSetup.own = args.contains("--test-signed-in") ? RouterSetup(hands: .own("qwen3-vl:32b", at: RouterCatalog.server), server: RouterCatalog.server) : nil
        guard let idx = args.firstIndex(of: "--test-preview"), args.indices.contains(idx + 1) else { return }
        let state = args[idx + 1]
        let completed = ["ready", "warming", "sharing", "listening", "question", "asking", "reply", "interrupted"].contains(state)
        // Any entry of the catalogue, such as fault-31.
        if state.hasPrefix("fault-") {
            UserDefaults.standard.set(false, forKey:"flight.completedSetup")
            fault = FlightFault.all.first { state == "fault-\($0.code)" }
            precondition(fault != nil, "Unknown fault")
            frozen = true
            if fault?.fix == .prepare { supportStep = .offer }
            return
        }
        UserDefaults.standard.set(completed, forKey:"flight.completedSetup")
        switch state {
        case "guest", "paired", "ready": break
        case "warming":
            phase = .waking
            status = "Starting the local connection…"
        case "sharing": phase = .sharing
        case "listening", "question", "asking":
            if state == "question" { lastAnswer = "The 7:30 and 8:15 tables are both free. Which one should I book?" }
            if state == "asking" { ask = OwnerAsk(["title": "Send “Running ten minutes late” to Sam in Messages"]) }
            phase = .live
            activeSeconds = 24
            level = 0.58
            events = 3
        case "reply":
            lastAnswer = "83 × 17 is 1,411."
        case "interrupted":
            activeSeconds = 24
            fault = .vpnLost
        case "reconnect":
            needsPairing = true
            fault = .pairingRejected
        case "prepare": supportStep = .offer
        case "preparing", "signing", "installing", "verifying":
            phase = .waking
            checking = true
            switch state {
            case "signing": supportStep = .signing
            case "installing": supportStep = .installing
            case "verifying": supportStep = .verifying
            default: supportStep = .downloading(65)
            }
        case "finished", "connect":
            installedHere = true
            checked = true
            readyForLogin = true
        default: preconditionFailure("Unknown preview state")
        }
    }

    func pairingChanged(){if needsPairing {didRepair=true}; fault=nil; needsPairing=false;readyForLogin=false;checked=false;supportStep = .idle}
    func checkConnection(){
        if frozen {return}
        fault=nil
        if !didRepair && ProcessInfo.processInfo.arguments.contains("--test-repair") {
            needsPairing=true;fault = .pairingRejected
        } else if !didFail && ProcessInfo.processInfo.arguments.contains("--test-not-found") {
            didFail=true;fault = .notFound
        } else if ProcessInfo.processInfo.arguments.contains("--test-missing"){
            // The real app carries on into the download by itself.
            supportStep = .offer
            prepareControls()
        }else{
            checked=true; readyForLogin=true
        }
    }
    func prepareControls(){
        precondition(phase == .idle && supportStep == .offer)
        if ProcessInfo.processInfo.arguments.contains("--test-progress") {
            phase = .waking;checking=true;supportStep = .downloading(65)
            return
        }
        fault=nil;installedHere=true; supportStep = .idle;checked=true;readyForLogin=true
    }
    var elsewhere = false
    func foreground() {}
    func locked() { stop() }
    func start() {
        precondition(signedIn && !signingIn && phase == .idle)
        phase = .sharing
    }
    func stop() { phase = .idle;checking=false;supportStep = .idle }
    func ending() {}
    func signIn(_ next: Brain? = nil) {
        precondition(!signingIn && phase == .idle)
        if let next { use(next) }
        precondition(!signedIn && !brain.typed)
        signingIn = true
        account.browserURL = URL(string: "about:blank")
    }
    func cancelSignIn() { signingIn = false; account.browserURL = nil }
    func signOut() { signedIn = false; if brain == .own { RouterSetup.own = nil }; if brain == .agent { AgentServer.saved = nil } }
    func dismissError() { fault = nil }
    func clear() { lastAnswer = nil; checked = false; dismissError() }
}
