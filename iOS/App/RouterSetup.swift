// Changed for iOS Dive. See NOTICE.
import Foundation

/// A model that looks at the screen and picks the steps.
struct RouterModel: Codable, Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var maker: String
    /// Claude and GPT count in pixels of the picture, others in thousandths.
    var pixels: Bool
    /// GPT sends one step at a time, so its tap can carry the next ones along.
    var chains: Bool?
    /// OpenRouter's `reasoning` setting as JSON. Thinking first costs time on every step.
    var reasoning: String?
    /// More request settings as JSON, such as a faster service tier.
    var extra: String?
    /// Our own test, if it took part: seconds to choose a step, requests done
    /// right out of `trials`, and what ten requests cost in US cents.
    var pace: Double?
    var passed: Int?
    var cents: Double?

    /// One the owner named that isn't in OpenRouter's list.
    static func named(_ id: String) -> Self {
        let parts = id.split(separator: "/", maxSplits: 1).map(String.init)
        return Self(id: id, name: parts.last ?? id, maker: parts.count > 1 ? parts[0].capitalized : "OpenRouter",
                    pixels: counted(id), chains: id.hasPrefix("openai/") ? true : nil)
    }
    static func counted(_ id: String) -> Bool { ["anthropic/", "openai/"].contains { id.hasPrefix($0) } }
}

/// The owner's own request settings, on top of whichever model is chosen.
/// Nil keeps ours.
struct RouterTuning: Codable, Equatable, Sendable {
    enum Thinking: String, Codable, CaseIterable, Identifiable, Sendable {
        case off, minimal, low, medium, high
        var id: String { rawValue }
    }
    var thinking: Thinking?
    /// The longest side of the picture. Bigger is easier to read and slower.
    var side: Int?
    /// Whether taps count in pixels of the picture or in thousandths of it.
    var pixels: Bool?
    var temperature: Double?
    /// Added to the instructions, and JSON added to every request.
    var words: String?
    var json: String?

    /// The phone's keyboard likes to write curly quotes.
    static func object(_ json: String?) -> [String: Any]? {
        guard let json else { return nil }
        let plain = json.replacingOccurrences(of: "[\u{201C}\u{201D}]", with: "\"", options: .regularExpression)
        return try? JSONSerialization.jsonObject(with: Data(plain.utf8)) as? [String: Any]
    }
    var changes: Int {
        [thinking != nil, side != nil, pixels != nil, temperature != nil, words?.isEmpty == false, Self.object(json)?.isEmpty == false].count { $0 }
    }
}

/// A server its owner chose, which of its models act and listen, and how eager
/// both are.
struct RouterSetup: Codable, Equatable, Sendable {
    /// These hear every word as it is spoken, over a line of their own. Only
    /// OpenRouter has them. The first also says how likely it is that the owner
    /// has finished.
    static let live = ["elevenlabs/scribe-v3-live", "elevenlabs/scribe-v2-realtime"]
    /// A speech model's name without its maker.
    static func title(_ ears: String) -> String {
        guard let place = live.firstIndex(of: ears) else { return ears.split(separator: "/").last.map(String.init) ?? ears }
        return ["Scribe v3 Live", "Scribe v2 Realtime"][place]
    }
    /// Sees and taps.
    var hands: RouterModel
    var server: OwnServer
    /// The model on this server that turns speech into words. Nil is the recognizer
    /// of this iPhone, and then no sound is sent anywhere.
    var ears: String?
    /// It does so while the owner is still talking.
    var streams: Bool { server.market && ears.map(Self.live.contains) == true }
    /// Think as soon as the owner seems to have finished, and open a named app
    /// while they are still talking.
    var eager = true
    /// Do "Open Maps" or "Go home" without a model.
    var instant = true
    /// Optional, so a setup saved by an earlier build still opens.
    private var tuned: RouterTuning?
    var tuning: RouterTuning {
        get { tuned ?? RouterTuning() }
        set { tuned = newValue == RouterTuning() ? nil : newValue }
    }
    /// The language its owner speaks, such as "zh". Nil lets the recognizer tell,
    /// which also takes two languages in one sentence.
    var language: String?
    init(hands: RouterModel, server: OwnServer) { self.hands = hands; self.server = server }

    private enum CodingKeys: String, CodingKey { case hands, server, ears = "hears", eager, instant, tuned, language, former = "ears" }
    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        hands = try box.decode(RouterModel.self, forKey: .hands)
        // An earlier version left the server out for OpenRouter. With one, it
        // named a speech service all the same, and never used it.
        let given = try box.decodeIfPresent(OwnServer.self, forKey: .server)
        server = given ?? .openRouter
        ears = try box.decodeIfPresent(String.self, forKey: given == nil ? .former : .ears)
        eager = try box.decodeIfPresent(Bool.self, forKey: .eager) ?? true
        instant = try box.decodeIfPresent(Bool.self, forKey: .instant) ?? true
        tuned = try box.decodeIfPresent(RouterTuning.self, forKey: .tuned)
        language = try box.decodeIfPresent(String.self, forKey: .language)
    }
    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(hands, forKey: .hands)
        try box.encode(server, forKey: .server)
        try box.encodeIfPresent(ears, forKey: .ears)
        try box.encode(eager, forKey: .eager)
        try box.encode(instant, forKey: .instant)
        try box.encodeIfPresent(tuned, forKey: .tuned)
        try box.encodeIfPresent(language, forKey: .language)
    }
    /// The same settings at another address, such as a computer with a new number.
    /// The model is chosen again, and `ears` are what that server can listen with.
    func moved(to server: OwnServer, hearing ears: [String]) -> Self? {
        // What was set for OpenRouter means nothing elsewhere, nor the other way round.
        guard server.market == self.server.market else { return nil }
        var next = self
        next.server = server
        next.hands = .own("", at: server)
        next.tuning.pixels = nil
        if let ear = next.ears, !ears.contains(ear) { next.ears = nil }
        return next
    }
    /// The same settings for another model. How its taps count is its own.
    func with(_ hands: RouterModel) -> Self {
        var next = self
        if hands.id != self.hands.id { next.tuning.pixels = nil }
        next.hands = hands
        return next
    }
    /// How many of the settings under Advanced its owner has changed.
    var changes: Int { tuning.changes + (eager ? 0 : 1) + (instant ? 0 : 1) + (language == nil ? 0 : 1) }

    /// Everything in a request but its words, picture and tools.
    func options(for hands: RouterModel) -> [String: Any] {
        guard server.market else { return plain(for: hands) }
        var body: [String: Any] = [
            "model": hands.id, "stream": true, "temperature": tuning.temperature ?? 0, "max_tokens": 1200, "tool_choice": "auto",
            "provider": ["sort": "latency", "data_collection": "deny"], "usage": ["include": true],
        ]
        func add(_ json: String?) {
            for (key, value) in RouterTuning.object(json) ?? [:] where !["messages", "tools", "stream"].contains(key) {
                // Naming a provider shouldn't lose the rest of our rules for them.
                if key == "provider", let old = body[key] as? [String: Any], let new = value as? [String: Any] { body[key] = old.merging(new) { $1 } } else { body[key] = value }
            }
        }
        add(hands.extra)
        body["reasoning"] = RouterTuning.object(hands.reasoning)
        if let thinking = tuning.thinking {
            body["reasoning"] = ["effort": thinking == .off ? "none" : thinking.rawValue]
            // Thoughts count toward the length of an answer.
            if [.medium, .high].contains(thinking) { body["max_tokens"] = 8000 }
        }
        add(tuning.json)
        return body
    }
    /// Only what every server knows. An owner can add the rest as JSON.
    private func plain(for hands: RouterModel) -> [String: Any] {
        var body: [String: Any] = ["model": hands.id, "stream": true]
        if let temperature = tuning.temperature { body["temperature"] = temperature } else if !server.without.contains(.temperature) { body["temperature"] = 0 }
        if !server.without.contains(.choice) { body["tool_choice"] = "auto" }
        // A model that thinks without being asked needs room for it.
        var length = 2048
        if let thinking = tuning.thinking {
            body["reasoning_effort"] = thinking == .off ? "none" : thinking.rawValue
            if [.medium, .high].contains(thinking) { length = 8000 }
        }
        body[server.without.contains(.length) ? "max_completion_tokens" : "max_tokens"] = length
        for (key, value) in RouterTuning.object(tuning.json) ?? [:] where !["messages", "tools", "stream"].contains(key) { body[key] = value }
        return body
    }

    // MARK: Kept on this phone

    private static let slot = "own-setups", single = "own-setup", market = "router-setup"
    /// Every server its owner entered. The first one is in use.
    @MainActor static var known: [Self] {
        get {
            func read<Kept: Decodable>(_ slot: String) -> Kept? { UserDefaults.standard.data(forKey: slot).flatMap { try? JSONDecoder().decode(Kept.self, from: $0) } }
            let list: [Self] = read(slot) ?? (read(single) as Self?).map { [$0] } ?? []
            return list.map { setup in
                // Tested models keep the settings this version of the app ships.
                guard setup.server.market, let known = RouterModel.tested.first(where: { $0.id == setup.hands.id }) else { return setup }
                var setup = setup, hands = known
                hands.pixels = setup.hands.pixels
                setup.hands = hands
                return setup
            }
        }
        set {
            UserDefaults.standard.set(newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue), forKey: slot)
            UserDefaults.standard.removeObject(forKey: single)
        }
    }
    /// The one in use. Another address goes in front of those before it.
    @MainActor static var own: Self? {
        get { known.first }
        set { if let newValue { known = [newValue] + known.filter { $0.server.base != newValue.server.base } } else { known = [] } }
    }
    /// What an earlier version kept for OpenRouter, apart from the owner's own server.
    @MainActor static func former() -> Self {
        UserDefaults.standard.data(forKey: market).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } ?? {
            var setup = Self(hands: RouterModel.tested[1], server: .openRouter)
            setup.ears = live[0]
            return setup
        }()
    }
    /// Puts that next to the others, in front if it was the one in use.
    @MainActor static func adopt(_ former: Self, first: Bool) {
        if !known.contains(where: { $0.server.base == former.server.base }) { known = first ? [former] + known : known + [former] }
        else if first, let same = known.first(where: { $0.server.base == former.server.base }) { own = same }
        UserDefaults.standard.removeObject(forKey: market)
    }
}

/// The last call, in numbers only. Shown to its owner, kept on this phone.
struct RouterTally: Codable, Equatable, Sendable {
    var model: String
    var ended = Date()
    var requests = 0, steps = 0
    /// From the end of the owner's voice to the first step, and from step to step.
    var first: Double?
    var each: Double?
    var dollars = 0.0

    private static let slot = "router-tally"
    static var last: Self? {
        get { UserDefaults.standard.data(forKey: slot).flatMap { try? JSONDecoder().decode(Self.self, from: $0) } }
        set { UserDefaults.standard.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: slot) }
    }
    static func middle(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.sorted()[values.count / 2]
    }
}

/// Takes no detours. A server that sends a request on to another address would
/// send the owner's screen there too.
final class Straight: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
