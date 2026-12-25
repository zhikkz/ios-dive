import Foundation

/// The owner's own server: its address, what is sent there, what comes back, and
/// when a sentence this iPhone heard is over.
@main enum OwnChecks {
    static func main() {
        addresses()
        requests()
        replies()
        patience()
        turns()
        noise()
        print("Passed own addresses, requests, replies and sentences")
    }

    static func addresses() {
        func base(_ typed: String) -> String { (try? OwnServer.read(typed))?.base.absoluteString ?? "none" }
        for (typed, expected) in [
            ("http://192.168.1.20:11434/v1", "http://192.168.1.20:11434/v1"),
            ("192.168.1.20:11434", "http://192.168.1.20:11434/v1"),
            (" 192.168.1.20:1234/v1/ ", "http://192.168.1.20:1234/v1"),
            ("http://10.0.0.5:8000/v1/chat/completions", "http://10.0.0.5:8000/v1"),
            ("mac-studio.local:8080", "http://mac-studio.local:8080/v1"),
            ("nas:3000", "http://nas:3000/v1"),
            ("100.101.102.103:11434", "http://100.101.102.103:11434/v1"),
            ("http://[fd00::12]:8000", "http://[fd00::12]:8000/v1"),
            ("API.Example.com", "https://api.example.com/v1"),
            ("https://api.example.com", "https://api.example.com/v1"),
            ("https://api.example.com/compatible-mode/v1/", "https://api.example.com/compatible-mode/v1"),
            ("https://open.example.cn/api/paas/v4/chat/completions", "https://open.example.cn/api/paas/v4"),
            ("https://api.example.com/v1/models", "https://api.example.com/v1"),
            ("https：／／api。example。com／v1", "https://api.example.com/v1"),
            ("http://１９２.168.1.20：11434", "http://192.168.1.20:11434/v1"),
            ("https://192.168.1.20:8443/v1", "https://192.168.1.20:8443/v1"),
        ] { precondition(base(typed) == expected, "\(typed) became \(base(typed))") }
        func wrong(_ typed: String) -> OwnServer.Wrong? {
            do { _ = try OwnServer.read(typed); return nil } catch { return error as? OwnServer.Wrong }
        }
        // Over the internet nothing goes out unencrypted, however it is written.
        for open in ["http://api.example.com/v1", "http://8.8.8.8:8000", "http://172.32.0.1", "http://192.169.1.1", "http://100.128.0.1", "http://192.168.1.20.example.com", "http://10.0.0.1.nip.io", "http://[2001:db8::1]:80"] {
            precondition(wrong(open) == .open, "\(open) \(String(describing: wrong(open)))")
        }
        for here in ["localhost:11434", "http://127.0.0.1:1234/v1", "http://[::1]:8000", "0.0.0.0:8000", "https://localhost/v1"] { precondition(wrong(here) == .thisPhone, here) }
        for bad in ["", "   ", "http://", "ftp://192.168.1.2", "http://user:secret@192.168.1.2/v1", "https://api.example.com/v1?key=abc", "https://api.example.com/v1#x", "http://192.168.1.300", "http://192.168.1", "http://192.168.1.2:99999", "你好", "http://192.168.01.2", "http://3232235796", "http://0x0a000001.com/"] {
            precondition(wrong(bad) != nil, "took \(bad): \(base(bad))")
        }
        precondition(wrong("10.7.0.1:8000") == .tunnel && wrong("http://192.168.1.300") == .unreadable)
        let home = try! OwnServer.read("192.168.1.20:11434"), away = try! OwnServer.read("https://api.example.com")
        precondition(home.near && !away.near && home.host == "192.168.1.20:11434" && away.host == "api.example.com")
        precondition(home.address("chat/completions").absoluteString == "http://192.168.1.20:11434/v1/chat/completions")
        // Another port, scheme or name is another server for the key.
        precondition(Set(["192.168.1.20:11434", "192.168.1.20:1234", "https://192.168.1.20:11434", "192.168.1.21:11434"].map { try! OwnServer.read($0).origin }).count == 4)
        // OpenRouter is one address among others, and its own path is easily left out.
        for typed in ["openrouter.ai", "https://openrouter.ai/", "https://openrouter.ai/api", "openrouter.ai/v1", "https://openrouter.ai/api/v1/chat/completions", "OpenRouter.ai/api/v1/models"] {
            precondition(base(typed) == "https://openrouter.ai/api/v1" && (try! OwnServer.read(typed)) == .openRouter, "\(typed) became \(base(typed))")
        }
        precondition(OwnServer.openRouter.market && !away.market && !home.market && !(try! OwnServer.read("https://openrouter.ai.example.com")).market && wrong("http://openrouter.ai/api/v1") == .open)
        precondition(OwnServer.key(" Bearer abc-123\n") == "abc-123" && OwnServer.key("") == "" && OwnServer.key("a\nb: c") == nil && OwnServer.key("钥匙") == nil)
    }

    static func requests() {
        // The same text every time, or a server would read the manual again for each step.
        var once = Set<Data>()
        for _ in 0..<20 {
            let setup = RouterSetup(hands: RouterModel.tested[1], server: .openRouter)
            once.insert(try! setup.ask(setup.body([["role": "user", "content": "Open Maps"]], hands: setup.fitted, folds: false), key: nil, within: 60).httpBody!)
        }
        precondition(once.count == 1)
        let server = try! OwnServer.read("192.168.1.20:11434")
        var setup = RouterSetup(hands: .own("qwen/seer:32b", at: server), server: server)
        precondition(setup.hands.name == "seer:32b" && !setup.hands.pixels && RouterModel.own("gpt-9", at: server).pixels && !RouterModel.own("gpt-oss:20b", at: server).pixels)
        let messages: [[String: Any]] = [["role": "user", "content": "Open Maps"], ["role": "user", "content": [["type": "text", "text": "The screen now:"], ["type": "image_url", "image_url": ["url": "data:"]]] as [[String: Any]]]]
        let body = setup.body(messages, hands: setup.fitted, folds: false)
        precondition(Set(body.keys) == ["model", "stream", "temperature", "max_tokens", "tool_choice", "messages", "tools"], "\(body.keys)")
        // One message for what was asked and the picture.
        let sent = body["messages"] as! [[String: Any]]
        precondition(sent.count == 2 && sent[0]["content"] is String && (sent[1]["content"] as? [[String: Any]])?.count == 3)
        let request = try! setup.ask(body, key: "secret", within: 60)
        precondition(request.url?.absoluteString == "http://192.168.1.20:11434/v1/chat/completions" && request.value(forHTTPHeaderField: "Authorization") == "Bearer secret" && request.value(forHTTPHeaderField: "X-Title") == nil)
        precondition(setup.request("models", key: nil, within: 8).value(forHTTPHeaderField: "Authorization") == nil && setup.request("models", key: "", within: 8).value(forHTTPHeaderField: "Authorization") == nil)
        // What it turns down is left out, one thing at a time.
        precondition(server.after(400, "Unsupported parameter: 'max_tokens' is not supported with this model. Use 'max_completion_tokens' instead.")?.without == [.length])
        precondition(server.after(401, "max_tokens") == nil && server.after(400, "image input isn’t supported") == nil)
        let picky = server.after(400, "temperature does not support 0")!.after(422, "unknown field tool_choice")!.after(400, "max_tokens")!
        precondition(picky.after(400, "max_tokens") == nil)
        setup.server = picky
        let least = setup.options(for: setup.hands)
        precondition(least["temperature"] == nil && least["tool_choice"] == nil && least["max_tokens"] == nil && least["max_completion_tokens"] as? Int == 2048)
        // Thinking is only mentioned once its owner did, and JSON adds the rest.
        setup.tuning.thinking = .low
        setup.tuning.json = #"{"chat_template_kwargs": {"enable_thinking": false}, "stream": false}"#
        let own = setup.body([], hands: setup.hands, folds: false, think: true)
        precondition(own["reasoning_effort"] as? String == "medium" && own["chat_template_kwargs"] != nil && own["stream"] as? Bool == true && own["reasoning"] == nil)
        precondition(try! JSONDecoder().decode(RouterSetup.self, from: JSONEncoder().encode(setup)) == setup)
    }

    static func replies() {
        func read(_ lines: [String]) -> (text: String, calls: [Int: (id: String, name: String, arguments: String)]) {
            var reader = RouterReply(), text = "", calls = [Int: (id: String, name: String, arguments: String)]()
            for line in lines {
                guard let piece = try! reader.read(line) else { continue }
                text += piece.text ?? ""
                for call in piece.calls {
                    var one = calls[call.index] ?? ("", "", "")
                    if let id = call.id { one.id = id }
                    if let name = call.name { one.name += name }
                    one.arguments += call.arguments ?? ""
                    calls[call.index] = one
                }
            }
            return (text, calls)
        }
        func event(_ delta: String) -> String { #"data: {"choices":[{"delta":"# + delta + "}]}" }
        // The usual form, in pieces.
        let usual = read([": ping", "", event(#"{"role":"assistant","content":null}"#), event(#"{"tool_calls":[{"index":0,"id":"a","function":{"name":"tap","arguments":"{\"x\":"}}]}"#), event(#"{"tool_calls":[{"index":0,"function":{"arguments":"5}"}}]}"#), event(#"{"tool_calls":[{"index":1,"id":"b","function":{"name":"reply","arguments":"{}"}}]}"#), "data: [DONE]"])
        precondition(usual.calls.count == 2 && usual.calls[0]!.arguments == #"{"x":5}"# && usual.calls[1]!.name == "reply" && usual.text.isEmpty)
        // Without a space, without numbers, with an object for the arguments.
        let bare = read([#"data:{"choices":[{"delta":{"tool_calls":[{"function":{"name":"tap","arguments":{"x":5}}}]}}]}"#, event(#"{"tool_calls":[{"function":{"name":"reply","arguments":"{\"text\":"}}]}"#), event(#"{"tool_calls":[{"function":{"arguments":"\"ok\"}"}}]}"#)])
        precondition(bare.calls[0]!.arguments == #"{"x":5}"# && bare.calls[1]!.name == "reply" && bare.calls[1]!.arguments == #"{"text":"ok"}"#)
        // All at once, from a server that doesn't stream.
        precondition(read([#"{"choices":[{"message":{"content":"Hi","tool_calls":[{"id":"a","function":{"name":"tap","arguments":"{}"}}]}}]}"#]).calls[0]!.name == "tap")
        // Every step with the same number, a number below zero, and a name that comes with each part.
        let same = read([event(#"{"tool_calls":[{"index":0,"id":"a","function":{"name":"tap","arguments":"{}"}}]}"#), event(#"{"tool_calls":[{"index":0,"id":"b","function":{"name":"reply","arguments":"{"}}]}"#), event(#"{"tool_calls":[{"index":0,"function":{"arguments":"}"}}]}"#)])
        precondition(same.calls.count == 2 && same.calls[0]!.name == "tap" && same.calls[1]! == ("b", "reply", "{}"))
        let below = read([event(#"{"tool_calls":[{"index":-1,"function":{"name":"tap","arguments":"{}"}}]}"#), event(#"{"tool_calls":[{"index":3,"id":"x","function":{"name":"reply","arguments":"{}"}}]}"#)])
        precondition(below.calls.keys.sorted() == [0, 1])
        let often = read([event(#"{"tool_calls":[{"index":0,"id":"a","function":{"name":"tap","arguments":"{\"x\":"}}]}"#), event(#"{"tool_calls":[{"index":0,"id":"a","function":{"name":"tap","arguments":"5}"}}]}"#), event(#"{"tool_calls":[{"index":0,"id":"a","function":{"name":"tap","arguments":""}}]}"#)])
        precondition(often.calls.count == 1 && often.calls[0]! == ("a", "tap", #"{"x":5}"#))
        precondition(RouterReply.whole(#"{"text":"a"#) == "{}" && RouterReply.whole("") == "{}" && RouterReply.whole(#"{"x":5}"#) == #"{"x":5}"#)
        var ending = RouterReply()
        precondition((try! ending.read(#"data: {"choices":[{"delta":{},"finish_reason":"length"}]}"#))?.ended == "length")
        var reader = RouterReply()
        do { _ = try reader.read(#"data: {"error":{"message":"out of memory","code":"503"}}"#); preconditionFailure() } catch { precondition(error as? RouterReply.Broken == .init(status: 503, words: "out of memory")) }
        precondition((try? reader.read(#"data: {"error":null,"choices":[{"delta":{"content":"ok"}}]}"#))??.text == "ok")
        // Reasons, wherever they are.
        for body in [#"{"error":{"message":"no such model"}}"#, #"{"error":"no such model"}"#, #"{"detail":[{"msg":"no such model"}]}"#, #"{"message":"no such model"}"#, #"[{"error":{"message":"no such model"}}]"#] {
            precondition(OwnServer.reason(Data(body.utf8)) == "no such model", body)
        }
        precondition(OwnServer.reason(Data("<html>".utf8)).isEmpty)
        precondition(RouterReply.spoken("<think>Hm.</think>\n好了。") == "好了。" && RouterReply.spoken("<think>Hm.") == "" && RouterReply.spoken("Hm.</think>Done.") == "Done." && RouterReply.spoken(" Done. ") == "Done.")
    }

    /// What is worth asking again, and for how long.
    static func patience() {
        func lasts(_ own: Bool, _ status: Int?, late: Bool = false, after: Double? = nil, proven: Bool = false) -> (tries: Int, seconds: Double) {
            var patience = Patience(), now = 100.0, tries = 1
            if proven { patience.worked() }
            while let pause = patience.pause(own: own, status: status, after: after, late: late, at: now) { now += pause; tries += 1; precondition(tries < 200) }
            return (tries, now - 100)
        }
        for own in [true, false] {
            for status in [401, 402, 403] { precondition(lasts(own, status, proven: true).tries == 1) }
            precondition((85...100).contains(lasts(own, 503).seconds) && (85...115).contains(lasts(own, 429, after: 30).seconds))
            precondition((18...24).contains(lasts(own, nil).seconds) && lasts(own, 500).tries == 9)
        }
        precondition(lasts(true, nil, late: true).tries == 2)
        // A new request gets all of it again, however long ago the last one was.
        var again = Patience()
        precondition(again.pause(own: true, status: 503, at: 0) != nil)
        again.begin()
        precondition(again.pause(own: true, status: 503, at: 500) != nil && again.waited(at: 510) == 10)
        // Used-up credit doesn't come back by waiting. Too many requests do pass.
        for (words, status) in [(#"{"error":{"message":"You exceeded your current quota, please check your plan and billing details.","code":"insufficient_quota"}}"#, 402), (#"{"error":{"message":"You exceeded your current quota, please check your plan and billing details. Please retry in 36.2s."}}"#, 429),
                                (#"{"error":{"message":"Rate limit reached. Please try again in 6s."}}"#, 429), (#"{"error":{"message":"账户余额不足"}}"#, 402), ("", 429)] { precondition(OwnServer.meant(429, Data(words.utf8)) == status, words) }
        precondition(OwnServer.meant(500, Data("billing".utf8)) == 500)
        precondition(lasts(true, 400).tries == 1 && lasts(true, 404).tries == 1 && lasts(true, 400, proven: true).tries == 4 && lasts(false, 400).tries == 9)
    }

    /// A quiet room, and a car: a voice is what is louder than usual there.
    static func noise() {
        func heard(_ room: Int32, _ voice: Int32, silent: Int32 = 20) -> (alone: Int, spoken: Int) {
            var noise = RoomNoise(), alone = 0, spoken = 0, at = 100.0
            for index in 0..<1000 {
                // Six seconds of the room, then words with short gaps.
                let speaks = index >= 600 && index % 40 < 30, loud = noise.rises(speaks ? max(voice, room) : room + Int32(index % 7) * silent, at: at)
                if index > 480, index < 600, loud { alone += 1 }
                if speaks, loud { spoken += 1 }
                at += 0.01
            }
            return (alone, spoken)
        }
        let quiet = heard(60, 6000), car = heard(2200, 9000), softly = heard(60, 1000)
        precondition(quiet == (0, 300) && car == (0, 300) && softly == (0, 300), "\(quiet) \(car) \(softly)")
    }

    static func turns() {
        // 打开微信, a breath, and done. Nobody waits longer than needed.
        var turn = SpeechTurn()
        precondition(turn.step(at: 1, loud: 0, sound: 0.5) == .wait)
        precondition(turn.hear("打开", final: false, from: 0.6, through: 1, at: 1) && !turn.hear("打开", final: false, from: 0.7, through: 1.1, at: 1.1) && turn.hear("打开微信", final: false, from: 1, through: 1.4, at: 1.5))
        precondition(turn.step(at: 1.8, loud: 1.45, sound: 1.8) == .wait)
        precondition(turn.step(at: 2.06, loud: 1.45, sound: 2) == .settle(through: 2) && turn.step(at: 2.1, loud: 1.45, sound: 2.1) == .wait)
        // The last words come with the answer.
        precondition(turn.hear("打开微信。", final: true, from: 1.5, through: 1.9, at: 2.15))
        turn.answered(through: 2, at: 2.16)
        precondition(turn.step(at: 2.2, loud: 1.45, sound: 2.2) == .wait && turn.step(at: 2.3, loud: 1.45, sound: 2.3) == .done("打开微信。"))
        // What still arrives about it is old, and the next sentence begins empty.
        precondition(!turn.hear("微信", final: true, from: 1.6, through: 2, at: 2.4) && turn.words.isEmpty)
        precondition(turn.hear("停", final: false, from: 2.6, through: 3, at: 3) && turn.words == "停")
        // An unfinished sentence gets more time.
        var open = SpeechTurn()
        _ = open.hear("打开微信给", final: false, from: 0.6, through: 1, at: 1)
        precondition(open.step(at: 1.9, loud: 1, sound: 1.9) == .wait && open.step(at: 2.25, loud: 1, sound: 2.2) == .settle(through: 2.2))
        // Without an answer it goes on by itself. Several phrases are one sentence.
        precondition(open.step(at: 3, loud: 1, sound: 3) == .wait && open.step(at: 3.8, loud: 1, sound: 3.8) == .done("打开微信给"))
        var long = SpeechTurn()
        _ = long.hear("打开地图，", final: true, from: 0.6, through: 1, at: 1)
        _ = long.hear("搜咖啡", final: false, from: 1.6, through: 2, at: 2)
        precondition(long.words == "打开地图，搜咖啡")
        // Loud all the time: only the words can tell.
        precondition(long.step(at: 3.5, loud: 3.5, sound: 3.5) == .wait && long.step(at: 3.85, loud: 3.85, sound: 3.8) == .settle(through: 3.8))
        // The recognizer took its guess back. That is the end of it, once.
        var none = SpeechTurn()
        _ = none.hear("帮我看看", final: false, from: 0.5, through: 1, at: 1)
        precondition(none.hear("", final: false, from: 0.5, through: 1.2, at: 1.3) && none.step(at: 1.5, loud: 1, sound: 1.5) == .wait)
        precondition(none.step(at: 1.95, loud: 1, sound: 1.9) == .done("") && none.step(at: 9, loud: 1, sound: 9) == .wait)
        // A late answer about the last sentence says nothing about this one.
        var late = SpeechTurn()
        _ = late.hear("打开微信", final: false, from: 0.5, through: 1, at: 1)
        precondition(late.step(at: 1.8, loud: 1, sound: 1.8) == .settle(through: 1.8) && late.step(at: 3.35, loud: 1, sound: 3.3) == .done("打开微信"))
        _ = late.hear("给老婆", final: false, from: 3, through: 3.5, at: 3.6)
        precondition(late.step(at: 4.3, loud: 3.5, sound: 4.3) == .settle(through: 4.3))
        late.answered(through: 1.8, at: 4.35)
        precondition(late.step(at: 4.5, loud: 3.5, sound: 4.5) == .wait && late.hear("给老婆发消息", final: true, from: 3, through: 4.2, at: 4.6))
        late.answered(through: 4.3, at: 4.6)
        precondition(late.step(at: 4.75, loud: 3.5, sound: 4.7) == .done("给老婆发消息"))
        // Words after the end belong to the next sentence, and only to that.
        var next = SpeechTurn()
        _ = next.hear("打开微信", final: false, from: 0.5, through: 1, at: 1)
        precondition(next.step(at: 1.7, loud: 1, sound: 1.7) == .settle(through: 1.7) && next.hear("打开微信。", final: true, from: 0.5, through: 1.6, at: 1.8))
        precondition(!next.hear("停", final: false, from: 1.9, through: 2.3, at: 1.85) && next.latest == "打开微信。")
        next.answered(through: 1.7, at: 1.8)
        precondition(next.step(at: 1.95, loud: 1.9, sound: 2.3) == .done("打开微信。") && next.words == "停" && next.latest == "停")
        // Somebody who never pauses.
        var endless = SpeechTurn(), ended = [String]()
        for index in 0..<120 {
            let at = Double(index) * 0.5
            _ = endless.hear("新闻\(index)，", final: true, from: at, through: at + 0.5, at: at + 0.5)
            if case .done(let text) = endless.step(at: at + 0.5, loud: at + 0.5, sound: at + 0.5) { ended.append(text) }
        }
        precondition(ended.count == 2 && ended[0].hasPrefix("新闻0，") && ended[1].hasPrefix("新闻41，") && endless.latest == "新闻119，", "\(ended.map(\.count))")
        for (wanted, preferred, names) in [
            (nil, ["zh-Hans-CN", "en-CN"], ["zh-Hans-CN", "zh-CN"]), ("zh", ["en-US", "zh-Hant-TW"], ["zh-Hant-TW", "zh-TW"]), ("en", ["zh-Hans-CN", "en-GB"], ["en-GB", "en-US"]),
            ("zh", ["en-US"], ["zh", "zh-CN"]), (nil, [], ["en-US"]), (nil, ["yue-Hant-HK"], ["yue-Hant-HK", "yue-CN", "zh-HK"]), (nil, ["fr-CA"], ["fr-CA", "fr"]),
        ] as [(String?, [String], [String])] { precondition(SpeechTurn.languages(wanted, preferred: preferred) == names, "\(names)") }
    }
}
