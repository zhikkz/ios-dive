import Foundation

/// The models of one server: what it says it has, what its owner added because
/// it wasn't in there, and how each did when it was tested.
struct ModelList: Codable, Equatable, Sendable {
    struct Trial: Codable, Equatable, Sendable {
        enum End: String, Codable, Sendable { case hit, missed, idle }
        var end: End
        var seconds: Double?
        /// How it counted when it hit. Its name only lets us guess.
        var pixels: Bool?
    }
    /// What a server offers for seeing and tapping, and for turning speech into words.
    struct Offer: Equatable, Sendable { var hands = [RouterModel](), ears = [String]() }

    var hands = [RouterModel](), ears = [String]()
    /// Full names, newest first.
    var added = [String](), addedEars = [String]()
    private(set) var trials = [String: Trial]()
    /// Whether the server was asked. Some have no list to give.
    var asked = false

    /// A new list from the server. What its owner added and the tests stay.
    mutating func take(_ offer: Offer) {
        hands = offer.hands
        ears = offer.ears
        asked = true
    }
    /// Adds a model by its full name and says how it is written. Nil without a name.
    mutating func add(_ typed: String, at server: OwnServer, listens: Bool = false) -> String? {
        let name = OwnServer.plain(typed)
        guard !name.isEmpty, name.utf8.count <= 200 else { return nil }
        if listens {
            if !ears.contains(name), !addedEars.contains(name) { addedEars.insert(name, at: 0) }
        } else if model(name, at: server) == nil { added.insert(name, at: 0) }
        return name
    }
    mutating func remove(_ name: String, listens: Bool = false) {
        if listens { addedEars.removeAll { $0 == name } } else { added.removeAll { $0 == name }; trials[name] = nil }
    }
    mutating func note(_ trial: Trial, for name: String) { trials[name] = trial }

    /// Everything for seeing and tapping, what its owner added first.
    func all(at server: OwnServer) -> [RouterModel] {
        added.map { fitted(named($0, at: server)) } + hands.filter { !added.contains($0.id) }.map(fitted)
    }
    var listeners: [String] { addedEars + ears.filter { !addedEars.contains($0) } }
    func model(_ name: String, at server: OwnServer) -> RouterModel? { all(at: server).first { $0.id == name } }
    /// Those that fit what is typed. All of them if it is a whole name.
    static func matching<Entry>(_ typed: String, in list: [Entry], _ words: (Entry) -> [String]) -> [Entry] {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return typed.isEmpty ? list : list.filter { words($0).contains { $0.lowercased().contains(typed) } }
    }
    private func fitted(_ model: RouterModel) -> RouterModel {
        var model = model
        if let pixels = trials[model.id]?.pixels { model.pixels = pixels }
        return model
    }
    private func named(_ name: String, at server: OwnServer) -> RouterModel {
        guard server.market else { return .own(name, at: server) }
        // The part after a colon, such as `:nitro`, picks how it runs, and the
        // list leaves it out.
        let plain = name.split(separator: ":").first.map(String.init) ?? name
        guard let found = (RouterModel.tested + hands).first(where: { $0.id == plain }) else { return .named(name) }
        return plain == name ? found : RouterModel(id: name, name: "\(found.name) (\(name.dropFirst(plain.count + 1)))", maker: found.maker, pixels: found.pixels, chains: found.chains, reasoning: found.reasoning)
    }

    // MARK: What a server answers

    /// Names that say what a model is for, where the list says nothing else.
    private static let hearing = ["whisper", "transcri", "sensevoice", "paraformer", "telespeech", "parakeet", "scribe", "-asr", "asr-", "-stt", "stt-"]
    private static let other = ["embed", "tts", "rerank", "moderation", "dall-e", "bge-", "cosyvoice", "stable-diffusion", "flux", "gpt-image", "sora"]

    static func read(_ reply: Data, at server: OwnServer) -> Offer {
        let body = try? JSONSerialization.jsonObject(with: reply), parts = body as? [String: Any]
        let list = parts?["data"] as? [[String: Any]] ?? parts?["models"] as? [[String: Any]] ?? body as? [[String: Any]] ?? []
        if server.market {
            // Ours first, from fast to careful as they are.
            let all = list.compactMap(priced)
            return Offer(hands: RouterModel.tested.filter(all.contains) + all.filter { !RouterModel.tested.contains($0) })
        }
        var offer = Offer(), seen = Set<String>()
        for entry in list {
            guard let name = entry["id"] as? String, !name.isEmpty, seen.insert(name).inserted else { continue }
            let small = name.lowercased(), takes = (entry["architecture"] as? [String: Any])?["input_modalities"] as? [String]
            if hearing.contains(where: small.contains) { offer.ears.append(name) }
            else if !other.contains(where: small.contains), takes?.contains("image") != false { offer.hands.append(.own(name, at: server)) }
        }
        offer.hands.sort { $0.id < $1.id }
        offer.ears.sort()
        return offer
    }
    /// The names in OpenRouter's list of speech models. The two that listen live
    /// aren't in there.
    static func speech(_ reply: Data) -> [String] {
        let list = (try? JSONSerialization.jsonObject(with: reply) as? [String: Any])?["data"] as? [[String: Any]] ?? []
        return RouterSetup.live + list.compactMap { $0["id"] as? String }.filter { !$0.contains(":") && !$0.hasPrefix("~") && !RouterSetup.live.contains($0) }.sorted()
    }
    /// OpenRouter says what a model can do and costs. Only those that can see a
    /// picture and answer with steps.
    private static func priced(_ entry: [String: Any]) -> RouterModel? {
        guard let id = entry["id"] as? String, !id.contains(":"), !id.hasPrefix("~"), !id.hasPrefix("openrouter/"),
              let shape = entry["architecture"] as? [String: Any],
              (shape["input_modalities"] as? [String])?.contains("image") == true, (shape["output_modalities"] as? [String])?.contains("text") == true,
              (entry["supported_parameters"] as? [String])?.contains("tools") == true else { return nil }
        if let known = RouterModel.tested.first(where: { $0.id == id }) { return known }
        let full = entry["name"] as? String ?? id, parts = full.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let price = entry["pricing"] as? [String: Any]
        func cost(_ key: String) -> Double { Double(price?[key] as? String ?? "") ?? 0 }
        let thought = entry["reasoning"] as? [String: Any], efforts = thought?["supported_efforts"] as? [String] ?? []
        let calm = thought == nil ? nil : thought?["mandatory"] as? Bool == true
            ? ["minimal", "low", "medium"].first(where: efforts.contains).map { "{\"effort\":\"\($0)\"}" } : #"{"enabled":false}"#
        // About seven steps a request, 3,000 tokens in and 70 out each.
        let cents = 10 * 7 * (3000 * cost("prompt") + 70 * cost("completion")) * 100
        return RouterModel(id: id, name: parts.last ?? id, maker: parts.count > 1 ? parts[0] : id.split(separator: "/").first.map { $0.capitalized } ?? "",
                           pixels: RouterModel.counted(id), chains: id.hasPrefix("openai/") ? true : nil, reasoning: calm, cents: cents > 0 ? cents : nil)
    }

    // MARK: Kept on this phone

    private static let slot = "model-lists"
    @MainActor private static var all: [String: Self] {
        get { UserDefaults.standard.data(forKey: slot).flatMap { try? JSONDecoder().decode([String: Self].self, from: $0) } ?? [:] }
        set { UserDefaults.standard.set(newValue.isEmpty ? nil : try? JSONEncoder().encode(newValue), forKey: slot) }
    }
    @MainActor static func saved(_ server: OwnServer) -> Self { all[server.base.absoluteString] ?? Self() }
    /// Nil forgets the list.
    @MainActor static func save(_ list: Self?, for server: OwnServer) { all[server.base.absoluteString] = list }
    @MainActor static func clear() { all = [:] }
}
