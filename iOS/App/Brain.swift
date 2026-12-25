// Changed for iOS Dive. See NOTICE.
import Foundation

/// Who runs the phone.
enum Brain: String, CaseIterable, Sendable {
    /// `own` is any mix of models at an address its owner enters, online or on the
    /// home network. Skydive is one OpenAI model that listens, watches and acts.
    /// `agent` is whatever connects to the owner's own MCP server, and works
    /// without their voice.
    case own, skydive, agent
    private static let slot = "brain"
    static var chosen: Self {
        get { UserDefaults.standard.string(forKey: slot).flatMap(Self.init) ?? .own }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: slot) }
    }
    /// Nobody has chosen yet, so it is our recommendation.
    static var open: Bool { UserDefaults.standard.string(forKey: slot) == nil }
    /// Models on OpenRouter were a choice of their own in earlier versions.
    static var former: Bool { UserDefaults.standard.string(forKey: slot) == "mix" }
    /// Listening and acting are two parts, and the app runs the loop between them.
    var routed: Bool { self != .skydive }
    /// Its owner types an address instead of signing in somewhere.
    var typed: Bool { self == .own || self == .agent }
    /// What the app calls it in a sentence or on a button.
    var name: String { routed ? "iOS Dive" : "Skydive" }
    var account: String {
        switch self {
        case .own: L("your own model")
        case .skydive: "ChatGPT"
        case .agent: L("your agent server")
        }
    }
    /// Who a failure is about.
    var service: String { self == .skydive ? "Skydive" : account }
}
