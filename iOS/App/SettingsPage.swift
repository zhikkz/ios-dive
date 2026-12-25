// Changed for iOS Dive. See NOTICE.
import AVFAudio
import SwiftUI
import UserNotifications

/// What to do once the page has closed. Setup needs the screen to itself.
enum SettingsStep { case signIn, pair, test, check, guide, forget }

enum ActionButton {
    static let steps = L("In iPhone Settings, open Action Button, swipe to Shortcut and choose iOS Dive, then Start a Call. Press it to start a call and again to end it. You can also say “Hey Siri, start iOS Dive.”")
}

/// How answers sound. Kept on this phone.
enum SpeechChoice {
    static let speaks = "flight.speaks", better = "flight.betterVoice", listens = "flight.listensWhileSpeaking"
    static var aloud: Bool { UserDefaults.standard.bool(forKey: speaks) }
    /// The microphone stays open while iOS Dive speaks.
    static var open: Bool { UserDefaults.standard.object(forKey: listens) as? Bool ?? true }
}

struct SettingsPage: View {
    let paired: Bool
    let signedIn: Bool
    let canSignIn: Bool
    let brain: Brain
    let use: (Brain) -> Void
    let connect: (RouterSetup, String?) -> String?
    let forget: (OwnServer) -> String?
    let pairServer: (AgentServer, Data) -> String?
    let go: (SettingsStep) -> Void
    let signOut: () -> Void
    let close: () -> Void
    @Environment(\.scenePhase) private var scene
    @State private var microphone = AVAudioApplication.shared.recordPermission
    @State private var alerts: UNAuthorizationStatus?
    @State private var choosing = false
    @State private var own = RouterSetup.own
    @State private var agents = AgentServer.saved
    /// iOS hasn't asked yet, or hasn't said.
    private var unknown: Bool { alerts == nil || alerts == .notDetermined }

    var body: some View {
        FlightPage(title: "Settings", close: close) {
            SettingsSummary(paired: paired, signedIn: signedIn, muted: microphone == .denied, brain: brain)
            FlightSection {
                Status(title: "This iPhone", icon: "iphone", hue: .sky, state: paired ? "Paired" : "Pair", good: paired,
                    id: "settings.pair") { go(.pair) }
                Button { choosing = true } label: {
                    FlightRow(title: "Your AI", note: "\(choice)", icon: "sparkles", hue: .lilac) { RowArrow() }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("settings.brain")
                if !brain.typed {
                    Status(title: LocalizedStringKey(brain.account), icon: "person.fill", hue: .mint, state: signedIn ? "Connected" : "Connect", good: signedIn,
                        id: "account") { go(canSignIn ? .signIn : paired ? .guide : .pair) }
                }
                Status(title: "Microphone", note: microphone == .undetermined ? "iOS asks when you start your first call" : nil,
                    icon: "mic.fill", hue: .rose, state: microphone == .granted ? "On" : microphone == .denied ? "Turn on" : nil,
                    good: microphone == .granted ? true : microphone == .denied ? false : nil, leaves: true, id: "settings.mic",
                    action: AppSettings.open)
                Status(title: "Notifications", note: "\(L("So %@ can ask you things while you use other apps", brain.name))",
                    icon: "bell.fill", hue: .lilac,
                    state: alerts == .authorized ? "On" : unknown ? nil : "Turn on",
                    good: alerts == .authorized ? true : unknown ? nil : false, leaves: true, id: "notifications",
                    action: AppSettings.notifications)
            }
            SettingsVoice()
            FlightSection {
                KeyboardChoice()
                DisclosureGroup { Text(ActionButton.steps) } label: {
                    FlightRow(title: "Action button", note: "Start a call with one press", icon: "button.programmable", hue: .sky)
                }
                .disclosureGroupStyle(FlightDisclosure()).accessibilityIdentifier("flight.action")
            }
            if paired {
                FlightSection(title: "Something not working?",
                    footer: LocalRoute.borrowed ? "Checks go through LocalDevVPN. No screen sharing or call."
                        : "Checks use a local VPN that may disconnect another VPN. No screen sharing or call.") {
                    Step(title: "Check connection", note: "See if this iPhone can be controlled", icon: "antenna.radiowaves.left.and.right",
                        hue: .sky, id: "check") { go(.check) }
                    Step(title: "Test one tap", note: "Watch iOS Dive tap a target", icon: "hand.tap.fill", hue: .lilac, id: "test") { go(.test) }
                    Step(title: "Pair again", note: "If iOS stopped accepting this pairing", icon: "link", hue: .mint, id: "settings.repair") { go(.pair) }
                    Step(title: "Setup guide", note: "Go through setup from the start", icon: "list.bullet", hue: .rose, id: "guide") { go(.guide) }
                    Outside(title: "Fix a problem", note: "Look up a code such as MD-31", icon: "wrench.and.screwdriver.fill", hue: .sky,
                        link: FlightFault.guide)
                }
            } else {
                FlightSection(title: "Something not working?") {
                    Step(title: "Setup guide", note: "Go through setup from the start", icon: "list.bullet", hue: .rose, id: "guide") { go(.guide) }
                    Outside(title: "Fix a problem", note: "Look up a code such as MD-31", icon: "wrench.and.screwdriver.fill", hue: .sky,
                        link: FlightFault.guide)
                }
            }
            SettingsPrivacy(paired: paired, signedIn: signedIn, brain: brain, forget: { go(.forget) }, signOut: { signOut(); own = .own; agents = .saved })
            FlightSection(title: "About") {
                Outside(title: "GitHub", note: "zhikkz/ios-dive", icon: "chevron.left.forwardslash.chevron.right", hue: .sky,
                    link: URL(string: "https://github.com/zhikkz/ios-dive")!)
                Outside(title: "Mobile Dive", note: "The open-source app this one is based on", icon: "arrow.triangle.branch", hue: .lilac,
                    link: URL(string: "https://github.com/PallavAg/mobile-dive")!)
            }
            Text("iOS Dive \(Bundle.main.version)").font(.footnote).foregroundStyle(FlightPalette.detail)
                .frame(maxWidth: .infinity).textSelection(.enabled)
        }
        .sheet(isPresented: $choosing, onDismiss: { own = .own; agents = .saved }) {
            YourAIPage(brain: brain, use: use, connect: connect, forget: forget, pairServer: pairServer) { choosing = false }
        }
        .task(id: scene) {
            guard scene == .active else { return }
            microphone = AVAudioApplication.shared.recordPermission
            alerts = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        }
    }
}

extension SettingsPage {
    private var choice: String {
        switch brain {
        case .own: own.map { $0.hands.name + " · " + $0.server.host } ?? L("Add your own model")
        case .skydive: L("Skydive by OpenAI")
        case .agent: agents.map { L("Cloud agent through %@", $0.host) } ?? L("Pair your server")
        }
    }
}

/// The one answer most people open this page for.
private struct SettingsSummary: View {
    let paired: Bool
    let signedIn: Bool
    let muted: Bool
    let brain: Brain
    private var words: (title: LocalizedStringKey, note: LocalizedStringKey) {
        if brain == .agent {
            if !paired { return ("Set up this iPhone", "Pair it on Wi-Fi, then pair your server.") }
            if !signedIn { return ("Almost ready", "Pair your server under Your AI.") }
            if muted { return ("The microphone is off", "iOS only shares the screen together with it. What it hears stays on this iPhone.") }
            return ("Ready to go", "Start a session, and agents you allow can use this iPhone.")
        }
        if !paired { return ("Set up this iPhone", brain == .own ? "Pair it on Wi-Fi, then add your own model." : "\(L("Pair it on Wi-Fi, then connect %@.", brain.account))") }
        if !signedIn { return ("Almost ready", brain == .own ? "Add your own model under Your AI to start talking." : "\(L("Connect %@ to start talking.", brain.account))") }
        if muted { return ("\(L("%@ can’t hear you", brain.name))", "Turn on the microphone to start talking.") }
        return ("Ready to go", "Start a call and say what you need.")
    }
    var body: some View {
        HStack(spacing: 16) {
            FlightCloud(symbol: paired && signedIn && !muted ? "checkmark" : nil, paused: true).frame(width: 74, height: 74)
            VStack(alignment: .leading, spacing: 3) {
                Text(words.title).font(.title2.weight(.bold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                Text(words.note).font(.subheadline).foregroundStyle(FlightPalette.detail)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 6).padding(.top, 4)
    }
}

/// Something that is either in order or one tap from it.
private struct Status: View {
    let title: LocalizedStringKey
    var note: LocalizedStringKey?
    let icon: String
    let hue: FlightHue
    let state: LocalizedStringKey?
    /// Nil while there is nothing to say yet.
    let good: Bool?
    var leaves = false
    let id: String
    let action: () -> Void

    private var row: some View {
        FlightRow(title: title, note: good == true ? nil : note, icon: icon, hue: hue) {
            if let state {
                HStack(spacing: 6) {
                    if good == true { Image(systemName: "checkmark.circle.fill").accessibilityHidden(true) }
                    Text(state)
                    if good == false { RowArrow(leaves: leaves) }
                }
                .font(.subheadline.weight(.medium)).foregroundStyle(good == true ? FlightPalette.sea : FlightPalette.action)
            }
        }
    }
    var body: some View {
        if good == false {
            Button(action: action) { row }.buttonStyle(RowButton()).accessibilityIdentifier("flight." + id)
        } else {
            row.accessibilityElement(children: .combine)
        }
    }
}

private struct KeyboardChoice: View {
    @AppStorage(TypingLayout.preference) private var selected = TypingLayout.usual
    @State private var choosing = false
    @State private var query = ""

    var body: some View {
        Button { choosing = true } label: {
            FlightRow(title: "Keyboard", note: LocalizedStringKey(TypingLayout.selected(selected).name),
                      icon: "keyboard", hue: .sky) { RowArrow() }
        }
        .buttonStyle(RowButton()).accessibilityIdentifier("flight.keyboard")
        .sheet(isPresented: $choosing, onDismiss: { query = "" }) {
            NavigationStack {
                List {
                    Section {
                        choice(.pinyin)
                        choice(.screen)
                    } footer: {
                        Text("Chinese pastes the text, which replaces what you copied. iOS may ask you first. On-screen keyboard taps the keys you see.")
                    }
                    Section("Match your iPhone’s keyboard") {
                        ForEach(TypingLayout.layouts.filter {
                            query.isEmpty || $0.name.localizedStandardContains(query) || L($0.name).localizedStandardContains(query) || $0.id.hasPrefix(query.lowercased())
                        }) { choice($0) }
                    }
                }
                .navigationTitle("Keyboard")
                .searchable(text: $query, prompt: "Find a layout")
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { choosing = false } } }
            }
        }
    }

    private func choice(_ layout: TypingLayout) -> some View {
        Button {
            selected = layout.id
            choosing = false
        } label: {
            HStack {
                Text(verbatim: L(layout.name)).foregroundStyle(.primary)
                Spacer()
                if layout.id == selected { Image(systemName: "checkmark") }
            }
        }
        .accessibilityAddTraits(layout.id == selected ? .isSelected : [])
    }
}

private struct SettingsVoice: View {
    @AppStorage(SpeechChoice.speaks) private var speaks = false
    @AppStorage(SpeechChoice.listens) private var listens = true
    var body: some View {
        FlightSection(title: "Voice") {
            SpeakSwitch()
            if speaks {
                Switch(title: "Listen while speaking", note: "Talk over the answers any time", icon: "ear.fill", hue: .rose, on: $listens)
            }
        }
    }
}

/// Turning it on gets the voice ready. Nobody has to decide about that.
struct SpeakSwitch: View {
    @AppStorage(SpeechChoice.speaks) private var speaks = false
    private let voice = BetterVoice.shared
    var body: some View {
        Switch(title: "Speak replies", note: speaks ? LocalizedStringKey(voice.note) : "Hear the answers",
            icon: speaks ? "speaker.wave.2.fill" : "speaker.slash.fill", hue: .mint, on: $speaks)
            .monospacedDigit()
            .accessibilityIdentifier("flight.speak")
            // The better voice speaks no Chinese, so it isn't worth a download then.
            .task(id: speaks) { if speaks, !HomeLanguage.chinese { voice.get() } }
    }
}

struct Switch: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let icon: String
    let hue: FlightHue
    @Binding var on: Bool
    var body: some View {
        FlightRow(title: title, note: note, icon: icon, hue: hue) {
            Toggle(title, isOn: $on).labelsHidden().tint(FlightPalette.sea)
        }
    }
}

private struct Step: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let icon: String
    let hue: FlightHue
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            FlightRow(title: title, note: note, icon: icon, hue: hue) { RowArrow() }
        }
        .buttonStyle(RowButton()).accessibilityIdentifier("flight." + id)
    }
}

private struct Outside: View {
    let title: LocalizedStringKey
    var note: LocalizedStringKey?
    let icon: String
    let hue: FlightHue
    let link: URL
    var body: some View {
        Link(destination: link) {
            FlightRow(title: title, note: note, icon: icon, hue: hue) { RowArrow(leaves: true) }
        }
        .buttonStyle(RowButton())
    }
}

private struct SettingsPrivacy: View {
    let paired: Bool
    let signedIn: Bool
    let brain: Brain
    let forget: () -> Void
    let signOut: () -> Void
    @State private var leaving = false
    @State private var removing = false
    private var several: Bool { RouterSetup.known.count > 1 }
    var body: some View {
        FlightSection(title: "Account and privacy",
            footer: brain == .agent ? "Your screen goes through your server to the agents you allow. What the microphone hears stays on this iPhone."
                : brain == .own ? (RouterSetup.own?.ears == nil ? "Your screen goes to the address you entered. Your voice stays on this iPhone." : "Your screen and your voice go to the address you entered.")
                : "Calls use your ChatGPT allowance. iOS Dive is an independent app. Its experimental sign-in may appear as Codex.") {
            Outside(title: "Privacy", note: "What is shared, and with whom", icon: "hand.raised.fill", hue: .lilac,
                link: URL(string: "https://github.com/zhikkz/ios-dive/blob/HEAD/Docs/\(HomeLanguage.shown ? "zh-Hans/" : "")Privacy.md")!)
            if signedIn {
                Button { leaving = true } label: {
                    FlightRow(title: "\(brain == .agent ? L("Unpair from your server") : brain == .own ? L(several ? "Remove all addresses and keys" : "Remove address and key") : L("Sign out of %@", brain.account))", icon: "rectangle.portrait.and.arrow.right", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.logout")
                .confirmationDialog(Text(brain == .agent ? "Unpair from your server?" : brain == .own ? (several ? "Remove the addresses and keys of all your servers?" : "Remove your model’s address and key?") : "Sign out of iOS Dive?"), isPresented: $leaving, titleVisibility: .visible) {
                    Button(brain.typed ? "Remove" : "Sign out", role: .destructive, action: signOut)
                }
            }
            if paired {
                Button { removing = true } label: {
                    FlightRow(title: "Remove pairing", icon: "trash.fill", hue: .rose)
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("flight.forget")
                .confirmationDialog(Text(LocalRoute.borrowed ? "Remove the pairing?" : "Remove the pairing and local VPN?"), isPresented: $removing, titleVisibility: .visible) {
                    Button("Remove pairing", role: .destructive, action: forget)
                } message: {
                    Text("iOS Dive can’t control this iPhone until you pair again.")
                }
            }
        }
    }
}

private extension Bundle {
    var version: String {
        let read = { (key: String) in self.object(forInfoDictionaryKey: key) as? String ?? "" }
        return "\(read("CFBundleShortVersionString")) (\(read("CFBundleVersion")))"
    }
}
