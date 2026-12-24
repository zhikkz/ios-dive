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
        } else if kind == 3 || kind == 4 {
            Color.white.sheet(isPresented: .constant(true)) { YourAIPage(brain: .own, use: { _ in }, connect: live.connect, pairServer: live.connect) {} }
        } else {
            Color.white.sheet(isPresented: .constant(true)) { FaultSheet(fault: .notFound, report: FlightPath.sample(.notFound)) }
        }
    }
}
/// Stills of screens that otherwise need taps to reach.
enum SelfCheck {
    static var requested: Int? {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--test-open-tap") ? 1 : args.contains("--test-open-report") ? 2
            : args.contains("--test-open-own") ? 3 : args.contains("--test-open-ai") ? 4 : nil
    }
}

/// No key and no network here.
enum RouterVault { static func read() -> String? { nil } }
extension AgentServer {
    static var saved: Self?
    static var ready: Bool { saved != nil }
    static func line(_ base: URL) -> AgentLink.Send { { _, _, _ in throw URLError(.notConnectedToInternet) } }
}
enum OwnVault { static func read(_ server: OwnServer) -> String? { nil } }
enum PhoneSpeech { @discardableResult static func ready(_ language: String?) async throws -> Bool { true } }
enum RouterProbe {
    enum Outcome { case hit(seconds: Double), turned(pixels: Bool, seconds: Double), missed, idle, failed(String) }
    static func run(_ setup: RouterSetup, key: String? = nil) async -> (outcome: Outcome, setup: RouterSetup) {
        (setup.hands.id == "blind" ? .idle : .hit(seconds: 1.2), setup)
    }
}

@MainActor final class FlightLive: ObservableObject {
    let account = OfflineAccount()
    @Published var phase: SoloPhase = .idle
    @Published var brain = Brain.own
    /// The signed-in states have a model of their own.
    func use(_ next: Brain) { brain = next; signedIn = next == .own ? RouterSetup.own != nil : next == .agent ? AgentServer.ready : ProcessInfo.processInfo.arguments.contains("--test-signed-in") }
    func connect(_ setup: RouterSetup, key: String?) -> String? { RouterSetup.own = setup; brain = .own; signedIn = true; return nil }
    func connect(_ server: AgentServer, key: Data) -> String? { AgentServer.saved = server; brain = .agent; signedIn = true; return nil }
    func connect(key: String) async -> String? { "OpenRouter didn’t accept that key." }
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
    var checking=false
    @Published var readyForLogin=false
    @Published var supportStep:SupportStep = .idle
    // Frozen presentation states for the disposable simulator. The production
    // target does not include this file or any launch-argument handlers.
    init() {
        let args = ProcessInfo.processInfo.arguments
        let sample = try? OwnServer.read("192.168.1.20:11434")
        RouterSetup.own = args.contains("--test-signed-in") ? sample.map { RouterSetup(hands: .own("qwen3-vl:32b", at: $0), server: $0) } : nil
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
