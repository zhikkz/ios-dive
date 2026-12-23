import Foundation

/// The real loop between the owner's voice, the model and the phone, at its real
/// pace. Only the ends are made up. See CallDoubles.swift.
@MainActor final class Scene {
    let name: String, desk = Desk(), call: RouterCall, capture = PhoneCapture()
    var gestures = [Gesture](), said = [String](), talks = 0, steps = 0
    /// What the phone shows after a gesture. Nil when nothing changes.
    var shows: (Gesture) -> [UInt8]? = { _ in nil }
    private var line: Task<Void, Never>?, camera: Task<Void, Never>?

    static func screen(_ seed: Int) -> [UInt8] { (0..<48 * 96).map { UInt8(($0 / 48 + seed * 7) % 9 < 4 ? 200 : 60 + seed % 5) } }
    init(_ name: String, change: (inout RouterSetup) -> Void = { _ in }) {
        self.name = name
        var setup = RouterSetup(hands: RouterSetup.Preset.balanced.model)
        change(&setup)
        call = RouterCall(setup: setup)
        Desk.all[name] = desk
    }
    func show(_ cells: [UInt8]) { capture.latestFrame = CGImage(cells) }
    func start() async {
        show(Self.screen(0))
        camera = Task { while !Task.isCancelled { capture.lastFrameAt = LinkBox.clock; try? await Task.sleep(for: .milliseconds(15)) } }
        call.valid = { true }
        call.clear = { true }
        call.perform = { [unowned self] gesture in
            try? await Task.sleep(for: .milliseconds(30))
            gestures.append(gesture)
            if let next = shows(gesture) { show(next) }
            return true
        }
        call.onAnswer = { [unowned self] in said.append($0) }
        call.onTalk = { [unowned self] in talks += 1 }
        call.onStep = { [unowned self] _ in steps += 1 }
        var ready = false
        call.onConnected = { ready = true }
        line = Task { RouterVault.next = name; do { try await call.connect(account: GlideAccount(), capture: capture, earlier: nil) } catch { if !(error is CancellationError) { said.append("ended: \(error)") } } }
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
    static func main() async {
        SpeechChoice.aloud = true
        let start = LinkBox.clock
        let scenes: [@MainActor () async -> Void] = [sends, asksToPaste, stops, begins, hums, resumes, circles, lull, echoes, instantly, language, tells]
        await withTaskGroup(of: Void.self) { group in
            for scene in scenes { group.addTask { @MainActor in await scene() } }
        }
        precondition(LinkBox.clock - start < 30)
        print("Passed \(scenes.count) calls: Chinese typing, pasting that asks, stop words, hums, asides, circles, lulls, echoes, instant steps and languages")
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
        scene.check("two requests", scene.desk.asked.count == 2)
        scene.end()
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
        scene.check("one request", scene.gestures.count == 4 && scene.desk.asked.count == 5 && !scene.desk.story(4).contains("stopped"))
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
        await scene.until("the tap", 0.15) { !scene.gestures.isEmpty }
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
        scene.desk.hear("已经给妈妈写好")
        scene.desk.hear("已经给妈妈写好了消息", final: true)
        await scene.pause(0.4)
        scene.check("not heard", scene.desk.asked.count == 1 && scene.talks == 0)
        scene.desk.hear("好的", final: true)
        await scene.until("the answer") { scene.said.last == "发了" }
        scene.check("an answer", scene.desk.request(1).contains("好的"))
        scene.desk.hear("再给爸爸也发一条吧")
        await scene.until("the voice stops") { scene.talks > 0 }
        scene.end()
    }
    /// Whole commands need no model, in either language.
    static func instantly() async {
        let scene = Scene("instantly")
        await scene.start()
        scene.desk.hear("往下滑一下", finished: 0.9)
        await scene.until("the scroll") { scene.gestures.count == 1 }
        scene.desk.hear("往下滑一下。", final: true)
        await scene.pause(0.2)
        scene.desk.hear("回到桌面", final: true)
        await scene.until("home") { scene.gestures.last == .home }
        scene.desk.hear("Open Maps.", final: true)
        await scene.until("Maps") { scene.gestures.last == .open("maps") }
        scene.check("once each, and no model", scene.gestures.count == 3 && scene.desk.asked.isEmpty)
        scene.end()
    }
    /// A language the recognizer turns down is left out, instead of ending the call.
    static func language() async {
        let scene = Scene("language") { $0.language = "zh" }
        scene.desk.refuses = { $0.contains("language_code") }
        await scene.start()
        scene.check("tried both", scene.desk.addresses.count == 2 && scene.desk.addresses[0].hasSuffix("&language_code=zh") && !scene.desk.addresses[1].contains("language_code"))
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
}
