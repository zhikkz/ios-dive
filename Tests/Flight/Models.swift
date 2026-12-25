import Foundation

/// What a server offers, what its owner adds, what is kept from an earlier
/// version, and sentences that a model on the server writes down.
@main enum ModelChecks {
    @MainActor static func main() async {
        lists()
        market()
        kept()
        former()
        speech()
        await ears()
        print("Passed model lists, added models, earlier setups and speech on a server")
    }
    static let home = try! OwnServer.read("192.168.1.20:11434"), away = try! OwnServer.read("https://api.example.com")

    static func lists() {
        // Sorted by what they are for. The rest is left out, but can be added.
        let offer = ModelList.read(Data(#"{"data":[{"id":"seer:7b"},{"id":"nomic-embed-text"},{"id":"alpha"},{"id":"alpha"},{"id":"whisper-1"},{"id":"FunAudioLLM/SenseVoiceSmall"},{"id":"gpt-4o-mini-transcribe"},{"id":"fish-tts"},{"id":"blind","architecture":{"input_modalities":["text"]}},{"id":"wide","architecture":{"input_modalities":["text","image"]}},{"name":"none"}]}"#.utf8), at: home)
        precondition(offer.hands.map(\.id) == ["alpha", "seer:7b", "wide"] && offer.ears == ["FunAudioLLM/SenseVoiceSmall", "gpt-4o-mini-transcribe", "whisper-1"], "\(offer)")
        // A bare list, another name for it, and no list at all.
        precondition(ModelList.read(Data(#"[{"id":"a"}]"#.utf8), at: home).hands.count == 1 && ModelList.read(Data(#"{"models":[{"id":"a"}]}"#.utf8), at: home).hands.count == 1)
        precondition(ModelList.read(Data("<html>".utf8), at: home) == .init() && ModelList.read(Data(), at: away) == .init())

        var list = ModelList()
        precondition(!list.asked && list.all(at: home).isEmpty)
        list.take(offer)
        // One the scan missed, typed with a space and on a Chinese keyboard.
        precondition(list.add(" nomic－embed-text ", at: home) == "nomic-embed-text" && list.add("missing/seer:32b", at: home) == "missing/seer:32b")
        precondition(list.add("  ", at: home) == nil && list.add(String(repeating: "x", count: 300), at: home) == nil)
        // One it has already isn't there twice.
        precondition(list.add("alpha", at: home) == "alpha" && list.add("missing/seer:32b", at: home) != nil)
        precondition(list.all(at: home).map(\.id) == ["missing/seer:32b", "nomic-embed-text", "alpha", "seer:7b", "wide"])
        precondition(list.model("missing/seer:32b", at: home)?.name == "seer:32b" && list.model("missing", at: home) == nil)
        precondition(list.add("own-asr", at: home, listens: true) == "own-asr" && list.add("whisper-1", at: home, listens: true) == "whisper-1" && list.listeners == ["own-asr"] + offer.ears)
        // A test found out how it counts. That stays with it.
        precondition(list.model("alpha", at: home)?.pixels == false)
        list.note(.init(end: .hit, seconds: 1.2, pixels: true), for: "alpha")
        precondition(list.model("alpha", at: home)?.pixels == true && list.model("wide", at: home)?.pixels == false)
        // Asked again, the server has other models. What its owner added and the tests stay.
        list.take(.init(hands: [.own("alpha", at: home), .own("nomic-embed-text", at: home)]))
        precondition(list.all(at: home).map(\.id) == ["missing/seer:32b", "nomic-embed-text", "alpha"] && list.trials["alpha"]?.end == .hit && list.listeners == ["own-asr"])
        list.remove("missing/seer:32b"); list.remove("own-asr", listens: true)
        precondition(list.all(at: home).count == 2 && list.listeners.isEmpty)
        let all = list.all(at: home)
        precondition(ModelList.matching("EMBED", in: all) { [$0.id] }.count == 1 && ModelList.matching(" ", in: all) { [$0.id] }.count == 2 && ModelList.matching("zzz", in: all) { [$0.id] }.isEmpty)
        precondition(try! JSONDecoder().decode(ModelList.self, from: JSONEncoder().encode(list)) == list)
    }

    /// OpenRouter's list: only models that see and use tools, ours first, and how they count.
    static func market() {
        let known = RouterModel.tested[1].id
        let reply = Data(#"{"data":[{"id":"openai/x","name":"OpenAI: X","architecture":{"input_modalities":["text","image"],"output_modalities":["text"]},"supported_parameters":["tools"],"pricing":{"prompt":"0.000001","completion":"0.000005"},"reasoning":{"mandatory":true,"supported_efforts":["high","low"]}},{"id":"a/blind","architecture":{"input_modalities":["text"],"output_modalities":["text"]},"supported_parameters":["tools"]},{"id":"KNOWN","architecture":{"input_modalities":["image"],"output_modalities":["text"]},"supported_parameters":["tools"]}]}"#.replacingOccurrences(of: "KNOWN", with: known).utf8)
        var list = ModelList()
        list.take(ModelList.read(reply, at: .openRouter))
        precondition(list.hands.map(\.id) == [known, "openai/x"] && list.hands[0] == RouterModel.tested[1])
        let x = list.hands[1]
        precondition(x.name == "X" && x.maker == "OpenAI" && x.pixels && x.reasoning == #"{"effort":"low"}"# && x.cents != nil)
        // A name can carry how it runs, and an unlisted one still says who made it.
        _ = list.add("openai/x:nitro", at: .openRouter); _ = list.add("acme/seer", at: .openRouter)
        let nitro = list.model("openai/x:nitro", at: .openRouter)!
        precondition(nitro.name == "X (nitro)" && nitro.reasoning == x.reasoning && list.model("acme/seer", at: .openRouter)?.maker == "Acme" && list.model("openai/y", at: .openRouter) == nil)
        precondition(RouterModel.tested.allSatisfy { $0.passed != nil } && Set(RouterModel.tested.map(\.id)).count == RouterModel.tested.count)
        // The two that listen live come first, even without an answer.
        precondition(ModelList.speech(Data(#"{"data":[{"id":"openai/whisper-1"},{"id":"a/b:free"},{"id":"acme/hear"}]}"#.utf8)) == RouterSetup.live + ["acme/hear", "openai/whisper-1"] && ModelList.speech(Data()) == RouterSetup.live)
    }

    @MainActor static func kept() {
        RouterSetup.known = []
        ModelList.clear()
        precondition(RouterSetup.own == nil)
        var first = RouterSetup(hands: .own("seer", at: home), server: home)
        RouterSetup.own = first
        RouterSetup.own = RouterSetup(hands: .own("other", at: away), server: away)
        precondition(RouterSetup.known.map(\.hands.id) == ["other", "seer"] && RouterSetup.own?.server == away)
        // Choosing it again changes the order, and never adds it twice.
        first.ears = "whisper-1"
        RouterSetup.own = first
        precondition(RouterSetup.known.map(\.hands.id) == ["seer", "other"] && RouterSetup.own?.ears == "whisper-1" && !first.streams)
        RouterSetup.own?.server = home.after(400, "temperature")!
        precondition(RouterSetup.known.count == 2 && RouterSetup.own?.server.without == [.temperature])
        // Another model takes the settings along, but not how the last one counted.
        first.tuning.pixels = true; first.tuning.thinking = .low
        precondition(first.with(.own("else", at: home)).tuning.pixels == nil && first.with(.own("else", at: home)).tuning.thinking == .low && first.with(.own("else", at: home)).ears == "whisper-1")
        precondition(first.with(first.hands) == first)
        // The computer got a new number. Everything but the model stays, as far as it can still listen.
        let next = try! OwnServer.read("192.168.1.35:11434")
        first.language = "zh"; first.instant = false
        let moved = first.moved(to: next, hearing: ["whisper-1"])!
        precondition(moved.server == next && moved.hands.id.isEmpty && moved.ears == "whisper-1" && moved.language == "zh" && !moved.instant && moved.tuning.thinking == .low && moved.tuning.pixels == nil)
        precondition(first.moved(to: next, hearing: [])!.ears == nil && first.moved(to: .openRouter, hearing: ["whisper-1"]) == nil)
        var list = ModelList()
        _ = list.add("mine", at: home)
        ModelList.save(list, for: home)
        precondition(ModelList.saved(home) == list && ModelList.saved(away) == ModelList())
        ModelList.save(nil, for: home)
        precondition(ModelList.saved(home) == ModelList())
        // A tested model keeps what this version ships, and how the test here counted.
        var market = RouterSetup(hands: RouterModel.tested[1], server: .openRouter)
        market.hands.reasoning = "old"; market.hands.pixels = false
        RouterSetup.known = [market]
        precondition(RouterSetup.own?.hands.reasoning == RouterModel.tested[1].reasoning && RouterSetup.own?.hands.pixels == false)
        RouterSetup.known = []
        precondition(RouterSetup.own == nil)
    }

    /// What earlier versions left on the phone, word for word.
    @MainActor static func former() {
        let store = UserDefaults.standard
        func put(_ text: String?, _ slot: String) { store.set(text.map { Data($0.utf8) }, forKey: slot) }
        let single = #"{"hands":{"id":"seer","name":"seer","maker":"192.168.1.20:11434","pixels":false},"server":{"base":"http:\/\/192.168.1.20:11434\/v1","without":["temperature"]},"ears":"elevenlabs\/scribe-v3-live","eager":true,"instant":false,"tuned":{"thinking":"low"}}"#
        let mixed = #"{"hands":{"id":"openai/x","name":"X","maker":"OpenAI","pixels":true,"chains":true},"ears":"elevenlabs\/scribe-v2-realtime","eager":true,"instant":true,"language":"zh"}"#
        // The own server never used the speech service that its setup names.
        put(nil, "own-setups"); put(single, "own-setup")
        let own = RouterSetup.own
        precondition(own?.hands.id == "seer" && own?.ears == nil && own?.server.without == [.temperature] && own?.instant == false && own?.tuning.thinking == .low)
        // The mix on OpenRouter becomes one server more, behind or in front.
        for first in [false, true] {
            put(nil, "own-setups"); put(single, "own-setup"); put(mixed, "router-setup")
            RouterSetup.adopt(.former(), first: first)
            precondition(RouterSetup.known.map(\.hands.id) == (first ? ["openai/x", "seer"] : ["seer", "openai/x"]))
            let mix = RouterSetup.known.first { $0.server.market }!
            precondition(mix.server == .openRouter && mix.ears == "elevenlabs/scribe-v2-realtime" && mix.streams && mix.language == "zh")
            precondition(store.data(forKey: "router-setup") == nil && store.data(forKey: "own-setup") == nil)
            // A second time changes nothing.
            RouterSetup.adopt(.former(), first: first)
            precondition(RouterSetup.known.count == 2 && RouterSetup.known.first { $0.server.market }?.hands.id == "openai/x")
        }
        // A key without any choice gets what the last version began with.
        RouterSetup.known = []
        RouterSetup.adopt(.former(), first: true)
        precondition(RouterSetup.own?.hands == RouterModel.tested[1] && RouterSetup.own?.ears == RouterSetup.live[0])
        // Written by this version, and read again.
        for ears in [nil, "whisper-1", RouterSetup.live[1]] as [String?] {
            var setup = RouterSetup(hands: RouterModel.tested[0], server: ears == "whisper-1" ? away : .openRouter)
            setup.ears = ears
            precondition(try! JSONDecoder().decode(RouterSetup.self, from: JSONEncoder().encode(setup)) == setup)
        }
        RouterSetup.known = []
        // Only the name of the choice is left of that mix.
        store.set("mix", forKey: "brain")
        precondition(Brain.former && Brain.chosen == .own && !Brain.open)
        store.removeObject(forKey: "brain")
        precondition(!Brain.former && Brain.open && Brain.chosen == .own)
    }

    static func speech() {
        let sound = Data((0..<3200).map { UInt8($0 % 251) }), wave = RouterSetup.wave(sound)
        precondition(wave.count == 44 + 3200 && wave.prefix(4) == Data("RIFF".utf8) && wave.subdata(in: 8..<16) == Data("WAVEfmt ".utf8) && wave.suffix(3200) == sound)
        func number(_ at: Int, _ size: Int) -> Int { wave.subdata(in: at..<at + size).reversed().reduce(0) { $0 << 8 | Int($1) } }
        precondition(number(4, 4) == 36 + 3200 && number(20, 2) == 1 && number(22, 2) == 1 && number(24, 4) == 16_000 && number(28, 4) == 32_000 && number(34, 2) == 16 && number(40, 4) == 3200)
        var setup = RouterSetup(hands: .own("seer", at: home), server: home)
        setup.ears = "whisper-1"; setup.language = "zh"
        let request = setup.transcribe(sound, key: "secret", within: 3), type = request.value(forHTTPHeaderField: "Content-Type")!, body = request.httpBody!
        precondition(request.url?.absoluteString == "http://192.168.1.20:11434/v1/audio/transcriptions" && request.httpMethod == "POST" && request.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        let edge = String(type.split(separator: "=").last!), text = String(decoding: body, as: UTF8.self)
        precondition(type == "multipart/form-data; boundary=" + edge && text.hasPrefix("--\(edge)\r\n") && text.hasSuffix("\r\n--\(edge)--\r\n") && body.range(of: wave) != nil)
        for (name, value) in [("model", "whisper-1"), ("response_format", "json"), ("language", "zh")] { precondition(text.contains("name=\"\(name)\"\r\n\r\n\(value)\r\n"), name) }
        for (reply, words) in [(#"{"text":" 打开地图。 "}"#, "打开地图。"), ("<|zh|><|NEUTRAL|><|Speech|><|withitn|>打开地图。", "打开地图。"), (#"{"text":"<|en|>Open Maps."}"#, "Open Maps."), ("打开地图\n", "打开地图"),
                               (#"{"error":"no"}"#, nil), ("<!DOCTYPE html><html></html>", nil), ("<html>", nil)] as [(String, String?)] { precondition(OwnServer.heard(Data(reply.utf8)) == words, reply) }
        precondition(RouterSetup.title("elevenlabs/scribe-v3-live") == "Scribe v3 Live" && RouterSetup.title("FunAudioLLM/SenseVoiceSmall") == "SenseVoiceSmall" && RouterSetup.title("whisper-1") == "whisper-1")
        // Far more words than were heard are made up.
        for (text, words, fits) in [("打开微信，给妈妈发我到了", "打开威信给妈妈发我到了", true), ("", "打开微信", false), ("。", "打开微信", false), ("Search for coffee", "搜咖啡", true), ("好的", "帮我找一家附近的咖啡店然后导航过去再告诉我多久", false),
                                    ("Thanks for watching! Please subscribe to my channel and share this video with your friends.", "看看", false)] { precondition(ServerEars.fits(text, words) == fits, text) }
        for now in ["停", "停下", "stop", "嗯", "好的", "打开微信", "返回", "Open Maps", "。"] { precondition(!ServerEars.worth(now), now) }
        for later in ["帮我看看明天的天气", "给妈妈发消息说我到了", "find a table for two"] { precondition(ServerEars.worth(later), later) }
    }

    /// The iPhone in these scenes: words come when the test says so.
    final class Phone: Listener, @unchecked Sendable {
        let mayRetry = true, refused = false
        private let words: AsyncThrowingStream<HeardWords, Error>, feed: AsyncThrowingStream<HeardWords, Error>.Continuation
        init() { (words, feed) = AsyncThrowingStream.makeStream() }
        func open() async throws {}
        func send(_ sound: Data) {}
        func next() async throws -> HeardWords? { for try await one in words { return one }; throw CancellationError() }
        func close() { feed.finish(throwing: CancellationError()) }
        func say(_ text: String, final: Bool = false, more: Bool = false) { feed.yield(HeardWords(text: text, final: final, finished: final ? 1 : 0, latest: text, more: more)) }
        func fail() { feed.finish(throwing: URLError(.networkConnectionLost)) }
    }
    final class Server: @unchecked Sendable {
        private let lock = NSLock()
        private var sounds = [Int](), misses = 0
        var asked: [Int] { lock.withLock { sounds } }
        var missed: Int { lock.withLock { misses } }
        func miss() { lock.withLock { misses += 1 } }
        func take(_ sound: Data) { lock.withLock { sounds.append(sound.count) } }
    }
    static func ears() async {
        func scene(_ read: @escaping @Sendable (Int) async throws -> String) async -> (Phone, ServerEars, Server) {
            let phone = Phone(), server = Server()
            let ears = ServerEars(phone, missed: { server.miss() }) { sound in server.take(sound); return try await read(server.asked.count) }
            try! await ears.open()
            return (phone, ears, server)
        }
        func next(_ ears: ServerEars) async -> HeardWords { try! await ears.next()! }
        func clock() -> Double { ProcessInfo.processInfo.systemUptime }

        // Words while talking are the iPhone's, the sentence is the server's.
        var (phone, ears, server) = await scene { _ in try await Task.sleep(for: .milliseconds(60)); return "给妈妈发微信，说我到了。" }
        for _ in 0..<200 { ears.send(Data(count: 1600)) }
        phone.say("给妈妈发威信")
        var heard = await next(ears)
        precondition(heard.text == "给妈妈发威信" && !heard.final)
        for _ in 0..<40 { ears.send(Data(count: 1600)) }
        phone.say("给妈妈发威信说我到了", final: true)
        heard = await next(ears)
        precondition(heard.text == "给妈妈发微信，说我到了。" && heard.final && heard.finished == 1, "\(heard)")
        // Only a little of the silence before it goes along.
        precondition(server.asked.count == 1 && (48_000 + 64_000 - 3200...48_000 + 64_000 + 33_600).contains(server.asked[0]), "\(server.asked)")
        // Stop works at once, and the sound of it stays here.
        phone.say("停", final: true)
        heard = await next(ears)
        precondition(heard.text == "停" && heard.final && server.asked.count == 1)
        ears.close()

        // Whoever goes on talking gets the iPhone's words, in the right order, and the late answer is dropped.
        (phone, ears, server) = await scene { turn in
            guard turn == 1 else { return "" }
            try await Task.sleep(for: .milliseconds(300))
            return "太晚了太晚了"
        }
        phone.say("帮我看看天气", final: true)
        try! await Task.sleep(for: .milliseconds(40))
        phone.say("还有")
        var texts = [await next(ears), await next(ears)]
        precondition(texts.map(\.text) == ["帮我看看天气", "还有"] && texts.map(\.final) == [true, false])
        phone.say("")
        heard = await next(ears)
        precondition(heard.text == "" && !heard.final)
        try! await Task.sleep(for: .milliseconds(350))
        phone.say("还有明天的闹钟", final: true)
        heard = await next(ears)
        precondition(heard.text == "还有明天的闹钟", "\(heard.text)")
        try! await Task.sleep(for: .milliseconds(20))
        precondition(server.missed == 1)
        ears.close()

        // Somebody who never pauses is cut off somewhere. The server would miss the first words of what follows.
        (phone, ears, server) = await scene { turn in
            // Slower than what follows, or its answer would already be in.
            if turn == 1 { try await Task.sleep(for: .milliseconds(250)) }
            return "只听到后半句的天气"
        }
        phone.say("帮我看看北京的天气", final: true, more: true)
        phone.say("然后告诉")
        texts = [await next(ears), await next(ears)]
        precondition(texts.map(\.text) == ["帮我看看北京的天气", "然后告诉"])
        phone.say("然后告诉我妹妹明天的天气", final: true)
        heard = await next(ears)
        precondition(heard.text == "然后告诉我妹妹明天的天气" && server.asked.count <= 1)
        phone.say("再看看后天的天气", final: true)
        heard = await next(ears)
        precondition(heard.text == "只听到后半句的天气")
        ears.close()

        // Speech models make whole sentences up. The iPhone heard two words.
        (phone, ears, server) = await scene { _ in "Thanks for watching! Please subscribe to my channel and share this video with all of your friends." }
        phone.say("看看天气", final: true)
        heard = await next(ears)
        precondition(heard.text == "看看天气" && heard.final && server.asked.count == 1)
        ears.close()

        // It fails three times, and then nobody waits for it any more.
        (phone, ears, server) = await scene { _ in throw URLError(.badServerResponse) }
        for turn in 1...5 {
            phone.say("帮我看看第\(turn)天的天气", final: true)
            heard = await next(ears)
            precondition(heard.text == "帮我看看第\(turn)天的天气" && heard.final)
        }
        precondition(server.asked.count == ServerEars.strikes)
        try! await Task.sleep(for: .milliseconds(30))
        precondition(server.missed == ServerEars.strikes)
        // The iPhone's own trouble is passed on.
        phone.fail()
        do { _ = try await ears.next(); preconditionFailure() } catch { precondition((error as? URLError)?.code == .networkConnectionLost) }
        ears.close()

        // A server that hangs holds a sentence up for three seconds at most.
        (phone, ears, server) = await scene { _ in try await Task.sleep(for: .seconds(30)); return "" }
        let start = clock()
        phone.say("帮我看看天气", final: true)
        heard = await next(ears)
        precondition(heard.text == "帮我看看天气" && (ServerEars.limit - 0.1...ServerEars.limit + 1).contains(clock() - start))
        // Hanging up in the middle of a sentence ends it.
        phone.say("帮我看看明天的天气", final: true)
        try! await Task.sleep(for: .milliseconds(30))
        ears.close()
        do { _ = try await ears.next(); preconditionFailure() } catch { precondition(error is CancellationError) }
    }
}
