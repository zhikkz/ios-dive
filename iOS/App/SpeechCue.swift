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
    /// The whole utterance only says to stop. More than that is a new request.
    static func stops(_ text: String) -> Bool {
        var words = core(text)
        while words.count > 1, let first = words.first, hums.contains(first) { words.removeFirst() }
        if halts.contains(words) { return true }
        // 停停停, or "stop stop"
        if let first = words.first, "停别".contains(first), words.allSatisfy({ $0 == first }) { return true }
        return words.count > 4 && words.replacingOccurrences(of: "stop", with: "").isEmpty
    }

    private static let hums = Set("嗯恩啊呃额哦噢喔唉哎欸诶喂呵嘿唔呀")
    private static let sounds: Set<String> = ["uh", "um", "umm", "hm", "hmm", "mm", "mhm", "ah", "oh", "er", "erm", "huh"]
    /// A sound people make while they think. It never asks for anything.
    static func hum(_ text: String) -> Bool {
        let words = plain(text)
        return words.isEmpty || words.allSatisfy(hums.contains) || sounds.contains(words)
    }
    private static let nods: Set<String> = [
        "好", "好的", "好好", "好好好", "好嘞", "行", "可以", "对", "对对", "对对对", "是", "是的", "没错", "知道了", "明白", "明白了", "不错", "很好", "继续", "谢谢", "谢谢你",
        "ok", "okay", "yeah", "yep", "yes", "right", "sure", "good", "great", "nice", "cool", "goon", "thanks", "thankyou",
    ]
    /// Said to someone at work, these mean go on. They answer a question, though.
    static func nod(_ text: String) -> Bool { hum(text) || nods.contains(core(text)) }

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

    /// Words, or pairs of neighbouring characters where a language writes none.
    static func pieces(_ text: String) -> [String] {
        var found = [String](), word = "", run = [Character]()
        func close() {
            if !word.isEmpty { found.append(word); word = "" }
            if run.count == 1 { found.append(String(run[0])) }
            for index in run.indices.dropLast() { found.append(String(run[index...index + 1])) }
            run = []
        }
        for character in level(text) {
            if chinese(String(character)) {
                if !word.isEmpty { close() }
                run.append(character)
            } else if character.isLetter || character.isNumber {
                if !run.isEmpty { close() }
                word.append(character)
            } else { close() }
        }
        close()
        return found
    }
    /// Whether the microphone only heard a reply being read out. A short Chinese
    /// command shares its pairs with many replies, so it takes a longer one to tell.
    static func echoes(_ heard: String, of spoken: Set<String>) -> Bool {
        guard telling(heard) else { return false }
        let words = pieces(heard)
        return words.filter(spoken.contains).count * 4 >= words.count * 3
    }
    /// Long enough to know whether it is one. The first word of a reply isn't.
    static func telling(_ heard: String) -> Bool { pieces(heard).count >= (chinese(heard) ? 4 : 2) }
    /// About how long reading it out loud takes.
    static func seconds(_ text: String) -> Double {
        let level = level(text), signs = level.filter { chinese(String($0)) }.count
        let words = level.split { !($0.isLetter || $0.isNumber) || chinese(String($0)) }.count
        return 0.28 * Double(signs) + 0.5 * Double(words)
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
        return verb != "进入" || known.contains(name) ? .open(name) : nil
    }

    /// Parts of a longer request, or of something inside an app or in Settings.
    private static let inside = ["的", "这", "那", "第一", "第二", "第三", "第四", "第五", "最后", "上一", "下一", "里面", "并", "然后", "再", "给", "把", "帮", "和", "跟", "搜", "找", "发", "看看", "告诉",
                                 "蓝牙", "wifi", "无线", "热点", "飞行模式", "手电筒", "静音", "勿扰", "专注模式", "深色模式", "定位", "开关", "链接", "网页", "页面", "菜单", "文件夹", "图片", "视频号"]
    /// The names that contain one of those.
    private static let whole: Set<String> = ["发现", "查找", "搜狗", "搜狐", "搜狐视频", "搜狐新闻", "搜狗输入法", "和平精英", "和平营地", "找靓机"]
    private static func app(_ raw: String) -> String? {
        var name = raw.trimmingCharacters(in: breaks)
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

    /// The app a request begins with, once more words have followed its name:
    /// 打开微信给妈妈发… or 在淘宝上搜…. Until then it may still grow: QQ, QQ 音乐.
    static func opening(_ words: String) -> String? {
        let text = request(words, whole: false)
        let verbs = ["切换到", "打开", "启动", "切到", "进入", "用", "在", "去", "到", "上"]
        guard let verb = verbs.first(where: text.hasPrefix) else { return nil }
        let rest = String(text.dropFirst(verb.count)).trimmingCharacters(in: breaks), tight = rest.filter { $0 != " " }
        guard let name = known.first(where: { tight.hasPrefix($0.filter { $0 != " " }) }) else { return nil }
        let short = name.filter { $0 != " " }, after = tight.dropFirst(short.count)
        guard after.contains(where: { $0.isLetter || $0.isNumber }),
              !known.contains(where: { $0.count > name.count && $0.filter { $0 != " " }.hasPrefix(tight) }) else { return nil }
        // 用微信支付 is about the page in front, which has to stay there.
        if verb == "用", after.count < 2 || ["支", "付", "登", "分享", "授权", "打", "扫"].contains(where: after.hasPrefix) { return nil }
        // Common words only name an app when the sentence says so.
        if ["用", "在", "去", "到", "上"].contains(verb), !["上", "里", "中"].contains(where: after.hasPrefix),
           ["信息", "电话", "文件", "音乐", "照片", "地图", "天气", "健康", "家庭", "翻译", "图书", "查找", "邮件", "短信", "图片", "百度"].contains(name) { return nil }
        return name
    }
}
