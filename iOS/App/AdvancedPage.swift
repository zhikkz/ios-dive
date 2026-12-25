// Changed for iOS Dive. See NOTICE.
import SwiftUI

/// The settings sent with a request. Everything left alone stays the way we
/// tested it.
struct AdvancedPage: View {
    @Binding var setup: RouterSetup
    @State private var language: LocalizedStringKey?

    var body: some View {
        ChoicePage(title: "Advanced") {
            FlightSection(title: "Settings", inset: 18) {
                Option(title: "Thinking", choice: $setup.tuning.thinking, choices: [(.off, "Off")] + [
                    (.minimal, "Minimal"), (.low, "Low"), (.medium, "Medium"), (.high, "High")])
                Option(title: "Picture size", choice: $setup.tuning.side, choices: [(768, "Small"), (1024, "Medium"), (1536, "Large")])
                Option(title: "Tap positions", choice: $setup.tuning.pixels, choices: [(true, "Pixels"), (false, "Thousandths")])
                Option(title: "Temperature", choice: $setup.tuning.temperature, choices: [0, 0.3, 0.7, 1].map { ($0, $0.formatted()) })
            }
            FlightSection(title: "Listening", footer: listening, inset: 18) {
                Option(title: "Spoken language", choice: $setup.language, choices: [("zh", "Chinese"), ("en", "English")])
            }
            FlightSection(title: "Timing") {
                Switch(title: "Start before I finish", note: "Opens apps as you name them", icon: "bolt.fill", hue: .lilac, on: $setup.eager)
                Switch(title: "Instant commands", note: "Such as “Open Maps” or “打开地图”", icon: "forward.fill", hue: .sky, on: $setup.instant)
            }
            FlightSection(title: "Extra instructions") {
                Words(text: $setup.tuning.words.words, prompt: L("Always use metric units."), id: "ai.words")
            }
            FlightSection(title: "Request JSON", footer: trouble) {
                Words(text: $setup.tuning.json.words, prompt: #"{"top_p": 0.9}"#, code: true, id: "ai.json")
            }
            if setup.changes > 0 {
                Button("Reset settings") {
                    withAnimation { setup.tuning = .init(); setup.eager = true; setup.instant = true; setup.language = nil }
                }
                .buttonStyle(FlightButton(.quiet)).accessibilityIdentifier("ai.reset")
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: setup.language) { _, next in
            guard !setup.streams else { return }
            language = "iOS is getting this language…"
            Task {
                do { try await PhoneSpeech.ready(next); language = nil } catch { language = "iOS couldn’t get this language. Check your connection and pick it again." }
            }
        }
    }
    /// This iPhone needs a download for a language, a live speech model doesn't.
    private var listening: LocalizedStringKey {
        setup.streams ? "Choose one if short words are often misheard. Automatic also understands two languages at once."
            : language ?? "Automatic is the language of your iPhone."
    }
    private var trouble: LocalizedStringKey? {
        let json = setup.tuning.json?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return json.isEmpty || RouterTuning.object(json) != nil ? nil : "Not valid JSON yet, so it’s left out."
    }
}

private extension Optional where Wrapped == String {
    /// A text field needs words, and none of them means nothing was set.
    var words: String {
        get { self ?? "" }
        set { self = newValue.isEmpty ? nil : newValue }
    }
}

/// A setting that is ours until its owner picks another.
private struct Option<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var choice: Value?
    let choices: [(value: Value, name: String)]
    var body: some View {
        HStack {
            Text(title).font(.body.weight(.medium)).frame(maxWidth: .infinity, alignment: .leading).accessibilityHidden(true)
            Picker(title, selection: $choice) {
                Text("Automatic").tag(Value?.none)
                ForEach(choices, id: \.value) { Text(L($0.name)).tag(Value?.some($0.value)) }
            }
            .labelsHidden().pickerStyle(.menu).tint(choice == nil ? FlightPalette.detail : FlightPalette.action)
        }
        .padding(.leading, 18).padding(.trailing, 8).frame(minHeight: 54)
    }
}

private struct Words: View {
    @Binding var text: String
    let prompt: String
    var code = false
    let id: String
    var body: some View {
        TextField(prompt, text: $text, axis: .vertical).lineLimit(2...8)
            .font(code ? .callout.monospaced() : .body)
            .textInputAutocapitalization(code ? .never : .sentences).autocorrectionDisabled(code)
            .keyboardType(code ? .asciiCapable : .default)
            .padding(.horizontal, 18).padding(.vertical, 14).accessibilityIdentifier(id)
    }
}
