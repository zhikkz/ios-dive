// Changed for iOS Dive. See NOTICE.
import Foundation

/// iOS interprets physical key positions using the active hardware layout.
/// Only the owner selects a layout. Commands always carry text, never HID usages.
struct TypingLayout: Decodable, Identifiable, Sendable {
    let id: String
    let name: String
    let keys: [String: [UInt16]]

    static let preference = "flight.keyboardLayout"
    static let defaultID = "en-t-k0-osx"
    static let screen = Self(id: "screen", name: "On-screen keyboard", keys: [:])
    /// While a Chinese keyboard is active, letters only become suggestions. Digits
    /// arrive as they are, and everything else is pasted.
    static let pinyin = Self(id: "zh-pinyin", name: "Chinese", keys: Dictionary(uniqueKeysWithValues: zip("1234567890".map(String.init), (0x1E...0x27).map { [UInt16($0)] })))
    /// What a phone set to this language most likely types with.
    static var usual: String { HomeLanguage.chinese ? pinyin.id : defaultID }
    static let layouts: [Self] = {
        guard let file = Bundle.main.url(forResource: "KeyboardLayouts", withExtension: "json"),
              let data = try? Data(contentsOf: file),
              let maps = try? JSONDecoder().decode([Self].self, from: data) else { return [] }
        return maps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    static func selected(_ id: String) -> Self {
        id == pinyin.id ? pinyin : layouts.first { $0.id == id } ?? screen
    }
    static var current: Self {
        selected(UserDefaults.standard.string(forKey: preference) ?? usual)
    }

    /// Keep a dead key and its base letter together. Never type a partial match.
    func strokes(for text: String) -> [UInt16]? {
        var result = [UInt16]()
        for scalar in text.precomposedStringWithCanonicalMapping.unicodeScalars {
            guard let sequence = keys[String(scalar)] else { return nil }
            result += sequence
        }
        return result.isEmpty ? nil : result
    }

    /// The key that pastes together with Command. iOS looks for V on the layout in
    /// use, or where it is on a US keyboard if the layout has none, such as Russian.
    var pasteKey: UInt16 {
        guard id != "en-t-k0-osx-dvorak-qwerty", let key = strokes(for: "v"), key.count == 1, key[0] < 0x100 else { return 0x19 }
        return key[0]
    }
    /// How Skydive enters text, which sends several steps at once.
    var batches: String {
        if id == Self.screen.id { return instructions }
        return "Then enter text with computer.text" + (id == Self.pinyin.id ? ". It is pasted, so wait for the new screen before you send Return. "
            : ", and send Return in the same batch when it only submits a search and the keyboard has every character. ") + instructions
    }

    /// Goes into the prompt, so it stays short.
    var instructions: String {
        if id == Self.screen.id {
            return "To type, tap the keys and suggestions of the keyboard on screen. If none shows, ask the owner to open it."
        }
        let how = id == Self.pinyin.id ? "A Chinese keyboard is active, so text is pasted."
            : id == Self.defaultID ? "Text it can't type, such as Chinese or emoji, is pasted."
            : "Text is typed on a \(name) keyboard, and what that doesn't have is pasted."
        return how + " The phone may then ask whether to allow it: tap Allow Paste (允许粘贴), then check that the text is there before you send it. If text can't be entered, tap its keys on the keyboard on screen."
    }
    /// Why a text wasn't entered. Nothing is, unless all of it can be.
    func refusal(_ text: String) -> String {
        if id == Self.screen.id { return "Nothing was typed. Tap the keys on screen." }
        return text.utf8.count > 4000 ? "Nothing was typed. The text is too long, so send it in parts." : "This text can't be typed."
    }
}
