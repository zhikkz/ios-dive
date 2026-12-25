// Changed for iOS Dive. See NOTICE.
import SwiftUI

struct Suggestion: Identifiable {
    let words: String
    let icon: String
    let hue: FlightHue
    var id: String { words }
    static let all = [
        Suggestion(words: L("Play a cooking video on YouTube"), icon: "play.fill", hue: .rose),
        Suggestion(words: L("Text Sam that I’m ten minutes late"), icon: "message.fill", hue: .mint),
        Suggestion(words: L("Find a coffee shop open near me"), icon: "map.fill", hue: .sky),
        Suggestion(words: L("Multiply 47 by 29 in Calculator"), icon: "plus.forwardslash.minus", hue: .lilac),
    ]
}

struct HelpPage: View {
    let close: () -> Void
    var body: some View {
        FlightPage(title: "How it works", close: close) {
            FlightSection(title: "A call in three steps") {
                HelpStep(number: 1, title: "Start", words: "Tap the start button, turn on the microphone and share your entire screen.")
                HelpStep(number: 2, title: "Talk", words: "When the Home Screen appears, say what you want. iOS Dive opens apps, taps and types while you watch.")
                HelpStep(number: 3, title: "Answer or stop", words: "If it asks you something, speak, reply to its notification or come back here. To end the call, tap the sharing indicator at the top of the screen or the stop button. It also ends after 2 minutes without a request.")
            }
            FlightSection(title: "Try saying") {
                ForEach(Suggestion.all) { idea in
                    FlightRow(title: "“\(idea.words)”", icon: idea.icon, hue: idea.hue)
                }
            }
            FlightSection(title: "Good to know") {
                HelpTopic(title: "Action button", icon: "button.programmable", hue: .mint, words: "\(ActionButton.steps)")
                HelpTopic(title: "What is shared", icon: "eye.fill", hue: .lilac,
                    words: "Your entire screen during a call, including app switches and notifications. It goes to the AI you chose. With your own model, your voice stays on this iPhone and only the words are sent, unless you picked a speech model on your server. With Skydive, the sound is sent too. The AI can control this iPhone until the call ends, so keep sensitive information offscreen.")
                HelpTopic(title: "Pairing", icon: "link", hue: .sky,
                    words: "On trusted Wi-Fi, tap Pair this iPhone and allow Local Network. In Settings → Privacy & Security → Developer Mode, select iOS Dive. If Developer Mode isn’t listed, wait 10 seconds while iOS Dive is pairing and reopen Settings. If you need to turn it on, restart, confirm after unlocking and pair again.")
                HelpTopic(title: "The download", icon: "arrow.down", hue: .mint,
                    words: "If iOS needs Apple’s control files, iOS Dive downloads 20.5 MB and installs them. It uses cellular only if you agree. Keep the app open until it finishes. The files stay on this iPhone, because iOS can need them again after a restart. Unless your iPhone is set to Chinese, Speak replies also gets its voice once, 28 MB.")
                HelpTopic(title: "Choosing an AI", icon: "sparkles", hue: .rose,
                    words: "We recommend your own model: enter the address of a server and its key if it has one, then pick from its models. It can be OpenRouter, another service or a computer on your own network. One model sees and taps, and another one can listen if you like. Skydive with ChatGPT works too. For Skydive, Safari may show Codex, because this independent app uses an experimental sign-in. Change it any time under Settings, Your AI.")
                HelpTopic(title: "Your own VPN", icon: "lock.shield.fill", hue: .lilac,
                    words: LocalRoute.borrowed
                        ? "This copy has no VPN of its own, so keep LocalDevVPN connected during a call. iOS runs one VPN at a time. To keep yours on instead, let it return 10.7.0.1 to this iPhone. Clash, sing-box and Surge support this. Fix a problem has the setting."
                        : "iOS runs one VPN at a time, so iOS Dive Local replaces yours during a call. Reconnect yours afterward if needed. If your VPN app can return 10.7.0.1 to this iPhone, iOS Dive uses it instead and leaves it connected. Clash, sing-box and Surge support this. Fix a problem has the setting.")
                HelpTopic(title: "Cellular data", icon: "cellularbars", hue: .sky,
                    words: "iOS opens controls on Wi-Fi or in Airplane Mode, not on cellular alone. When asked, turn on Airplane Mode for a moment, then turn it off again. The call keeps working on cellular. Setup works the same way. Only pairing needs Wi-Fi, and another phone’s hotspot counts.")
            }
            FlightSection(footer: "Every problem shows a code such as MD-31. Tap Details for steps and a report you can share.") {
                Link(destination: FlightFault.guide) {
                    FlightRow(title: "Fix a problem", note: "Open the troubleshooting guide", icon: "wrench.and.screwdriver.fill", hue: .mint) {
                        RowArrow(leaves: true)
                    }
                }
                .buttonStyle(RowButton())
            }
        }
    }
}

private struct HelpStep: View {
    let number: Int
    let title: LocalizedStringKey
    let words: LocalizedStringKey
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)").font(.subheadline.weight(.bold).monospacedDigit()).foregroundStyle(.white)
                .frame(width: 34, height: 34).background(FlightPalette.ink, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.body.weight(.semibold))
                Text(words).font(.subheadline).foregroundStyle(FlightPalette.detail).lineSpacing(2)
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 15).padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

private struct HelpTopic: View {
    let title: LocalizedStringKey
    let icon: String
    let hue: FlightHue
    let words: LocalizedStringKey
    var body: some View {
        DisclosureGroup { Text(words) } label: { FlightRow(title: title, icon: icon, hue: hue) }
            .disclosureGroupStyle(FlightDisclosure())
    }
}
