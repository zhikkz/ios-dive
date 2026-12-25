// Changed for iOS Dive. See NOTICE.
import SwiftUI
import UIKit

/// Each screen follows a real setup milestone. Only the owner can approve
/// pairing, the local VPN, installation or account access.
struct FlightGuide: View {
    @ObservedObject var model: FlightLive
    @ObservedObject var device: FlightModel
    let finish: () -> Void
    let test: () -> Void
    /// Opens the page for the owner's own model, and the one about OpenRouter.
    let own: () -> Void
    let router: () -> Void
    let agent: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.scenePhase) private var scene
    @State private var showingDetails = false
    @State private var recheck = false
    private var busy: Bool { device.pairing || device.busy || model.phase != .idle || model.signingIn }
    private var repair: Bool { model.needsPairing || device.repairSuggested }
    /// The latest failure from pairing, the tap test or the connection check.
    private var fault: FlightFault? { busy ? nil : device.fault ?? model.fault }
    private var report: String { device.fault != nil ? device.report : model.report }
    private var error: Bool { fault != nil }
    private var offer: Bool { model.supportStep == .offer && !busy && !error }
    private var verified: Bool { !repair && model.readyForLogin && !busy && !error }
    private var complete: Bool { verified && model.signedIn }
    private var step: Int { !device.paired || device.pairing || repair ? 1 : (verified ? 3 : 2) }
    private var title: String {
        if device.pairing || device.busy { return device.title }
        if let fault { return fault.title }
        if repair && !busy { return L("Pair this iPhone again") }
        if model.signingIn { return L("Finish signing in") }
        if let t = model.supportStep.title { return t }
        if model.phase == .stopping { return model.status.isEmpty ? L("Finishing up") : L("Checking controls") }
        if model.phase != .idle { return L("Checking controls") }
        if !device.paired { return device.title.isEmpty ? L("Your iPhone, by voice") : device.title }
        if verified { return L("Controls verified") }
        return L("Check this iPhone")
    }
    private var subtitle: String {
        if device.pairing || device.busy { return device.info }
        if let fault { return fault.message }
        if repair && !busy {
            return
                L("iOS didn’t accept the saved pairing. Pair again on Wi-Fi. Your AI stays connected.")
        }
        if model.signingIn { return L("Return here after approving in Safari.") }
        if offer { return (model.aloft ? L("Turn Airplane Mode off again. ") : "") + L("One small download lets iOS Dive tap, type and switch apps.") }
        if busy { return model.status.isEmpty ? L("Keep iOS Dive open.") : model.status }
        if !device.paired {
            return device.info.isEmpty
                ? L("Ask iOS Dive to open apps, tap and type. Pair this iPhone on Wi-Fi to get started.")
                : device.info
        }
        if complete {
            return L("Try a tap here, or finish setup and start talking.")
        }
        if verified {
            return switch model.brain {
            case .own: L("Last step: enter the address of the model that should run your iPhone.")
            case .mix: L("Connect OpenRouter to use your own models.")
            case .skydive: L("Connect ChatGPT to use Skydive.")
            case .agent: L("Last step: pair with the server your agents connect to.")
            }
        }
        return L("You’re paired. Let’s make sure iOS Dive can control your iPhone.")
    }
    private var note: String {
        if busy { return "" }
        if fault != nil { return "" }
        if repair { return L("Approve iOS Dive in Settings → Privacy & Security → Developer Mode.") }
        let files = L("Setup may download 20.5\u{00A0}MB and send device details to Apple.")
        if !device.paired { return L("Pairing stays on your iPhone. ") + files }
        if offer { return L("20.5 MB from GitHub or jsDelivr, over cellular if there’s no Wi-Fi. Apple receives device details to approve setup.") }
        if verified && !model.signedIn {
            if model.brain == .agent { return L("Agents never reach this iPhone directly. It calls your server, and only during a session you start.") }
            return model.brain == .own ? L("Any server that speaks OpenAI’s chat format, online or on your own network.") : L("Independent app. Sign-in may say Codex.")
        }
        if complete { return L("You’ll approve the mic and screen before each call.") }
        return (LocalRoute.borrowed ? L("Connects through LocalDevVPN. ") : L("Uses a local VPN, which may disconnect yours. ")) + files
    }
    var body: some View {
        GeometryReader { bounds in
            let tight = bounds.size.height < 660 || type.isAccessibilitySize
            VStack(spacing: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        FlightCloud(
                            symbol: error ? "exclamationmark" : verified ? "checkmark" : nil,
                            moving: busy, paused: showingDetails || scene != .active
                        )
                        .frame(height: error ? (tight ? 72 : 104) : tight ? 116 : (device.pairing ? 148 : min(190, bounds.size.height * 0.29)))
                        .padding(.bottom, error ? 16 : tight ? 22 : 38)
                        if !model.supportStep.busy {
                            SetupSteps(step: step, finished: complete)
                        }
                        Text(title).font(.system(.title, design: .default, weight: .bold))
                            .tracking(-0.8).multilineTextAlignment(.center)
                            .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader).padding(.top, 20)
                            .padding(.horizontal, 18)
                        if let progress = model.supportStep.progress {
                            let value = model.checked ? 1 : progress
                            ProgressView(value: value)
                                .progressViewStyle(SetupTrack())
                                .accessibilityLabel("Setup progress")
                                .accessibilityIdentifier("flight.preparation.progress")
                                .frame(maxWidth: 230).padding(.horizontal, 28).padding(.top, 24)
                                .animation(reduced ? nil : .easeOut(duration: 0.23), value: value)
                        } else {
                            Text(subtitle).font(.body).foregroundStyle(FlightPalette.detail)
                                .lineSpacing(3).frame(maxWidth: 360).fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 30).padding(.top, 12)
                            if let fault {
                                FaultSteps(fault: fault).padding(.horizontal, 22).padding(.top, 20)
                            }
                            if device.pairing {
                                Text(
                                    "If iOS needs a restart, confirm Developer Mode after unlocking, then pair again."
                                )
                                .foregroundStyle(FlightPalette.detail).font(.subheadline).padding(.horizontal, 32)
                                .padding(.top, 18)
                            } else if busy {
                                ProgressView().tint(FlightPalette.action).padding(.top, 20)
                            }
                        }
                        if type.isAccessibilitySize { footer.padding(.top, 16) }
                    }
                    .padding(.vertical, 12).frame(maxWidth: .infinity)
                }
                .defaultScrollAnchor(.center, for: .alignment).scrollBounceBehavior(.basedOnSize)
                .id(step.description + title)
                VStack(spacing: 12) {
                    Group { if let fault {
                        HStack(spacing: 28) {
                            FaultDetailsButton(fault: fault, report: report)
                            if fault.fix == .appSettings {
                                Button("Try again") { device.paired ? check() : device.pair() }
                                    .accessibilityIdentifier("flight.recheck")
                            } else if device.paired && fault.fix != .retry && fault.fix != .prepare {
                                Button("Check again", action: check)
                                    .accessibilityIdentifier("flight.recheck")
                            }
                        }
                    } else if repair && !busy {
                        Button("Check again", action: check)
                            .accessibilityIdentifier("flight.recheck")
                    } else if complete {
                        Button("Test one tap", action: test).accessibilityIdentifier("flight.guide.tap")
                    } else if offer {
                        Button("Setup details") { showingDetails = true }
                            .accessibilityIdentifier("flight.details")
                    } }.buttonStyle(FlightTextButton())
                    mainButton
                    if !type.isAccessibilitySize { footer }
                }
                .frame(maxWidth: 370).padding(.horizontal, 22).padding(.top, 6).padding(.bottom, 16)
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.36), value: step)
            .animation(reduced ? nil : .easeInOut(duration: 0.25), value: offer)
        }
        .multilineTextAlignment(.center)
        .sheet(
            isPresented: $showingDetails,
            onDismiss: {
                defer { recheck = false }
                if recheck && offer && scene == .active { model.checkConnection() }
            }
        ) {
            FlightPage(title: "Setup details", id: "flight.details.done", close: { showingDetails = false }) {
                FlightSection {
                    info("What it is", "iphone", .sky,
                        "Apple’s Developer Disk Image adds the controls iOS Dive needs. Use it only if you’re authorized to use Apple’s developer tools.")
                    info("Where it comes from", "arrow.down", .mint,
                        "iOS Dive downloads 20.5 MB from doronz88’s DeveloperDiskImage mirror on GitHub, or its copy on jsDelivr, and checks every file against Xcode 27C47. It uses cellular only after you tap Download and install. The files stay here, because iOS can need them again after a restart. The download runs before the local VPN starts, so your own VPN stays on until then.")
                    info("What Apple receives", "lock.shield.fill", .lilac,
                        "For signing, iOS Dive sends device identifiers directly to Apple. Your screen and microphone stay private during setup.")
                }
                Button("Check again") {
                    recheck = true
                    showingDetails = false
                }
                .buttonStyle(FlightButton(.quiet)).accessibilityIdentifier("flight.recheck")
            }
            .presentationDetents(type.isAccessibilitySize ? [.large] : [.fraction(0.62), .large])
        }
    }

    @ViewBuilder private var footer: some View {
        if !note.isEmpty {
            Text(note).font(.footnote).foregroundStyle(FlightPalette.detail)
                .lineSpacing(2).padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func info(_ title: LocalizedStringKey, _ icon: String, _ hue: FlightHue, _ copy: LocalizedStringKey) -> some View {
        FlightRow(title: title, note: copy, icon: icon, hue: hue).padding(.vertical, 3)
    }
    @ViewBuilder private var mainButton: some View {
        if busy {
            if model.supportStep == .installing || model.phase == .stopping {
                Color.clear.frame(height: 60).accessibilityHidden(true)
            } else {
                button("Cancel", "stop", secondary: true) {
                    if device.pairing || device.busy {
                        device.stop()
                    } else if model.signingIn {
                        model.cancelSignIn()
                    } else {
                        model.stop()
                    }
                }
            }
        } else if let fault, fault.fix != .none {
            switch fault.fix {
            case .pair: button("Pair again", "repair", action: device.pair)
            case .appSettings: button("Open Settings", "settings.open", action: AppSettings.open)
            case .openVPN: button("Open LocalDevVPN", "route.open", action: openRoute)
            case .signIn: accounts
            case .prepare where model.supportStep == .offer:
                button("Try again", "prepare", action: model.prepareControls)
            default:
                if device.paired { button("Try again", "verify", action: check) }
                else { button("Pair this iPhone", "pair", action: device.pair) }
            }
        } else if repair {
            button("Pair again", "repair", action: device.pair)
        } else if !device.paired {
            button("Pair this iPhone", "pair", action: device.pair)
        } else if offer {
            button("Download and install", "prepare", action: model.prepareControls)
        } else if !verified {
            button("Check connection", "verify", action: check)
        } else if !model.signedIn {
            accounts
        } else {
            button("Finish setup", "finish", action: finish)
        }
    }
    /// The tap test doesn't start again by itself, so its message goes.
    private func openRoute() {
        LocalRoute.open()
        device.dismissFault()
    }
    /// One of them is enough. The others are a tap away.
    @ViewBuilder private var accounts: some View {
        switch model.brain {
        case .own: button("Add your own model", "connect", action: own)
        case .mix: button("Connect OpenRouter", "connect", action: router)
        case .skydive: button("Connect ChatGPT", "connect") { model.signIn() }
        case .agent: button("Pair your server", "connect", action: agent)
        }
        Menu {
            if model.brain != .own { Button("Your own model", systemImage: "network", action: own) }
            if model.brain != .mix { Button("OpenRouter", systemImage: "arrow.triangle.branch", action: router) }
            if model.brain != .skydive { Button("Skydive with ChatGPT", systemImage: "person.fill") { model.signIn(.skydive) } }
            if model.brain != .agent { Button("Cloud agent (MCP)", systemImage: "server.rack", action: agent) }
        } label: {
            Text("Use something else").font(.subheadline.weight(.medium)).foregroundStyle(FlightPalette.action)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .accessibilityIdentifier("flight.connect.other")
    }
    private func check() {
        device.repairSuggested = false
        device.dismissFault()
        model.checkConnection()
    }
    private func button(_ label: LocalizedStringKey, _ id: String, secondary: Bool = false, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 10) {
                Text(label).font(.headline)
                if !secondary { Image(systemName: "arrow.right").font(.callout.bold()).accessibilityHidden(true) }
            }
        }.buttonStyle(FlightButton(secondary ? .quiet : .primary))
            .accessibilityIdentifier("flight." + id)
    }
}

/// The whole of setup at a glance, so nobody wonders how much is left.
private struct SetupSteps: View {
    let step: Int
    let finished: Bool
    @Environment(\.dynamicTypeSize) private var type
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(["Pair", "Check", "Connect"].enumerated()), id: \.element) { index, name in
                let done = finished || index + 1 < step, now = !finished && index + 1 == step
                if index > 0 {
                    Capsule().fill(FlightPalette.ink.opacity(done || now ? 0.35 : 0.12)).frame(width: 16, height: 2)
                }
                HStack(spacing: 6) {
                    ZStack {
                        Circle().fill(now ? FlightPalette.ink : done ? FlightPalette.sea : FlightPalette.ink.opacity(0.09))
                        if done { Image(systemName: "checkmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(.white) }
                        else { Text("\(index + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(now ? .white : FlightPalette.detail) }
                    }
                    .frame(width: 22, height: 22)
                    if !type.isAccessibilitySize {
                        Text(L(name)).font(.footnote.weight(.semibold)).foregroundStyle(now ? FlightPalette.ink : FlightPalette.detail)
                            .fixedSize()
                    }
                }
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .ignore).accessibilityLabel(finished ? L("Setup complete") : L("Step %@ of 3", step))
    }
}

/// Keep a single native progress element. The track itself is decoration.
private struct SetupTrack: ProgressViewStyle {
    func makeBody(configuration: Configuration) -> some View {
        let fraction = configuration.fractionCompleted ?? 0
        Capsule().fill(FlightPalette.ink.opacity(0.09))
            .overlay(alignment: .leading) {
                GeometryReader { track in
                    Capsule().fill(
                        LinearGradient(
                            colors: [FlightPalette.action, Color(red: 0.09, green: 0.71, blue: 0.82)],
                            startPoint: .leading, endPoint: .trailing)
                    )
                    .frame(width: track.size.width * fraction)
                }
            }
            .frame(height: 7)
    }
}
