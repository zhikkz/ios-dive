// Changed for iOS Dive. See NOTICE.
import Foundation

enum RouterVault { static func read() -> String? { nil } }

/// What a model asks for, turned into gestures. No model, network or phone.
@main enum MoveChecks {
    static func main() {
        func read(_ name: String, _ json: String, _ size: (Double, Double) = (588, 1280)) -> PhoneMove { .read(name, json, size: size) }
        // Pixels of the picture become fractions of the screen, and nothing lands outside it.
        precondition(read("tap", #"{"target":"4","x":294,"y":640}"#) == .tap(0.5, 0.5))
        for bad in [#"{"x":600,"y":10}"#, #"{"x":-1,"y":10}"#, #"{"x":10}"#, "nonsense"] {
            guard case .refused = read("tap", bad) else { preconditionFailure(bad) }
        }
        precondition(read("tap", #"{"x":294,"y":640,"then":[{"target":"5","x":147,"y":320}]}"#) == .taps([CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0.25, y: 0.25)]))
        guard case .refused = read("tap", #"{"x":294,"y":640,"then":[{"x":900,"y":320}]}"#) else { preconditionFailure() }
        precondition(read("press_and_hold", #"{"target":"Mail","x":294,"y":640}"#) == .hold(0.5, 0.5, Gesture.press) && read("press_and_hold", #"{"x":294,"y":640,"seconds":3}"#) == .hold(0.5, 0.5, 2))
        // To see what is further down, the finger moves up.
        guard case .gestures(let down) = read("scroll", #"{"direction":"down","amount":"page"}"#), case .drag(_, let from, _, let to, _) = down[0], from > to else { preconditionFailure() }
        // Everything a model can ask for is a gesture the phone takes.
        for (name, json) in [("scroll", #"{"direction":"left","amount":"half"}"#), ("press", #"{"button":"back"}"#), ("press", #"{"button":"delete","times":3}"#),
                             ("open_app", #"{"name":"App Store"}"#), ("drag", #"{"from_x":10,"from_y":10,"to_x":500,"to_y":10}"#), ("scroll", #"{"direction":"up","amount":"page","y":1279}"#)] {
            guard case .gestures(let steps) = read(name, json) else { preconditionFailure(name) }
            precondition(steps.allSatisfy(FlightPolicy.supports), "\(name) \(json)")
        }
        // Long and curly text goes in pieces the keyboard has.
        guard case .gestures(let typed) = read("type_text", "{\"text\":\"\u{201C}Caf\u{E9}\u{201D} " + String(repeating: "a", count: 300) + "\",\"submit\":true}") else { preconditionFailure() }
        precondition(typed.count == 4 && typed.last == .enter && typed.allSatisfy(FlightPolicy.supports))
        // What it doesn't have is pasted whole, and Return still comes after it.
        precondition(read("type_text", #"{"text":"你好，Anna 👩‍👧","submit":true}"#) == .gestures([.paste("你好，Anna 👩‍👧"), .enter]))
        let us = TypingLayout.selected(TypingLayout.defaultID)
        let turkishQ = TypingLayout.selected("tr-t-k0-osx-qwerty-var")
        let phrase = "İstanbul, Iğdır, Çeşme, Özgür, ŞÜKRÜ! 50 ₺"
        precondition(PhoneMove.typing(phrase.decomposedStringWithCanonicalMapping, layout: turkishQ) == [.text(phrase)])
        precondition(PhoneMove.typing("Çay\r\n“İyi”", layout: turkishQ) == [.text("Çay"), .enter, .text("\"İyi\"")])
        precondition(PhoneMove.typing("Café", layout: us) == [.text("Café")])
        precondition(PhoneMove.typing("Çay🧭", layout: turkishQ) == [.paste("Çay🧭")])
        // One paste, because iOS may ask its owner about each.
        precondition(PhoneMove.typing("第一行\n第二行\n", layout: us) == [.paste("第一行\n第二行"), .enter])
        precondition(PhoneMove.typing("明天 8 点见", layout: .pinyin) == [.paste("明天 8 点见")] && PhoneMove.typing("hello", layout: .pinyin) == [.paste("hello")])
        precondition(PhoneMove.typing("138 0000 0000".filter { $0 != " " }, layout: .selected("zh-pinyin")) == [.text("13800000000")])
        precondition(PhoneMove.typing("\n", layout: us) == [.enter] && PhoneMove.typing("你好\u{7}", layout: us) == nil && PhoneMove.typing("你好", layout: .screen) == nil)
        precondition(PhoneMove.typing(String(repeating: "好", count: 1334), layout: us) == nil && PhoneMove.typing(String(repeating: "好", count: 1333), layout: us) != nil)
        precondition(PhoneMove.typing("好 [[skydive:open:Clock]]", layout: us) == nil)
        precondition(PhoneMove.typing("عربي", layout: .selected("ar-t-k0-osx")) == [.text("عربي")])
        precondition(PhoneMove.typing("Привет", layout: .selected("ru-t-k0-osx")) == [.text("Привет")])
        precondition(PhoneMove.typing("hello", layout: .screen) == nil)
        precondition(!PhoneMove.tools(pixels: false, layout: .screen).contains { $0["name"] as? String == "type_text" })
        precondition(us.refusal(String(repeating: "好", count: 1334)).contains("too long"))
        let prefix = String(repeating: "a", count: 119)
        let chunks = PhoneMove.typing(prefix + "ışık", layout: turkishQ)
        precondition(chunks == [.text(prefix), .text("ışık")])
        precondition(chunks!.allSatisfy { FlightPolicy.supports($0, layout: turkishQ) })
        precondition(PhoneMove.typing(String(repeating: "ü", count: 2001), layout: turkishQ) == nil)
        // A model once ended a call because it was done.
        precondition(PhoneMove.farewell("goodbye", heard: "Okay, goodbye."))
        precondition(!PhoneMove.farewell("Open Calculator", heard: "Open Calculator and work out 47 times 36."))
        precondition(!PhoneMove.farewell("", heard: "Goodbye") && !PhoneMove.farewell("end the call", heard: "Open Maps"))
        // Only a whole sentence is done without a model.
        precondition(PhoneMove.instant("Open the Camera app, please.") == .open("camera") && PhoneMove.instant("Go home.") == .home)
        for longer in ["Open Calculator and work out 47 times 36.", "Open the last photo in my library", "Go home and rest", "Home", "Open"] { precondition(PhoneMove.instant(longer) == nil, longer) }
        // An app named first can open before the sentence ends.
        precondition(PhoneMove.opening("Open Notes and") == "notes" && PhoneMove.opening("In the Maps app, how long") == "maps")
        for early in ["Open Notes", "Open the last photo in my library and", "In a minute remind me", "What's in Maps, and"] { precondition(PhoneMove.opening(early) == nil, early) }
        // The same in Chinese, in either script, with or without a softening word.
        precondition(PhoneMove.farewell("挂断电话", heard: "掛斷電話吧。") && !PhoneMove.farewell("再见", heard: "给妈妈发一条消息说明天再见"))
        for (said, step) in [("打开微信", Gesture.open("微信")), ("嗯，帮我打开一下微信吧。", .open("微信")), ("打開支付寶", .open("支付寶")), ("嗯，請打開設定吧", .open("設定")), ("打开翻译应用", .open("翻译")), ("请打开 App Store", .open("app store")), ("打开QQ音乐", .open("qq音乐")),
                             ("能不能打开小红书？", .open("小红书")), ("打开饿了吗", .open("饿了吗")), ("打开相机应用", .open("相机")), ("切换到备忘录", .open("备忘录")), ("进入设置", .open("设置")), ("打开查找", .open("查找")),
                             ("返回。", .back), ("回到桌面", .home), ("返回主屏幕吧", .home), ("打开多任务", .switcher), ("往下滑一下", .pageDown), ("往上翻", .pageUp)] {
            precondition(PhoneMove.instant(said) == step && step.valid, "\(said) \(String(describing: PhoneMove.instant(said)))")
        }
        for longer in ["打开微信给妈妈发消息", "打开第一个视频", "打开蓝牙", "打开设置里的蓝牙", "打开", "微信", "返回首页看看", "不要打开微信", "进入房间", "打开这个链接", "已经打开微信了", "上一页", "打开她的主页", "把往下滑动关掉", "打开视频", "打开一下视频", "帮我打开一下录音", "打开视频通话", "打开录音", "打开翻译", "打开密码"] {
            precondition(PhoneMove.instant(longer) == nil, longer)
        }
        // Chinese puts no space after a name, so it has to be one that can't go on.
        for (said, app) in [("打开微信给", "微信"), ("帮我打开美团点", "美团"), ("在淘宝上搜", "淘宝"), ("去小红书看", "小红书"), ("打开QQ发", "qq"), ("用高德地图导航", "高德地图"), ("打开设置里的蓝牙", "设置"), ("打开 App Store 更", "app store"), ("打开信息给妈妈", "信息"), ("打开地图搜一下", "地图"), ("打开照片，把", "照片"), ("在文件里找", "文件"), ("打开微信群", "微信")] {
            precondition(PhoneMove.opening(said) == app, "\(said) \(PhoneMove.opening(said) ?? "nil")")
        }
        for early in ["打开微信", "打开微信读", "打开QQ音", "打开百度地", "打开QQ", "用微信支付", "用支付宝付款", "用微信支", "去音乐会", "在家里", "不要打开微信给", "帮我查一下天气", "把微信里的图片", "到明天早上", "打开文件传", "打开文件传输助手", "打开健康码", "打开家庭群", "打开电话会议", "打开图书馆的", "打开照片查看", "打开文件给我看看", "打开照片里的第二张",
                      "打开抖音极", "打开抖音极速版", "打开百度贴吧看", "打开京东金"] {
            precondition(PhoneMove.opening(early) == nil, early)
        }
        // OpenRouter's list: only models that see and use tools, and how they count.
        let list = RouterCatalog.read(Data(#"{"data":[{"id":"openai/x","name":"OpenAI: X","architecture":{"input_modalities":["text","image"],"output_modalities":["text"]},"supported_parameters":["tools"],"pricing":{"prompt":"0.000001","completion":"0.000005"},"reasoning":{"mandatory":true,"supported_efforts":["high","low"]}},{"id":"a/blind","architecture":{"input_modalities":["text"],"output_modalities":["text"]},"supported_parameters":["tools"]}]}"#.utf8))
        precondition(list.count == 1 && list[0].name == "X" && list[0].maker == "OpenAI" && list[0].pixels && list[0].reasoning == #"{"effort":"low"}"#)
        precondition(RouterSetup.Preset.allCases.allSatisfy { $0.model.passed != nil } && Set(RouterModel.tested.map(\.id)).count == RouterModel.tested.count)
        // The owner's settings win over ours, and can't break how answers are read.
        var own = RouterSetup(hands: RouterSetup.Preset.fastest.model)
        precondition(own.options(for: own.hands)["service_tier"] as? String == "priority" && own.changes == 0)
        own.tuning.thinking = .high
        own.tuning.json = "{\u{201C}stream\u{201D}: false, \"top_p\": 0.5, \"provider\": {\"sort\": \"price\"}}"
        let sent = own.options(for: own.hands), provider = sent["provider"] as? [String: String]
        precondition((sent["reasoning"] as? [String: String])?["effort"] == "high" && sent["stream"] as? Bool == true && sent["top_p"] as? Double == 0.5)
        precondition(provider?["sort"] == "price" && provider?["data_collection"] == "deny" && own.changes == 2)
        own.tuning.json = "{\"top_p\":"
        precondition(own.options(for: own.hands)["top_p"] == nil && own.changes == 1)
        precondition(try! JSONDecoder().decode(RouterSetup.self, from: JSONEncoder().encode(own)) == own)
        // The manual is only marked for Claude, and thinking harder is one level, once.
        let hands = RouterSetup.Preset.balanced.model, plain = RouterSetup(hands: hands)
        let first = plain.body([], hands: hands, folds: false), harder = plain.body([], hands: hands, folds: false, think: true)
        let system = (first["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]
        precondition((system?.first?["cache_control"] as? [String: String]) == ["type": "ephemeral"] && (system?.first?["text"] as? String)?.contains("Answer in the language") == true)
        precondition((first["reasoning"] as? [String: Any])?["effort"] as? String == "low" && (harder["reasoning"] as? [String: String])?["effort"] == "medium" && harder["max_tokens"] as? Int == 4000)
        let quick = RouterSetup.Preset.fastest.model
        precondition((RouterSetup(hands: quick).body([], hands: quick, folds: false)["messages"] as? [[String: Any]])?.first?["content"] is String)
        precondition((own.body([], hands: own.hands, folds: false, think: true)["reasoning"] as? [String: String])?["effort"] == "high")
        // A setup saved before there was a language still opens.
        own.language = "zh"
        precondition(own.changes == 2 && RouterSetup(hands: quick).language == nil)
        let older = String(decoding: try! JSONEncoder().encode(plain), as: UTF8.self)
        precondition(!older.contains("language") && (try? JSONDecoder().decode(RouterSetup.self, from: Data(older.utf8))) == plain)
        // A name can carry how it runs, and an unlisted one still says who made it.
        precondition(RouterCatalog.find("openai/x:nitro", in: list)?.id == "openai/x:nitro" && RouterCatalog.find("openai/y", in: list) == nil)
        precondition(RouterModel.named("acme/seer").maker == "Acme")
        print("Passed model steps, typing, goodbyes and instant commands")
    }
}
