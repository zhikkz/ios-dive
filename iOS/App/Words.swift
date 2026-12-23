import Foundation

/// The words in the app. English is the key as well as the text, so one that
/// isn't translated yet still reads well. `%@` takes a value. `%1$@` and `%2$@`
/// name them where another language puts them in another order.
func L(_ text: String, _ values: Any...) -> String {
    let found = Bundle.main.localizedString(forKey: text, value: text, table: nil)
    guard !values.isEmpty else { return found }
    var result = "", rest = found[...], next = 0
    while let mark = rest.firstIndex(of: "%") {
        result += rest[..<mark]
        rest = rest[rest.index(after: mark)...]
        var index = next, tail = rest
        let digits = tail.prefix { $0.isASCII && $0.isNumber }
        if let place = Int(digits), tail.dropFirst(digits.count).first == "$" {
            index = place - 1
            tail = tail.dropFirst(digits.count + 1)
        }
        guard tail.first == "@", values.indices.contains(index) else { result += "%"; continue }
        result += "\(values[index])"
        rest = tail.dropFirst()
        next = index + 1
    }
    return result + rest
}

/// What the owner most likely speaks and reads.
enum HomeLanguage {
    static var first: String { Locale.preferredLanguages.first ?? "en-US" }
    static var chinese: Bool { first.hasPrefix("zh") || first.hasPrefix("yue") }
    /// Whether the app itself is in Chinese right now, for links to pages in both.
    static var shown: Bool { Bundle.main.preferredLocalizations.first?.hasPrefix("zh") == true }
}
