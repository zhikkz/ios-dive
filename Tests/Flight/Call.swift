import Foundation

/// The real loop between the owner's voice, the model and the phone, at its real
/// pace. Only the ends are made up. See CallDoubles.swift.
@MainActor final class Scene {
    let name: String, desk = Desk(), call: RouterCall, capture = PhoneCapture()
    var gestures = [Gesture](), said = [String](), talks = 0, steps = 0
    /// What the voice reads out, and when it ended.
    var voice: (text: String, ended: Double?)?
    func read(_ text: String) { voice = (text, nil) }
    func silence() { if voice?.ended == nil { voice?.ended = LinkBox.clock } }
    /// What the phone shows after a gesture. Nil when nothing changes.
    var shows: (Gesture) -> [UInt8]? = { _ in nil }
    /// How long the phone needs for a gesture.
    var takes: (Gesture) -> Double = { _ in 0.03 }
    private var line: Task<Void, Never>?, camera: Task<Void, Never>?

    static func screen(_ seed: Int) -> [UInt8] { (0..<48 * 96).map { UInt8(($0 / 48 + seed * 7) % 9 < 4 ? 200 : 60 + seed % 5) } }
    init(_ name: String, change: (inout RouterSetup) -> Void = { _ in }) {
        self.name = name
        var setup = RouterSetup(hands: RouterModel.tested[1], server: .openRouter)
        setup.ears = RouterSetup.live[0]
        change(&setup)
        call = RouterCall(setup: setup)
        Desk.all[name] = desk
        desk.restarts = { [unowned call] in call.counters["restarted"] ?? 0 }
    }
    func show(_ cells: [UInt8]) { capture.latestFrame = CGImage(cells) }
    func start() async {
        show(Self.screen(0))
        camera = Task { while !Task.isCancelled { capture.lastFrameAt = LinkBox.clock; try? await Task.sleep(for: .milliseconds(15)) } }
        call.valid = { true }
        call.clear = { true }
        call.perform = { [unowned self] gesture in
            try? await Task.sleep(for: .seconds(takes(gesture)))
            gestures.append(gesture)
            if let next = shows(gesture) { show(next) }
            return true
        }
        call.onAnswer = { [unowned self] in said.append($0) }
        call.onTalk = { [unowned self] in talks += 1; silence() }
        call.reading = { [unowned self] in voice.map { Reading(text: $0.text, leaks: true, ago: $0.ended.map { LinkBox.clock - $0 } ?? 0) } }
        call.onStep = { [unowned self] _ in steps += 1 }
        var ready = false
        call.onConnected = { ready = true }
        line = Task { OwnVault.next = name; do { try await call.connect(account: GlideAccount(), capture: capture, earlier: nil) } catch { if !(error is CancellationError) { said.append("ended: \(error)") } } }
        await until("connected") { ready }
        // Until the screen counts as resting.
        await pause(0.2)
    }
    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    func until(_ what: String, _ limit: Double = 6, line: UInt = #line, _ done: () -> Bool) async {
        let end = LinkBox.clock + limit
        while !done() {
            if LinkBox.clock > end { fail("never came: " + what, line: line) }
            await pause(0.005)
        }
    }
    func check(_ what: String, line: UInt = #line, _ holds: Bool) { if !holds { fail(what, line: line) } }
    private func fail(_ what: String, line: UInt) -> Never {
        fatalError("\(name), line \(line): \(what)\ngestures \(gestures)\nsaid \(said)\nrequests \(desk.asked.indices.map { desk.request($0) + " / " + desk.note($0) })\nmemory \(desk.story(desk.asked.count - 1))\ncounters \(call.counters)")
    }
    func end() { call.close(); line?.cancel(); camera?.cancel() }
}

@main @MainActor enum CallChecks {
    static var times = [String]()
    static func main() async {
        SpeechChoice.aloud = true
        SpeechCue.warm()
        let start = LinkBox.clock
        let scenes: [@MainActor () async -> Void] = [sends, asksToPaste, stops, begins, hums, resumes, circles, lull, echoes, instantly, language, tells,
                                                    stopsOverVoice, ownVoice, answers, changesMind, refuses, drops, badlyHeard, oneBreath, shares, hushes,
                                                    ownServer, ownWrites, ownCorrects, ownDeaf, market, ownLearns, ownAway, ownSilent, ownRefuses,
                                                    ownNumbers, ownCut, ownThinks, ownLoads, ownStumbles, offline, television, stopsWithin, cutOff, holds, scrollsAboveKeys, films, cart, typesLong, scrollsOnce]
        await withTaskGroup(of: Void.self) { group in
            // They share one thread. All at once, a slow machine would fall behind their clocks.
            for (index, scene) in scenes.enumerated() {
                if index >= 14 { await group.next() }
                group.addTask { @MainActor in await scene() }
            }
        }
        precondition(LinkBox.clock - start < 80)
        times.forEach { print($0) }
        print("Passed \(scenes.count) calls: Chinese typing, pasting that asks, stop words, hums, asides, circles, lulls, echoes, talking over the voice, questions, bad hearing, answers in one breath, dropped lines, instant steps, languages and servers of one's own")
    }

    /// 打开微信… opens it while the owner is still talking, and Chinese is pasted before Return.
    static func sends() async {
        let scene = Scene("sends")
        scene.shows = { if case .open = $0 { Scene.screen(1) } else if $0 == .enter { Scene.screen(3) } else { nil } }
        scene.desk.answer = { turn, _ in turn == 0 ? [.step("tap", #"{"target":"输入框","x":500,"y":900}"#), .step("type_text", #"{"text":"我到了","submit":true}"#)] : [.step("reply", #"{"text":"发好了。"}"#)] }
        await scene.start()
        scene.desk.hear("打开微信给", finished: 0.1)
        await scene.until("the app") { scene.gestures == [.open("微信")] }
        scene.desk.hear("打开微信给妈妈发消息说我到了。", final: true)
        await scene.until("the answer") { scene.said == ["发好了。"] }
        scene.check("order", scene.gestures == [.open("微信"), .tap(0.5, 0.9), .paste("我到了"), .enter])
        scene.check("knows it is open", scene.desk.request(0).contains("already opened 微信"))
        scene.check("two requests", scene.desk.turns == 2)
        scene.end()
    }
    private static func own(_ name: String, _ address: String = "192.168.1.20:11434", change: @escaping (inout RouterSetup) -> Void = { _ in }) -> Scene {
        Scene(name) { setup in
            let server = try! OwnServer.read(address)
            setup = RouterSetup(hands: .own("seer", at: server), server: server)
            change(&setup)
        }
    }
    /// A model at home gets each request once, however long it takes, and nobody else gets any.
    static func ownServer() async {
        let scene = own("ownServer")
        scene.shows = { if case .open = $0 { Scene.screen(1) } else { nil } }
        scene.desk.answer = { turn, _ in turn == 0 ? [.step("open_app", #"{"name":"地图"}"#)] : [.say("<think>Hm.</think>打开了。")] }
        scene.desk.delay = 2.6
        await scene.start()
        scene.desk.hear("帮我看看地图里有什么", final: true)
        await scene.until("the answer", 12) { scene.said == ["打开了。"] }
        scene.check("once each", scene.desk.asked.count == 2 && scene.gestures == [.open("地图")])
        scene.check("only what every server knows", scene.desk.asked.allSatisfy { Set($0.keys) == ["model", "stream", "temperature", "max_tokens", "tool_choice", "messages", "tools"] })
        // It says hello first, and the model loads and reads the manual before the first sentence.
        scene.check("its own address", !scene.desk.others.isEmpty && scene.desk.others.allSatisfy { $0.url.absoluteString.hasPrefix("http://192.168.1.20:11434/v1/") })
        scene.check("warm", scene.desk.others.contains { $0.url.absoluteString.hasSuffix("/chat/completions") } && scene.call.spent == 0)
        scene.end()
    }
    /// A speech model on the same server writes the sentence down. Commands and
    /// stop words don't wait for it.
    static func ownWrites() async {
        let scene = own("ownWrites") { $0.ears = "whisper-1"; $0.language = "zh" }
        scene.shows = { if case .open = $0 { Scene.screen(1) } else { nil } }
        scene.desk.writes = { _ in "给妈妈发微信，说我到了。" }
        scene.desk.writing = 0.3
        scene.desk.answer = { turn, _ in turn == 0 ? [.say("发好了。")] : [.hang] }
        await scene.start()
        scene.desk.hear("给妈妈发威信说我到了", final: true)
        await scene.until("the answer") { scene.said == ["发好了。"] }
        scene.check("the better words", scene.desk.request(0).contains("给妈妈发微信，说我到了。") && !scene.desk.request(0).contains("威信"))
        let sent = scene.desk.others.filter { $0.url.path.hasSuffix("/audio/transcriptions") }
        scene.check("to the same server with its key", !sent.isEmpty && sent.allSatisfy { $0.url.absoluteString == "http://192.168.1.20:11434/v1/audio/transcriptions" && $0.key == "ownWrites" })
        let before = LinkBox.clock
        scene.desk.hear("打开地图", final: true)
        await scene.until("the app") { scene.gestures == [.open("地图")] }
        scene.check("at once", LinkBox.clock - before < 0.25 && scene.desk.others.filter { $0.url.path.hasSuffix("/audio/transcriptions") }.count == sent.count)
        scene.end()
    }
    /// A correction may be about the very next step, so that waits for the server, too.
    static func ownCorrects() async {
        let scene = own("ownCorrects") { $0.ears = "whisper-1" }
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        scene.desk.writes = { _ in "回到桌面以后，帮我订第一个。" }
        scene.desk.writing = 0
        scene.desk.answer = { _, desk in
            desk.request(desk.asked.count - 1).contains("我要第二个") ? [.say("选好了。")] : [.step("tap", #"{"target":"下一步","x":500,"y":\#(100 + 60 * (desk.asked.count % 12))}"#)]
        }
        await scene.start()
        scene.desk.hear("回到桌面以后帮我订第一个", final: true)
        await scene.until("two taps") { scene.gestures.count >= 2 }
        scene.desk.writes = { _ in "不对，我要第二个。" }
        scene.desk.writing = 2.4
        scene.desk.hear("不对我要第二个")
        await scene.pause(0.12)
        let done = scene.gestures.count
        await scene.pause(0.5)
        scene.desk.hear("不对我要第二个", final: true)
        await scene.pause(2)
        scene.check("steps wait", scene.gestures.count == done && scene.said.isEmpty)
        await scene.until("the correction") { scene.said == ["选好了。"] }
        scene.check("nothing in between", scene.gestures.count == done)
        scene.end()
    }
    /// That model isn't there. The words of the iPhone count, and the report says so.
    static func ownDeaf() async {
        let scene = own("ownDeaf") { $0.ears = "gone" }
        var trouble = [String]()
        scene.call.onTrouble = { trouble.append($0) }
        scene.desk.answer = { _, _ in [.say("晴天。")] }
        await scene.start()
        scene.desk.hear("帮我看看明天的天气", final: true)
        await scene.until("the answer") { scene.said == ["晴天。"] }
        scene.check("the words of the iPhone", scene.desk.request(0).contains("帮我看看明天的天气") && trouble == ["ears words"] && scene.call.counters["ears-missed"] == 1)
        scene.end()
    }
    /// OpenRouter with the recognizer of the iPhone: no sound goes there, and a
    /// wrong key ends the call before it starts.
    static func market() async {
        let scene = Scene("market") { $0.ears = nil }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the answer") { scene.said == ["Done."] }
        scene.check("nothing listens there", scene.desk.addresses.isEmpty && scene.desk.others.map(\.url.absoluteString) == ["https://openrouter.ai/api/v1/key"])
        scene.check("its own settings", scene.desk.asked[0]["provider"] != nil && scene.desk.asked[0]["usage"] != nil)
        scene.end()
        let shut = Scene("market shut") { $0.ears = nil }
        shut.desk.turnsAway = true
        do { OwnVault.next = "market shut"; try await shut.call.connect(account: GlideAccount(), capture: shut.capture, earlier: nil); shut.check("ends", false) } catch {
            shut.check("\(error)", (error as? FlightFault)?.code == 78 && shut.desk.asked.isEmpty)
        }
        shut.call.close()
    }
    /// A setting it doesn't know is left out from then on.
    static func ownLearns() async {
        let scene = own("ownLearns", "https://api.example.com")
        scene.desk.answer = { turn, _ in turn == 0 ? [.refuse(400, "Unsupported parameter: 'max_tokens'. Use 'max_completion_tokens' instead.")] : [.say("好。")] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the answer") { scene.said == ["好。"] }
        scene.check("the new name", scene.desk.asked.count == 2 && scene.desk.asked[1]["max_tokens"] == nil && scene.desk.asked[1]["max_completion_tokens"] != nil)
        scene.check("no test request that costs money", scene.desk.others.allSatisfy { $0.httpMethod == "GET" })
        scene.end()
    }
    /// Nobody is there: the call says so before it starts.
    static func ownAway() async {
        let scene = own("ownAway")
        scene.desk.away = true
        let ears = PhoneCapture()
        do { OwnVault.next = "ownAway"; try await scene.call.connect(account: GlideAccount(), capture: ears, earlier: nil); scene.check("ends", false) } catch {
            let fault = error as? FlightFault
            scene.check("\(error)", fault?.code == 77 && fault?.message.contains("192.168.1.20:11434") == true && fault?.trace?.contains("192") == false && fault?.title.contains("192") == false)
        }
        scene.call.close()
    }
    /// It stops answering during a call. Nobody waits for that nine times.
    static func ownSilent() async {
        let scene = own("ownSilent")
        var fault: FlightFault?
        scene.call.onError = { fault = $0 }
        scene.desk.answer = { _, _ in [.hang] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the end") { fault != nil }
        scene.check("twice", scene.desk.asked.count == 2 && fault?.code == 77 && !scene.call.mayRejoin)
        scene.end()
    }
    /// It says no, and why.
    static func ownRefuses() async {
        let scene = own("ownRefuses")
        var fault: FlightFault?
        scene.call.onError = { fault = $0 }
        scene.desk.answer = { _, _ in [.refuse(404, "model 'seer' not found")] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the end") { fault != nil }
        scene.check("at once", scene.desk.asked.count == 1 && fault?.code == 78 && fault?.message.contains("model 'seer' not found") == true && fault?.trace == "HTTP 404")
        scene.end()
    }
    /// Every step numbered 0, and the picture after a step doesn't follow it directly.
    static func ownNumbers() async {
        let scene = own("ownNumbers")
        func step(_ id: String, _ name: String, _ arguments: String) -> Desk.Reply {
            .raw(String(decoding: try! JSONSerialization.data(withJSONObject: ["choices": [["delta": ["tool_calls": [["index": 0, "id": id, "function": ["name": name, "arguments": arguments]] as [String: Any]]]]]]), as: UTF8.self))
        }
        scene.desk.answer = { turn, _ in turn == 0 ? [step("a", "tap", #"{"target":"搜索","x":500,"y":300}"#), step("b", "scroll", #"{"direction":"down"}"#)] : [.say("好了。")] }
        await scene.start()
        scene.desk.hear("搜索然后往下看", final: true)
        await scene.until("the answer") { scene.said == ["好了。"] }
        scene.check("both", scene.gestures.count == 2)
        let messages = scene.desk.messages(1), roles = messages.compactMap { $0["role"] as? String }
        let calls = messages.compactMap { $0["tool_calls"] as? [[String: Any]] }.first ?? []
        scene.check("\(roles)", roles == ["system", "user", "assistant", "tool", "tool", "assistant", "user"] && calls.compactMap { $0["id"] as? String } == ["a", "b"])
        scene.end()
    }
    /// The line breaks in the middle of the second step. Only the first one is remembered.
    static func ownCut() async {
        let scene = own("ownCut")
        scene.desk.answer = { turn, _ in
            turn == 0 ? [.step("tap", #"{"target":"搜索","x":500,"y":300}"#), .step("type_text", #"{"text":"咖"#), .drop]
                : turn == 1 ? [.step("type_text", #"{"text":"咖啡"#), .raw(#"{"choices":[{"delta":{},"finish_reason":"length"}]}"#)] : [.say("好了。")]
        }
        await scene.start()
        scene.desk.hear("搜咖啡", final: true)
        await scene.until("the answer") { scene.said == ["好了。"] }
        func calls(_ index: Int) -> [String] {
            scene.desk.messages(index).flatMap { $0["tool_calls"] as? [[String: Any]] ?? [] }.compactMap { ($0["function"] as? [String: Any])?["arguments"] as? String }
        }
        scene.check("\(calls(1)) \(calls(2))", calls(1).count == 1 && calls(2).count == 2 && calls(2).allSatisfy { RouterReply.object($0) != nil })
        scene.check("each has a result", scene.desk.messages(2).filter { $0["role"] as? String == "tool" }.count == 2 && scene.gestures.count == 1)
        scene.check("more room", scene.desk.asked[1]["max_tokens"] as? Int == 2048 && scene.desk.asked[2]["max_tokens"] as? Int == 8192)
        scene.end()
    }
    /// It thinks until there is no room left. Its owner hears that, and not half a thought.
    static func ownThinks() async {
        let scene = own("ownThinks")
        scene.desk.answer = { _, _ in [.say("Let me think. The owner"), .raw(#"{"choices":[{"delta":{},"finish_reason":"length"}]}"#)] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the reason") { !scene.said.isEmpty }
        scene.check("\(scene.said)", scene.desk.asked.count == 2 && scene.said == ["The model used up its answer on thinking. Turn thinking off under Your AI, Advanced."])
        scene.desk.answer = { _, _ in [.raw(#"{"choices":[{"delta":{"content":""},"finish_reason":"stop"}]}"#)] }
        scene.desk.hear("那明天呢", final: true)
        await scene.until("another reason") { scene.said.count == 2 }
        scene.check("nothing is called done", scene.said[1] == "The model gave no answer. Please say it again." && !scene.desk.story(scene.desk.asked.count - 1).contains("Done."))
        scene.end()
    }
    /// It is still loading. That is worth waiting for.
    static func ownLoads() async {
        let scene = own("ownLoads")
        scene.desk.answer = { turn, _ in turn < 3 ? [.refuse(503, "Loading model")] : [.say("三点。")] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the answer", 14) { scene.said.last == "三点。" }
        scene.check("\(scene.said)", scene.said.count == 2 && scene.desk.asked.count == 4)
        scene.end()
    }
    /// One bad step that the server itself turns down isn't the end of a call that works.
    static func ownStumbles() async {
        let scene = own("ownStumbles")
        scene.desk.answer = { turn, _ in turn == 1 ? [.refuse(400, "Failed to call a function. Please adjust your prompt.")] : [.say("好。")] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("an answer") { scene.said.count == 1 }
        scene.desk.hear("明天呢", final: true)
        await scene.until("another answer") { scene.said.count == 2 }
        scene.check("asked again", scene.desk.asked.count == 3 && scene.call.mayRejoin)
        scene.end()
    }
    /// A few seconds without a network don't end a call.
    static func offline() async {
        let scene = Scene("offline")
        let from = LinkBox.clock
        scene.desk.answer = { _, _ in LinkBox.clock - from < 5 ? [.offline] : [.say("好。")] }
        await scene.start()
        scene.desk.hear("现在几点", final: true)
        await scene.until("the answer", 12) { scene.said == ["好。"] }
        scene.end()
    }
    /// 停 counts while a television goes on talking, with and without a voice that
    /// reads, and what is said after it doesn't bring the work back.
    static func television() async {
        for (name, voice, more) in [("quiet", nil, false), ("quiet, more", nil, true), ("reading", 0, false), ("reading, more", 0, true), ("just read, more", 3, true)] as [(String, Double?, Bool)] {
            let scene = own("television " + name)
            await scrolls(scene)
            scene.voice = voice.map { ("等一下，正在帮你找附近的餐厅", $0 > 0 ? LinkBox.clock : nil) }
            scene.desk.hear("今天的新闻就到这里", latest: "今天的新闻就到这里")
            await scene.pause(voice == 3 ? 1.6 : 0.1)
            scene.desk.hear("今天的新闻就到这里，停", latest: "停")
            await scene.until("the stop") { scene.call.counters["stopped"] == 1 }
            await scene.pause(0.2)
            let count = scene.gestures.count, all = "今天的新闻就到这里，停" + (more ? "，明天天气晴朗" : "")
            scene.desk.answer = { _, desk in desk.request(desk.asked.count - 1).contains("找附近") ? [.step("scroll", #"{"direction":"down","amount":"page"}"#)] : [.step("ignore", "{}")] }
            if more { scene.desk.hear(all, latest: "明天天气晴朗") }
            await scene.pause(0.4)
            scene.desk.hear(all, final: true, latest: more ? "明天天气晴朗" : "停")
            await scene.pause(2)
            scene.check(name, scene.gestures.count == count && scene.call.counters["resumed"] == nil)
            scene.end()
        }
    }
    /// 停车场 only begins like it, the voice may say 停 itself, and a request after 停 is still one.
    static func stopsWithin() async {
        let park = own("stopsWithin park")
        await scrolls(park)
        park.voice = nil
        park.desk.hear("旁边有没有，停", latest: "停")
        await park.until("the stop") { park.call.counters["stopped"] == 1 }
        park.desk.answer = { _, desk in desk.request(desk.asked.count - 1).contains("找附近") ? [.step("reply", #"{"text":"找到了"}"#)] : [.step("ignore", "{}")] }
        park.desk.hear("旁边有没有，停车场", latest: "停车场")
        park.desk.hear("旁边有没有，停车场", final: true, latest: "停车场")
        await park.until("the work again") { park.said.last == "找到了" }
        park.end()

        let voice = own("stopsWithin voice")
        await scrolls(voice)
        voice.desk.hear("今天的新闻，等一下", latest: "等一下")
        await voice.pause(0.5)
        voice.check("its own voice", voice.call.counters["stopped"] == nil)
        voice.end()

        let next = own("stopsWithin next")
        await scrolls(next)
        next.voice = nil
        next.desk.hear("那个先不管了，停", latest: "停")
        await next.until("the stop") { next.call.counters["stopped"] == 1 }
        next.desk.answer = { _, _ in [.step("reply", #"{"text":"明天晴"}"#)] }
        next.desk.hear("那个先不管了，停，看看明天天气", latest: "看看明天天气")
        await next.pause(0.9)
        next.desk.hear("那个先不管了，停，看看明天天气", final: true, latest: "看看明天天气")
        await next.until("the new answer") { next.said.last == "明天晴" }
        next.end()
    }
    /// The network stays away. The next call on the same screen says so, and does nothing by itself.
    static func cutOff() async {
        let scene = own("cutOff")
        scene.call.tries.gap = 1
        var fault: FlightFault?
        scene.call.onError = { fault = $0 }
        scene.desk.answer = { turn, _ in turn == 0 ? [.step("tap", #"{"target":"搜索","x":500,"y":300}"#)] : [.offline] }
        await scene.start()
        scene.desk.hear("搜咖啡", final: true)
        await scene.until("the end") { fault != nil }
        scene.check("may dial again", scene.call.mayRejoin && fault?.code == 77)
        let after = own("cutOff after")
        after.call.resume(after: scene.call)
        await after.start()
        await after.until("a word") { after.said == ["The connection was lost. Please ask again."] }
        after.desk.hear("继续", final: true)
        await after.until("an answer") { after.said.count == 2 }
        after.check("it knows", after.desk.story(0).contains("The connection was lost before I finished.") && after.gestures.isEmpty)
        scene.end(); after.end()
    }
    /// iOS asks before it pastes. Return must not answer that.
    static func asksToPaste() async {
        let scene = Scene("asksToPaste")
        let list = Scene.screen(0)
        var dark = list.map { UInt8(Double($0) * 0.6) }
        for row in 40..<56 { for column in 10..<38 { dark[row * 48 + column] = 245 } }
        scene.shows = { if case .paste = $0 { dark } else if case .tap(_, 0.6) = $0 { Scene.screen(2) } else { nil } }
        scene.desk.answer = { turn, _ in
            [[.step("type_text", #"{"text":"生日快乐🎂","submit":true}"#)], [.step("tap", #"{"target":"允许粘贴","x":500,"y":600}"#)], [.step("press", #"{"button":"return"}"#)], [.step("reply", #"{"text":"好了"}"#)]][turn]
        }
        await scene.start()
        scene.desk.hear("发生日快乐", final: true)
        await scene.until("the answer") { scene.said == ["好了"] }
        scene.check("order", scene.gestures == [.paste("生日快乐🎂"), .tap(0.5, 0.6), .enter])
        scene.check("told", scene.desk.story(1).contains("tap Allow Paste (允许粘贴) and check the text, then press Return"))
        scene.end()
    }
    /// The first sound of 停 is enough. What was done stays known.
    static func stops() async {
        let scene = Scene("stops")
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        scene.desk.answer = { _, desk in desk.request(desk.asked.count - 1).contains("找") ? [.step("scroll", #"{"direction":"down","amount":"page"}"#)] : [.say("好。")] }
        await scene.start()
        scene.desk.hear("一直往下找那张照片", final: true)
        await scene.until("some scrolling") { scene.gestures.count >= 2 }
        scene.desk.hear("停")
        await scene.pause(0.1)
        let done = scene.gestures.count
        await scene.pause(0.5)
        scene.check("nothing after it", scene.gestures.count == done && scene.said.isEmpty)
        scene.desk.hear("停！", final: true)
        await scene.until("an answer") { scene.said == ["Stopped."] }
        await scene.pause(0.3)
        scene.check("stays stopped", scene.gestures.count == done)
        scene.desk.hear("刚才那张呢", final: true)
        await scene.until("the next answer") { scene.said.last == "好。" }
        scene.check("remembers", scene.desk.story(scene.desk.asked.count - 1).contains("I stopped."))
        scene.end()
    }
    /// 停 may only be how another request begins.
    static func begins() async {
        let scene = Scene("begins")
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        scene.desk.answer = { _, desk in desk.request(desk.asked.count - 1).contains("停车场") ? [.step("reply", #"{"text":"在左边"}"#)] : [.step("scroll", #"{"direction":"down","amount":"page"}"#)] }
        await scene.start()
        scene.desk.hear("找一下附近", final: true)
        await scene.until("some scrolling") { scene.gestures.count >= 2 }
        scene.desk.hear("停")
        await scene.pause(0.15)
        scene.desk.hear("停车场在哪", final: true)
        await scene.until("the answer") { scene.said == ["在左边"] }
        await scene.pause(0.3)
        scene.check("one answer", scene.said == ["在左边"])
        scene.end()
    }
    /// 嗯 and 好的 don't disturb the work.
    static func hums() async {
        let scene = Scene("hums")
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        scene.desk.answer = { turn, _ in turn < 4 ? [.step("scroll", #"{"direction":"down","amount":"page"}"#)] : [.step("reply", #"{"text":"找到了"}"#)] }
        await scene.start()
        scene.desk.hear("找到上周的账单", final: true)
        await scene.until("the first scroll") { scene.gestures.count == 1 }
        scene.desk.hear("嗯")
        scene.desk.hear("嗯。", final: true)
        await scene.until("the second") { scene.gestures.count == 2 }
        scene.desk.hear("好的。", final: true)
        await scene.until("the answer") { scene.said == ["找到了"] }
        scene.check("one request", scene.gestures.count == 4 && scene.desk.turns == 5 && !scene.desk.story(4).contains("stopped"))
        scene.check("counted", scene.call.counters["nod"] == 2 && scene.call.counters["held"] == nil)
        scene.end()
    }
    /// Steps wait while somebody talks. Words for somebody else give the work back.
    static func resumes() async {
        let scene = Scene("resumes")
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        scene.desk.answer = { _, desk in
            let request = desk.request(desk.asked.count - 1)
            if request.contains("晚饭") { return [.step("ignore", "{}")] }
            return request.contains("carry on") ? [.step("reply", #"{"text":"订好了"}"#)] : [.step("tap", #"{"target":"下一步","x":500,"y":\#(100 + 90 * desk.asked.count)}"#)]
        }
        await scene.start()
        scene.desk.hear("订一张去上海的票", final: true)
        await scene.until("two taps") { scene.gestures.count == 2 }
        scene.desk.hear("晚饭")
        await scene.pause(0.12)
        let done = scene.gestures.count
        await scene.pause(0.35)
        scene.check("steps wait", scene.gestures.count == done && scene.call.counters["held"] == 1)
        scene.desk.hear("晚饭你先吃吧", final: true)
        await scene.until("the work goes on") { scene.said == ["订好了"] }
        let last = scene.desk.asked.count - 1
        scene.check("carries on", scene.desk.request(last).contains("carry on with the earlier request") && scene.desk.request(last).contains("订一张去上海的票") && scene.call.counters["resumed"] == 1)
        scene.end()
    }
    /// A tap that does nothing gets a red cross, then a warning and a second thought.
    static func circles() async {
        let scene = Scene("circles")
        scene.desk.answer = { turn, _ in turn == 3 ? [.fail(400)] : turn < 5 ? [.step("tap", #"{"target":"登录","x":250,"y":600}"#)] : [.step("reply", #"{"text":"按钮没有反应"}"#)] }
        await scene.start()
        scene.desk.hear("登录一下", final: true)
        await scene.until("the answer", 12) { scene.said == ["按钮没有反应"] }
        scene.check("no cross at first", scene.desk.note(0).contains("cross none"))
        scene.check("cross", scene.desk.note(1).contains("cross 0.25 0.60") && scene.desk.note(1).contains("The red cross isn't part of the screen"))
        func effort(_ index: Int) -> String? { (scene.desk.asked[index]["reasoning"] as? [String: Any])?["effort"] as? String }
        scene.check("warned", scene.desk.note(3).contains("same thing three times") && effort(2) == "low" && effort(3) == "medium")
        // A model that turns that down is asked again as before, and still knows.
        scene.check("falls back", scene.desk.note(4).contains("same thing three times") && effort(4) == "low")
        scene.end()
    }
    /// Words that rest are thought about before the recognizer is sure. The phone waits for it.
    static func lull() async {
        let scene = Scene("lull")
        scene.desk.answer = { _, _ in [.step("tap", #"{"target":"天气","x":500,"y":300}"#), .step("reply", #"{"text":"晴天"}"#)] }
        await scene.start()
        scene.desk.hear("明天天气怎么样", finished: 0.2)
        await scene.until("a request ahead") { scene.desk.asked.count == 1 }
        await scene.pause(0.3)
        scene.check("nothing yet", scene.gestures.isEmpty && scene.said.isEmpty)
        scene.desk.hear("明天天气怎么样？", final: true)
        // Its answer was ready, so nothing is asked again.
        await scene.until("the tap") { !scene.gestures.isEmpty }
        scene.check("no second request", scene.desk.asked.count == 1)
        await scene.until("the answer") { scene.said == ["晴天"] }
        scene.check("asked once", scene.desk.request(0).contains("明天天气怎么样") && scene.call.counters["lull"] == 1)
        // More words make it another request. Nothing of the first is done.
        let taps = scene.gestures.count, asked = scene.desk.asked.count
        scene.desk.hear("后天的呢", finished: 0.2)
        await scene.until("another ahead") { scene.desk.asked.count == asked + 1 }
        scene.desk.hear("后天的呢算了看大后天的")
        await scene.pause(0.1)
        scene.check("dropped", scene.gestures.count == taps)
        scene.desk.hear("后天的呢，算了，看大后天的。", final: true)
        await scene.until("one more tap") { scene.said.count == 2 }
        scene.check("only the last", scene.gestures.count == taps + 1 && scene.desk.request(scene.desk.asked.count - 1).contains("大后天"))
        scene.end()
    }
    /// The answer that is being read out isn't a new request. A question is answered with 好的.
    static func echoes() async {
        let scene = Scene("echoes")
        scene.desk.answer = { turn, _ in turn == 0 ? [.step("reply", #"{"text":"已经给妈妈写好了消息，要发出去吗？"}"#)] : [.step("reply", #"{"text":"发了"}"#)] }
        await scene.start()
        scene.desk.hear("给妈妈写条消息", final: true)
        await scene.until("the question") { scene.said.count == 1 }
        scene.read("已经给妈妈写好了消息，要发出去吗？")
        scene.desk.hear("已经给妈妈写好")
        scene.desk.hear("已经给妈妈写好了消息", final: true)
        await scene.pause(0.4)
        scene.check("not heard", scene.desk.asked.count == 1 && scene.talks == 0)
        scene.silence()
        scene.desk.hear("好的", final: true)
        await scene.until("the answer") { scene.said.last == "发了" }
        scene.check("an answer", scene.desk.request(1).contains("好的"))
        scene.read("发了")
        scene.desk.hear("再给爸爸也发一条吧")
        await scene.until("the voice stops") { scene.talks > 0 }
        scene.end()
    }
    /// Whole commands need no model, in either language.
    static func instantly() async {
        let scene = Scene("instantly")
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        await scene.start()
        scene.desk.hear("往下", finished: 0.9)
        await scene.until("the scroll") { scene.gestures.count == 1 }
        scene.desk.hear("往下滑一下。", final: true)
        await scene.pause(0.2)
        // The same command in more and more words is still one.
        scene.desk.hear("返回", finished: 0.9)
        await scene.until("back") { scene.gestures.last == .back }
        await scene.pause(0.1)
        scene.desk.hear("返回上一", finished: 0.1)
        scene.desk.hear("返回上一页", finished: 0.9)
        await scene.pause(0.3)
        scene.desk.hear("返回上一页。", final: true)
        await scene.pause(0.2)
        scene.check("back once", scene.gestures.count == 2)
        scene.desk.hear("回到桌面", final: true)
        await scene.until("home") { scene.gestures.last == .home }
        scene.desk.hear("Open Maps.", final: true)
        await scene.until("Maps") { scene.gestures.last == .open("maps") }
        scene.check("once each, and no model", scene.gestures.count == 4 && scene.desk.asked.isEmpty)
        scene.end()
    }
    /// 往下滑 with a keyboard open: a finger that lands on it moves nothing.
    static func scrollsAboveKeys() async {
        let scene = Scene("scrollsAboveKeys")
        scene.shows = { if $0 == .higherDown { Scene.screen(4) } else { nil } }
        scene.desk.answer = { turn, _ in [turn == 0 ? .step("type_text", #"{"text":"晚安"}"#) : .step("reply", #"{"text":"写好了"}"#)] }
        await scene.start()
        scene.desk.hear("往下滑", final: true)
        await scene.until("the higher one") { scene.gestures == [.pageDown, .higherDown] }
        // Once it typed something, it knows where the keyboard is.
        scene.desk.hear("写晚安", final: true)
        await scene.until("the words") { scene.said == ["写好了"] }
        let count = scene.gestures.count
        scene.desk.hear("往下滑", final: true)
        await scene.pause(0.8)
        scene.check("only from above", scene.gestures.count == count + 1 && scene.gestures.last == .higherDown)
        // 停 right after the first one means no second one.
        scene.desk.hear("回到桌面", final: true)
        await scene.until("home") { scene.gestures.last == .home }
        await scene.pause(0.2)
        scene.desk.hear("往下滑", final: true)
        await scene.until("the first") { scene.gestures.last == .pageDown }
        scene.desk.hear("停", latest: "停")
        await scene.pause(0.8)
        scene.check("no second one", scene.gestures.last == .pageDown)
        scene.end()
    }
    /// A page with a video never rests, and is no reason to wait or to ask again.
    static func films() async {
        let scene = Scene("films")
        scene.desk.answer = { turn, _ in [turn < 4 ? .step("tap", "{\"target\":\"\(turn)\",\"x\":500,\"y\":\(300 + turn * 100)}") : .step("reply", #"{"text":"好了"}"#)] }
        await scene.start()
        // A third of the screen plays all the time.
        var frame = 0
        let film = Task { @MainActor in
            while !Task.isCancelled {
                frame += 1
                var cells = Scene.screen(1)
                for place in 0..<cells.count / 3 { cells[place] = UInt8((place / 48 * 11 + frame * 40) % 250) }
                scene.show(cells)
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
        await scene.pause(1.5)
        let start = LinkBox.clock
        scene.desk.hear("把这几个都点了", final: true)
        await scene.until("the end", 15) { scene.said == ["好了"] }
        film.cancel()
        scene.check("no more requests than steps", scene.desk.asked.count == 5)
        times.append(String(format: "films %.2fs, %d requests, %d restarts", LinkBox.clock - start, scene.desk.asked.count, scene.call.counters["restarted"] ?? 0))
        scene.end()
    }
    /// Beside a film, what a tap did still counts, however late it shows. Otherwise
    /// the model taps once more, and the cart holds two.
    static func cart() async {
        await withTaskGroup(of: Void.self) { group in
            for late in [0.3, 0.7, 1.0, 1.3] {
                group.addTask { @MainActor in
                    let scene = Scene("cart \(late)")
                    var badge = false, frame = 0
                    @MainActor func paint() {
                        frame += 1
                        var cells = Scene.screen(1)
                        for place in 0..<cells.count / 3 { cells[place] = UInt8((place / 48 * 11 + frame * 40) % 250) }
                        if badge { for place in 0..<6 { cells[90 * 48 + 40 + place] = 130 } }
                        // The first cell tells the model whether the badge is there.
                        cells[0] = badge ? 1 : 0
                        scene.show(cells)
                    }
                    let film = Task { @MainActor in while !Task.isCancelled { paint(); try? await Task.sleep(for: .milliseconds(40)) } }
                    scene.shows = { if case .tap = $0 { Task { @MainActor in await scene.pause(late); badge = true } }; return nil }
                    scene.desk.delay = 0.8
                    scene.desk.answer = { _, desk in
                        desk.note(desk.asked.count - 1).contains("cell 1 ") ? [.step("reply", #"{"text":"加好了"}"#)] : [.step("tap", #"{"target":"加入购物车","x":500,"y":900}"#)]
                    }
                    await scene.start()
                    await scene.pause(1.5)
                    scene.desk.hear("加到购物车", final: true)
                    await scene.until("the end", 12) { scene.said == ["加好了"] }
                    film.cancel()
                    scene.check("one in the cart", scene.gestures.count == 1)
                    scene.end()
                }
            }
        }
    }
    /// Typing that takes longer than a page needs to rest. What it finds comes after that.
    static func typesLong() async {
        let scene = Scene("typesLong")
        var page = Scene.screen(1)
        scene.takes = { $0.types ? 1.4 : 0.03 }
        scene.shows = { gesture in
            guard gesture.types else { return nil }
            Task { @MainActor in
                await scene.pause(0.3)
                for place in 20 * 48..<52 * 48 { page[place] = page[place] > 120 ? 20 : 220 }
                page[0] = 7
                scene.show(page)
            }
            page[60 * 48] = 0; page[60 * 48 + 1] = 0; page[60 * 48 + 2] = 0
            return page
        }
        scene.desk.delay = 0.6
        scene.desk.answer = { turn, desk in
            turn == 0 ? [.step("type_text", #"{"text":"a long search"}"#)] : [.step("reply", desk.note(desk.asked.count - 1).contains("cell 7 ") ? #"{"text":"找到了"}"# : #"{"text":"没有结果"}"#)]
        }
        await scene.start()
        scene.desk.hear("搜一下这个", final: true)
        await scene.until("the end") { !scene.said.isEmpty }
        scene.check("saw what it found", scene.said == ["找到了"])
        scene.end()
    }
    /// 往下滑 once, on a page that follows late, and after 返回 as far as it goes.
    static func scrollsOnce() async {
        let scene = Scene("scrollsOnce")
        var page = 1
        scene.shows = { gesture in
            guard gesture == .pageDown else { return nil }
            Task { @MainActor in await scene.pause(0.15); page += 1; scene.show(Scene.screen(page)) }
            return nil
        }
        scene.desk.answer = { turn, _ in [turn == 0 ? .step("type_text", #"{"text":"真好看"}"#) : .step("reply", #"{"text":"写好了，还需要别的吗？"}"#)] }
        await scene.start()
        scene.desk.hear("往下滑", final: true)
        await scene.pause(0.8)
        scene.check("one", scene.gestures == [.pageDown])
        scene.desk.hear("评论说真好看", final: true)
        await scene.until("the question") { scene.said.count == 1 }
        let asked = scene.desk.asked.count
        // A question holds back only what could answer it.
        scene.desk.hear("回到桌面", final: true)
        await scene.until("home") { scene.gestures.last == .home }
        scene.check("no model", scene.desk.asked.count == asked)
        scene.desk.answer = { turn, _ in [turn == asked ? .step("type_text", #"{"text":"真好看"}"#) : .step("reply", #"{"text":"写好了。"}"#)] }
        scene.desk.hear("再写一次", final: true)
        await scene.until("the words") { scene.said.count == 2 }
        scene.desk.hear("返回", final: true)
        await scene.until("back") { scene.gestures.last == .back }
        await scene.pause(0.2)
        scene.desk.hear("往下滑", final: true)
        await scene.until("far enough for a film") { scene.gestures.last == .pageDown }
        scene.end()
    }
    /// A finger that stays down, and a command that answers a question instead.
    static func holds() async {
        let scene = Scene("holds")
        scene.shows = { if case .hold = $0 { Scene.screen(3) } else { nil } }
        scene.desk.answer = { turn, _ in
            turn == 0 ? [.step("press_and_hold", #"{"target":"照片","x":500,"y":400}"#)] : turn == 1 ? [.step("reply", #"{"text":"要用哪个 App 发？"}"#)] : [.step("reply", #"{"text":"发好了"}"#)]
        }
        await scene.start()
        scene.desk.hear("把这张照片发给妈妈", final: true)
        await scene.until("the question") { scene.said == ["要用哪个 App 发？"] }
        scene.check("one long press", scene.gestures == [.hold(0.5, 0.4, Gesture.press)])
        // Opening it by itself would drop what it is for.
        scene.desk.hear("打开微信", finished: 0.9)
        scene.desk.hear("打开微信。", final: true)
        await scene.until("the end") { scene.said.last == "发好了" }
        scene.check("the model got the answer", scene.gestures.count == 1 && scene.desk.request(2).contains("打开微信"))
        // Without a question it is a command again.
        scene.desk.hear("回到桌面", final: true)
        await scene.until("home") { scene.gestures.last == .home }
        scene.check("no model", scene.desk.asked.count == 3)
        scene.end()
    }
    /// A language the recognizer turns down is left out, instead of ending the call.
    static func language() async {
        let scene = Scene("language") { $0.language = "zh" }
        scene.desk.refuses = { $0.contains("language_code") }
        await scene.start()
        scene.check("tried both", scene.desk.addresses.count == 2 && scene.desk.addresses[0].hasSuffix("&language_code=zh") && !scene.desk.addresses[1].contains("language_code"))
        // A line that only drops keeps the language.
        let other = Scene("language dropped") { $0.language = "zh" }
        await other.start()
        other.desk.push(#"{"message_type":"session_time_limit_exceeded"}"#)
        await other.until("a new line") { other.desk.addresses.count == 2 }
        other.check("same language", other.desk.addresses[1].hasSuffix("&language_code=zh"))
        other.end()
        scene.end()
    }
    /// A request the owner talks over leaves behind what was already done.
    static func tells() async {
        let scene = Scene("tells")
        scene.shows = { if case .paste = $0 { nil } else { Scene.screen(5) } }
        scene.desk.answer = { turn, _ in turn == 0 ? [.step("type_text", #"{"text":"晚安"}"#), .step("confirm", #"{"question":"要发送吗？"}"#)] : [.step("reply", #"{"text":"改好了"}"#)] }
        var asks = 0
        scene.call.onAsk = { _ in asks += 1; return true }
        await scene.start()
        scene.desk.hear("给他发晚安", final: true)
        await scene.until("the question") { asks == 1 }
        scene.desk.hear("改成早点睡", final: true)
        await scene.until("the answer") { scene.said == ["改好了"] }
        scene.check("knows what was done", scene.desk.story(1).contains(#"Already done since the last screen: type_text "晚安"."#))
        scene.end()
    }
    private static func scrolls(_ scene: Scene) async {
        var page = 0
        scene.shows = { _ in page += 1; return Scene.screen(page) }
        scene.desk.answer = { _, desk in desk.request(desk.asked.count - 1).contains("找") ? [.step("scroll", #"{"direction":"down","amount":"page"}"#)] : [.step("reply", #"{"text":"好"}"#)] }
        await scene.start()
        scene.desk.hear("找附近的餐厅", final: true)
        await scene.until("some scrolling") { scene.gestures.count >= 2 }
        scene.read("等一下，正在帮你找附近的餐厅")
    }
    /// 停 counts even when the recognizer mixes it with the voice, or ends in a sound.
    static func stopsOverVoice() async {
        for (index, words) in [["停", "停，帮你找附近的餐厅"], ["停", "嗯"], ["正在帮你找附近的停", "正在帮你找附近的餐厅停"], ["停", ""], ["停", "正在帮你找附近的餐厅"]].enumerated() {
            let scene = Scene("stopsOverVoice \(index)")
            await scrolls(scene)
            scene.desk.hear(words[0])
            await scene.until("the voice stops too") { scene.talks == 1 }
            let done = scene.gestures.count
            scene.desk.hear(words[1], final: true)
            await scene.until("the answer") { scene.said == ["Stopped."] }
            await scene.pause(0.6)
            scene.check("stays stopped", scene.gestures.count == done && scene.said == ["Stopped."])
            scene.end()
        }
    }
    /// The voice says 等一下 itself. That stops nothing, and neither does the rest.
    static func ownVoice() async {
        let scene = Scene("ownVoice")
        await scrolls(scene)
        scene.desk.hear("等一下")
        await scene.pause(0.1)
        scene.desk.hear("等一下正在帮你找")
        scene.desk.hear("等一下，正在帮你找附近的餐厅", final: true)
        let done = scene.gestures.count
        await scene.until("it goes on") { scene.gestures.count > done + 1 }
        scene.check("undisturbed", scene.call.counters["stopped"] == nil && scene.said.isEmpty && scene.talks == 0)
        scene.end()
    }
    /// After the voice, its own words are an answer. A guess at an echo leaves nothing behind.
    static func answers() async {
        let scene = Scene("answers")
        scene.desk.answer = { _, desk in [.step("reply", desk.request(desk.asked.count - 1).contains("李四") ? #"{"text":"发给李四了"}"# : #"{"text":"要发给张三还是李四？"}"#)] }
        await scene.start()
        scene.desk.hear("把照片发给他", final: true)
        await scene.until("the question") { scene.said.count == 1 }
        scene.read("要发给张三还是李四？")
        await scene.pause(0.1)
        scene.desk.hear("李四", finished: 0.1)
        scene.desk.hear("张三还是李四", final: true)
        await scene.pause(0.7)
        scene.check("only an echo", scene.desk.asked.count == 1 && scene.call.busyAt < LinkBox.clock - 0.3)
        scene.silence()
        await scene.pause(0.6)
        scene.desk.hear("李四")
        scene.desk.hear("李四。", final: true)
        await scene.until("the answer") { scene.said.last == "发给李四了" }
        scene.end()
    }
    /// 等一下 may begin a long sentence. Nobody is told that it stopped, and the request is served.
    static func changesMind() async {
        let scene = Scene("changesMind")
        await scrolls(scene)
        scene.voice = nil
        scene.desk.hear("等一下")
        await scene.pause(0.4)
        scene.check("stops at once", scene.call.counters["stopped"] == 1)
        scene.desk.hear("等一下，先别发", finished: 0.1)
        await scene.pause(2.4)
        scene.desk.hear("等一下，先别发，改成明天早上八点", finished: 0.8)
        await scene.pause(0.5)
        scene.check("no word of stopping", scene.said.isEmpty)
        scene.desk.hear("等一下，先别发，改成明天早上八点。", final: true)
        await scene.until("the answer") { scene.said == ["好"] }
        scene.end()
    }
    /// A yes by voice isn't a tap on Allow. A no keeps back everything sent with the question.
    static func refuses() async {
        let scene = Scene("refuses")
        scene.desk.answer = { turn, _ in turn == 0 ? [.step("confirm", #"{"question":"付款 25 元？"}"#), .step("tap", #"{"target":"付款","x":500,"y":800}"#)] : [.step("reply", #"{"text":"没有付款"}"#)] }
        var ask: OwnerAsk?
        scene.call.onAsk = { ask = $0; return true }
        await scene.start()
        scene.desk.hear("买这个", final: true)
        await scene.until("the question") { ask != nil }
        scene.desk.hear("好的", final: true)
        await scene.until("a hint") { scene.said == ["Tap Allow to go on."] }
        for yes in ["嗯，可以", "允许", "确认付款"] { scene.desk.hear(yes, final: true) }
        await scene.pause(0.3)
        scene.check("two hints, still open", scene.said.count == 2 && scene.gestures.isEmpty && scene.desk.asked.count == 1)
        scene.call.answer(ask!.id, false)
        await scene.until("the answer") { scene.said.last == "没有付款" }
        scene.check("nothing was paid", scene.gestures.isEmpty)
        scene.end()
    }
    /// A line that drops in the middle of a sentence leaves no work waiting for its end.
    static func drops() async {
        let scene = Scene("drops")
        await scene.start()
        scene.desk.hear("明天天气怎么样", finished: 0.9)
        await scene.until("a request ahead") { scene.desk.asked.count == 1 }
        scene.desk.push(#"{"message_type":"session_time_limit_exceeded"}"#)
        await scene.until("a new line") { scene.desk.addresses.count == 2 }
        await scene.pause(0.4)
        scene.check("idle", scene.call.busyAt < LinkBox.clock - 0.3 && scene.said.isEmpty)
        scene.desk.hear("后天呢", final: true)
        await scene.until("the answer") { scene.said == ["Done."] }
        // An app that was opened for the lost half doesn't count for the next sentence.
        scene.desk.hear("打开微信给")
        await scene.until("the app") { scene.gestures == [.open("微信")] }
        scene.desk.push(#"{"message_type":"session_time_limit_exceeded"}"#)
        await scene.until("another line") { scene.desk.addresses.count == 3 }
        await scene.pause(0.2)
        scene.desk.hear("打开微信", final: true)
        await scene.until("it is opened") { scene.gestures.count == 2 }
        scene.end()
    }
    /// A slip of the recognizer, or 十 for 10, doesn't make the voice an owner.
    static func badlyHeard() async {
        let scene = Scene("badlyHeard")
        await scrolls(scene)
        scene.desk.hear("正在帮您")
        scene.desk.hear("正在帮您找附近")
        scene.desk.hear("正在帮您找附近的餐厅", final: true)
        await scene.until("the echo is dropped") { scene.call.counters["echo"] == 1 }
        scene.read("已经找到 3 家餐厅")
        scene.desk.hear("已经找到三家餐厅", final: true)
        scene.desk.hear("已经找到三家灿", final: true)
        let done = scene.gestures.count
        await scene.until("it goes on") { scene.gestures.count > done + 1 }
        scene.check("undisturbed", scene.said.isEmpty && scene.talks == 0 && !scene.desk.request(scene.desk.asked.count - 1).contains("帮您"))
        scene.end()
    }
    /// An answer right behind the voice comes in one sentence with it. Only the answer counts.
    static func oneBreath() async {
        for (index, own) in ["好的", "不行", "发给爸爸", "小王"].enumerated() {
            let scene = Scene("oneBreath \(index)")
            scene.desk.answer = { turn, _ in [.step("reply", turn == 0 ? #"{"text":"已经给妈妈写好了消息，要发出去吗？"}"# : #"{"text":"知道了"}"#)] }
            await scene.start()
            scene.desk.hear("给妈妈写条消息", final: true)
            await scene.until("the question") { scene.said.count == 1 }
            scene.read("已经给妈妈写好了消息，要发出去吗？")
            scene.desk.hear("已经给妈妈写好了消息要发出去吗")
            scene.silence()
            await scene.pause(0.25)
            scene.desk.hear("已经给妈妈写好了消息，要发出去吗？" + own + "。", final: true)
            await scene.until("the answer") { scene.said.last == "知道了" }
            scene.check("only the answer", scene.desk.request(scene.desk.asked.count - 1) == "The owner says: " + own)
            scene.end()
        }
    }
    /// The words of the voice stay in a sentence that needs them, and an answer may
    /// repeat the first half of a question that is over.
    static func shares() async {
        for (index, (reply, own)) in [("闹钟定在早上七点。", "定在早上七点半"), ("要发给张三还是李四？", "发给张三")].enumerated() {
            let scene = Scene("shares \(index)")
            scene.desk.answer = { turn, _ in [.step("reply", turn == 0 ? "{\"text\":\"\(reply)\"}" : #"{"text":"知道了"}"#)] }
            await scene.start()
            scene.desk.hear("帮我办一件事", final: true)
            await scene.until("the reply") { scene.said.count == 1 }
            scene.read(reply)
            if index == 1 { scene.silence(); await scene.pause(0.05) }
            scene.desk.hear(own)
            await scene.pause(0.1)
            scene.desk.hear(own, final: true)
            await scene.until("the answer") { scene.said.last == "知道了" }
            scene.check("the whole sentence", scene.desk.request(scene.desk.asked.count - 1) == "The owner says: " + own)
            scene.end()
        }
    }
    /// A stop word that only silences the voice is no request, whatever it began with.
    static func hushes() async {
        for (index, words) in [["停", "停一", "停一下。"], ["不用", "不用", "不用了。"], ["Wait", "Wait a sec", "Wait a second."]].enumerated() {
            let scene = Scene("hushes \(index)")
            await scene.start()
            scene.read("明天白天多云，最高气温 23 度，傍晚可能有小雨。")
            scene.desk.hear(words[0], finished: index == 1 ? 0.6 : 0)
            await scene.pause(0.15)
            scene.desk.hear(words[1], finished: 0.6)
            await scene.pause(0.45)
            scene.desk.hear(words[2])
            // Before the sentence is over.
            await scene.until("the voice stops") { scene.talks > 0 }
            scene.desk.hear(words[2], final: true)
            await scene.pause(0.6)
            scene.check("quiet and idle", scene.voice?.ended != nil && scene.said.isEmpty && scene.call.busyAt < LinkBox.clock - 0.3)
            scene.end()
        }
    }
}
