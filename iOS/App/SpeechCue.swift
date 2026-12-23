import Foundation

/// What short pieces of speech mean, before any model has to think about them.
/// Chinese has no spaces, ends many sentences with a softening word, and speech
/// recognition may write it in either script. Everything here works on words alone.
enum SpeechCue {
    // MARK: Comparing

    static func chinese(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) }
    }
    /// One script and one case, so two spellings of the same words compare equal.
    static func level(_ text: String) -> String {
        let lower = text.precomposedStringWithCompatibilityMapping.lowercased()
        guard chinese(lower) else { return lower }
        return lower.applyingTransform(StringTransform("Hant-Hans"), reverse: false) ?? lower
    }
    /// Letters and digits only.
    static func plain(_ text: String) -> String { String(level(text).filter { $0.isLetter || $0.isNumber }) }
    /// Without the words that only soften: 打开微信吧 asks for what 打开微信 does.
    static func core(_ text: String) -> String {
        var words = plain(text)
        while words.count > 1, let last = words.last, "吧啊呀呢哦噢呗哈啦嘛".contains(last) { words.removeLast() }
        return words
    }

    // MARK: Meaning

    private static let halts: Set<String> = [
        "停", "停下", "停下来", "停一下", "停止", "停手", "快停", "快停下", "先停", "先停下", "先停一下", "暂停", "暂停一下", "打住", "住手",
        "等等", "等一下", "等下", "等会", "等会儿", "等一等", "先等等", "先等一下", "慢着", "别", "别动", "别动了", "先别动", "先别", "别点", "别点了", "别弄了", "别搞了",
        "算了", "算了算了", "取消", "不用了", "不要", "不要了", "够了", "可以停了",
        "stop", "stopit", "stopthat", "stopnow", "pleasestop", "wait", "waitasecond", "waitaminute", "waitamoment", "holdon", "hangon", "holdit",
        "cancel", "cancelthat", "nevermind", "dont", "pause", "enough", "thatsenough",
    ]
    /// With more words after them these mean the opposite, or something else: 别停, 不要取消.
    private static let open: Set<String> = ["别", "不要", "先别", "取消", "dont", "cancel"]
    private static let hurry = ["快点", "赶紧", "赶快", "快", "先", "你", "那", "哎呀", "okay", "ok", "please", "no"]
    /// The whole utterance only says to stop, once or more: 快停下来, 等一下等一下.
    /// More than that is a new request.
    static func stops(_ text: String) -> Bool {
        var words = Substring(core(text))
        while words.count > 1, let first = words.first, hums.contains(first) { words.removeFirst() }
        if only(words, halts) { return true }
        for extra in hurry where words.hasPrefix(extra) && words.count > extra.count {
            if only(words.dropFirst(extra.count), halts) { return true }
        }
        return false
    }
    /// Made of nothing but these phrases, one after another.
    private static func only(_ words: Substring, _ phrases: Set<String>) -> Bool {
        if phrases.contains(String(words)) { return true }
        guard words.count > 1, words.count <= 40 else { return false }
        return (1..<words.count).contains { length in
            let first = String(words.prefix(length)), rest = words.dropFirst(length)
            guard phrases.contains(first) else { return false }
            // 别别别 is fine, 别停 isn't.
            if open.contains(first) { return rest.count % length == 0 && String(rest) == String(repeating: first, count: rest.count / length) }
            return only(rest, phrases)
        }
    }

    private static let hums = Set("嗯恩啊呃额哦噢喔唉哎欸诶喂呵嘿唔呀")
    private static let sounds: Set<String> = ["uh", "um", "umm", "hm", "hmm", "mm", "mhm", "ah", "oh", "er", "erm", "huh"]
    /// A sound people make while they think. It never asks for anything.
    static func hum(_ text: String) -> Bool {
        let words = plain(text)
        return words.isEmpty || words.allSatisfy(hums.contains) || sounds.contains(words)
    }
    private static let nods: Set<String> = [
        "好", "好的", "好好", "好好好", "好嘞", "行", "可以", "对", "对对", "对对对", "是", "是的", "没错", "没问题", "没事", "知道了", "明白", "明白了", "不错", "很好", "继续", "谢谢", "谢谢你",
        "ok", "okay", "yeah", "yep", "yes", "right", "sure", "good", "great", "nice", "cool", "goon", "thanks", "thankyou",
    ]
    /// Said to someone at work, these mean go on. They answer a question, though.
    static func nod(_ text: String) -> Bool {
        if hum(text) { return true }
        var words = Substring(core(text))
        while words.count > 1, let first = words.first, hums.contains(first) { words.removeFirst() }
        return only(words, nods)
    }

    private static let leads: Set<String> = [
        "你好", "你好帮我", "你好请帮我", "帮我", "帮我把", "帮我看", "帮我看看", "请帮我", "请帮我把", "请问", "我说", "我想", "我要", "我想要", "那个", "就是", "然后",
        "hey", "please", "canyou", "couldyou", "iwantto", "iwanna", "idlike", "idliketo",
    ]
    private static let hanging = ["把", "给", "和", "跟", "在", "到", "从", "对", "让", "用", "去", "的", "帮我", "然后", "还有", "以及", "一个", "关于"]
    private static let tails: Set<String> = ["and", "the", "a", "an", "to", "in", "on", "of", "for", "with", "from", "my", "then", "or", "about", "at"]
    /// A pause here is only for breath: 打开微信给… or "send it to…".
    static func unfinished(_ text: String) -> Bool {
        let words = plain(text)
        if words.count < 2 || leads.contains(words) || hanging.contains(where: words.hasSuffix) { return true }
        return text.lowercased().split { !$0.isLetter && !$0.isNumber }.last.map { tails.contains(String($0)) } ?? true
    }

    static func asks(_ text: String) -> Bool {
        var words = text.trimmingCharacters(in: .whitespacesAndNewlines)[...]
        while let last = words.last, "。.”\"’')）」 ".contains(last) { words = words.dropLast() }
        guard let last = words.last else { return false }
        return "?？吗么呢".contains(last)
    }

    // MARK: Echo

    /// How words compare to a reply that is being read out nearby.
    enum Echo: Equatable {
        /// The owner's own words.
        case none
        /// A few words of the reply. Too few to tell who said them.
        case unsure
        /// The microphone only heard the reply.
        case whole
        /// The owner talked over it, and this is what they said.
        case mixed(String)
    }
    /// Chinese characters, and whole words of languages with spaces.
    static func units(_ text: String) -> [String] {
        var found = [String](), word = ""
        for character in level(text) {
            if chinese(String(character)) {
                if !word.isEmpty { found.append(word); word = "" }
                found.append(String(character))
            } else if character.isLetter || character.isNumber { word.append(character) }
            else if !word.isEmpty, character != "'", character != "’" { found.append(word); word = "" }
        }
        return word.isEmpty ? found : found + [word]
    }
    private static let numbers = Set("零〇一二两三四五六七八九十百千万半0123456789".map(String.init)).union(["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "am", "pm"])

    /// Takes away every longer run of words that the reply has too. A slip of the
    /// recognizer may remain, but never a number: 八点 for 七点 is a correction.
    static func echo(_ heard: String, of reply: String) -> Echo {
        var rest = units(heard)
        let said = units(reply), signs = rest.contains(where: chinese), count = rest.count
        guard count > 0, !said.isEmpty else { return .none }
        let least = signs ? 4 : 2
        if count < least { return run(rest, said)?.count == count ? .unsure : .none }
        while let part = run(rest, said), part.count >= least { rest.replaceSubrange(part, with: ["\n"]) }
        rest.removeAll { $0 == "\n" }
        guard rest.count < count else { return .none }
        let words = rest.joined(separator: signs ? "" : " ")
        let slip = rest.count <= count / (signs ? 6 : 5) && !rest.contains { numbers.contains($0) || $0.contains(where: \.isNumber) }
        return rest.isEmpty || slip && !stops(words) ? .whole : .mixed(words)
    }
    /// The longest run of `words` that is also in `said`.
    private static func run(_ words: [String], _ said: [String]) -> Range<Int>? {
        var best = 0..<0, before = [Int](repeating: 0, count: said.count + 1)
        for (index, word) in words.enumerated() {
            var now = [Int](repeating: 0, count: said.count + 1)
            for (place, other) in said.enumerated() where word == other {
                now[place + 1] = before[place] + 1
                if now[place + 1] > best.count { best = index + 1 - now[place + 1]..<index + 1 }
            }
            before = now
        }
        return best.isEmpty ? nil : best
    }
    /// Enough words that somebody must really be talking.
    static func telling(_ heard: String) -> Bool { units(heard).count >= (chinese(heard) ? 4 : 2) }

    /// A name as it was heard, then in the other script. The phone may list it in either.
    static func spellings(_ name: String) -> [String] {
        guard chinese(name) else { return [name] }
        return ["Hant-Hans", "Hans-Hant"].reduce(into: [name]) { all, way in
            if let other = name.applyingTransform(StringTransform(way), reverse: false), !all.contains(other) { all.append(other) }
        }
    }

    // MARK: Voice

    /// The phone's Chinese voices speak three languages. Cantonese is only right
    /// for an owner who set it up.
    static func dialect(for home: String) -> String {
        if home.hasPrefix("yue") || home.hasSuffix("-HK") || home.hasSuffix("-MO") { return "zh-HK" }
        return home.hasPrefix("zh-Hant") || home.hasSuffix("-TW") ? "zh-TW" : "zh-CN"
    }
}

/// Whole Chinese sentences that mean exactly one step, and the app a longer one
/// begins with. Whatever doesn't fit goes to the model, so doubt costs nothing.
enum ChineseCue {
    private static let polite = ["那个", "那就", "那", "好的", "好", "麻烦你", "麻烦", "请你", "请", "能不能", "可不可以", "可以", "能", "你", "帮我", "帮忙", "给我", "替我", "现在", "马上", "快点", "赶紧", "直接"]
    private static let soft = ["谢谢你", "谢谢", "好不好", "可以吗", "行不行", "好吗", "行吗", "吗", "一下", "吧", "啊", "呀", "呢", "哦", "呗", "啦", "嘛"]
    private static let breaks = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)

    /// Without greetings and softeners. Spaces inside stay, because app names have them.
    private static func request(_ words: String, whole: Bool) -> String {
        var text = SpeechCue.level(words).trimmingCharacters(in: breaks)
        var again = true
        while again {
            again = false
            while let first = text.first, "嗯恩啊呃额哦唉哎欸诶喂".contains(first) { text.removeFirst(); text = text.trimmingCharacters(in: breaks) }
            for extra in polite where text.hasPrefix(extra) && text.count > extra.count {
                text = String(text.dropFirst(extra.count)).trimmingCharacters(in: breaks)
                again = true
                break
            }
            // Recognition likes to write 饿了么 as a question.
            guard whole, !text.hasSuffix("饿了吗") else { continue }
            for extra in soft where text.hasSuffix(extra) && text.count > extra.count {
                text = String(text.dropLast(extra.count)).trimmingCharacters(in: breaks)
                again = true
                break
            }
        }
        return text
    }

    private static let home: Set<String> = ["回主屏幕", "回到主屏幕", "返回主屏幕", "主屏幕", "回桌面", "回到桌面", "返回桌面", "退到桌面", "退回桌面", "去桌面", "桌面", "回主画面", "回到主画面"]
    private static let back: Set<String> = ["返回", "后退", "退回", "退回去", "回退", "往回", "返回上一页", "回到上一页", "回上一页", "退回上一页", "返回上一级", "返回上一层", "回上一级"]
    private static let down: Set<String> = ["往下", "往下滑", "往下滑动", "向下滑", "向下滑动", "下滑", "往下翻", "向下翻", "往下滚", "往下滚动", "向下滚动", "继续往下", "继续往下滑", "继续往下翻", "再往下", "再往下滑", "再往下翻", "往下看"]
    private static let up: Set<String> = ["往上", "往上滑", "往上滑动", "向上滑", "向上滑动", "上滑", "往上翻", "向上翻", "往上滚", "往上滚动", "向上滚动", "继续往上", "继续往上滑", "继续往上翻", "再往上", "再往上滑", "再往上翻", "往上看"]
    private static let switcher: Set<String> = ["多任务", "打开多任务", "打开后台", "app切换器", "打开app切换器", "应用切换器", "打开应用切换器"]
    private static let opens = ["切换到", "打开", "启动", "切到", "进入", "开一下"]

    static func instant(_ words: String) -> Gesture? {
        let text = request(words, whole: true), plain = SpeechCue.plain(text)
        if home.contains(plain) { return .home }
        if back.contains(plain) { return .back }
        if down.contains(plain) { return .drag(0.5, 0.72, 0.5, 0.28, 0.16) }
        if up.contains(plain) { return .drag(0.5, 0.28, 0.5, 0.72, 0.16) }
        if switcher.contains(plain) { return .switcher }
        guard let verb = opens.first(where: text.hasPrefix) else { return nil }
        guard let name = app(String(text.dropFirst(verb.count))) else { return nil }
        // 进入 is as often about a page or a room. Then the name has to be one of ours.
        guard verb != "进入" || known.contains(name) else { return nil }
        // The phone may list it the way it was said, such as 設定.
        let heard = words.precomposedStringWithCompatibilityMapping.lowercased(), level = SpeechCue.level(words)
        if heard.count == level.count, let place = level.range(of: name, options: .backwards) {
            return .open(String(heard.dropFirst(level.distance(from: level.startIndex, to: place.lowerBound)).prefix(name.count)))
        }
        return .open(name)
    }

    /// Parts of a longer request, or of something inside an app or in Settings.
    private static let inside = ["的", "这", "那", "第一", "第二", "第三", "第四", "第五", "最后", "上一", "下一", "里面", "并", "然后", "再", "给", "把", "帮", "和", "跟", "搜", "找", "发", "看看", "告诉",
                                 "蓝牙", "wifi", "无线", "热点", "飞行模式", "手电筒", "静音", "勿扰", "专注模式", "深色模式", "定位", "开关", "链接", "网页", "页面", "菜单", "文件夹", "图片", "视频号"]
    /// The names that contain one of those.
    private static let whole: Set<String> = ["发现", "查找", "搜狗", "搜狐", "搜狐视频", "搜狐新闻", "搜狗输入法", "和平精英", "和平营地", "找靓机"]
    /// Apps, but far more often something on the page. The model can see which.
    private static let things: Set<String> = ["视频", "视频通话", "录音", "提醒", "翻译", "密码", "提示", "电视", "健身", "手表"]
    private static func app(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: breaks)
        if things.contains(name) { return nil }
        for extra in ["一下", "我的", "手机上的", "手机里的"] where name.hasPrefix(extra) { name = String(name.dropFirst(extra.count)).trimmingCharacters(in: breaks) }
        for extra in ["app", "应用程序", "应用", "软件"] where name.hasSuffix(extra) && name.count > extra.count { name = String(name.dropLast(extra.count)).trimmingCharacters(in: breaks) }
        guard LaunchName.valid(name), name.count <= 14, name.split(separator: " ").count <= 3 else { return nil }
        guard whole.contains(name) || !inside.contains(where: name.contains) else { return nil }
        return name
    }

    /// Names that say by themselves where they end, since Chinese puts no space
    /// after them. The phone still checks that the app is there.
    static let known = [
        "微信", "微信读书", "企业微信", "qq", "qq音乐", "qq邮箱", "qq浏览器", "支付宝", "淘宝", "天猫", "京东", "拼多多", "闲鱼", "唯品会", "抖音", "快手", "小红书", "微博", "知乎", "豆瓣",
        "哔哩哔哩", "b站", "百度", "百度地图", "百度网盘", "高德地图", "高德", "腾讯地图", "腾讯会议", "腾讯视频", "腾讯新闻", "爱奇艺", "优酷", "芒果tv", "西瓜视频", "今日头条",
        "美团", "美团外卖", "大众点评", "饿了么", "滴滴出行", "滴滴", "哈啰", "携程", "去哪儿", "飞猪", "铁路12306", "12306", "网易云音乐", "酷狗音乐", "钉钉", "飞书", "招商银行",
        "设置", "相机", "照片", "相册", "信息", "短信", "电话", "邮件", "时钟", "闹钟", "计算器", "日历", "提醒事项", "备忘录", "地图", "天气", "股市", "健康", "音乐", "播客", "文件", "钱包", "家庭",
        "指南针", "语音备忘录", "翻译", "快捷指令", "图书", "通讯录", "查找", "app store", "应用商店", "safari", "浏览器", "chrome", "chatgpt", "豆包", "deepseek", "kimi",
    ].map(SpeechCue.level).sorted { $0.count > $1.count }

    /// Longer names that begin with one of those, and things that aren't apps at all.
    private static let longer = [
        "文件传输助手", "微信输入法", "微信听书", "qq阅读", "京东金融", "京东到家", "百度贴吧", "百度文库", "百度翻译", "百度输入法", "美团优选", "天猫精灵", "抖音商城", "抖音精选",
    ]
    private static let editions = ["极速版", "国际版", "轻享版", "概念版", "特价版", "商家版", "企业版", "火山版", "青春版", "专业版", "hd"]
    /// Everyday words as well. The sentence has to say that it means the app.
    private static let common: Set<String> = ["信息", "短信", "电话", "邮件", "文件", "音乐", "照片", "相册", "地图", "天气", "健康", "家庭", "翻译", "图书", "查找", "钱包", "百度"]
    private static let names = (known + longer).map { (name: $0, tight: $0.filter { $0 != " " }) }.sorted { $0.tight.count > $1.tight.count }

    /// The app a request begins with, once more words have followed its name:
    /// 打开微信给妈妈发… or 在淘宝上搜…. Until then it may still grow: QQ, QQ 音乐.
    static func opening(_ words: String) -> String? {
        let text = request(words, whole: false)
        let verbs = ["切换到", "打开", "启动", "切到", "进入", "用", "在", "去", "到", "上"]
        guard let verb = verbs.first(where: text.hasPrefix) else { return nil }
        let tight = text.dropFirst(verb.count).trimmingCharacters(in: breaks).filter { $0 != " " }
        guard let found = names.first(where: { tight.hasPrefix($0.tight) }), !longer.contains(found.name) else { return nil }
        let name = found.name, after = String(tight.dropFirst(found.tight.count))
        guard after.contains(where: { $0.isLetter || $0.isNumber }),
              !names.contains(where: { $0.tight.count > found.tight.count && $0.tight.hasPrefix(tight) }),
              !editions.contains(where: { $0.hasPrefix(after) || after.hasPrefix($0) }) else { return nil }
        // 用微信支付 is about the page in front, which has to stay there.
        if verb == "用", after.count < 2 || ["支", "付", "登", "分享", "授权", "打", "扫"].contains(where: after.hasPrefix) { return nil }
        guard common.contains(name) else { return name }
        let place = ["上", "里", "中"].contains(where: after.hasPrefix) && !["的", "这", "那"].contains(where: after.dropFirst().hasPrefix)
        if ["用", "在", "去", "到", "上"].contains(verb) { return place ? name : nil }
        // 打开文件给我看看 and 打开照片查看 are about the page. 打开信息给妈妈发 isn't.
        let person = after.hasPrefix("给") && ["信息", "短信", "电话", "邮件"].contains(name)
        let search = ["app", "应用", "然后", "搜", "找", "查"].contains(where: after.hasPrefix) && !after.hasPrefix("查看")
        return place || person || search || "，,。、；;".contains(after.first!) ? name : nil
    }
}
