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
    /// The first use of these tables takes a tenth of a second, too long for a sentence.
    static func warm() {
        _ = level("聽")
        _ = sound("听")
    }
    /// Letters and digits only.
    static func plain(_ text: String) -> String { String(level(text).filter { $0.isLetter || $0.isNumber }) }
    /// Without the words that only soften: 打开微信吧 asks for what 打开微信 does.
    static func core(_ text: String) -> String {
        var words = plain(text)
        while words.count > 1, let last = words.last, "吧啊呀呢哦噢呗哈啦嘛".contains(last) { words.removeLast() }
        return words
    }
    /// The same request, also if a recognizer first writes 三点 and then 3点. Where
    /// a number could be read in two ways, it is another one.
    static func same(_ one: String, _ two: String) -> Bool {
        let first = core(one), second = core(two)
        if first == second { return true }
        guard let first = counted(one, first), let second = counted(two, second) else { return false }
        return first == second
    }
    /// With 二十五 as 25. Nil if it has 2.5, 3:30 or 三、十, which `core` runs together.
    private static func counted(_ text: String, _ core: String) -> String? {
        let words = Array(core)
        func digit(_ sign: Character) -> Bool { sign.isASCII && sign.isNumber }
        func counts(_ sign: Character) -> Bool { digit(sign) || digits[sign] != nil || powers[sign] != nil }
        var last: Character?, gap = false
        for sign in level(text) {
            guard sign.isNumber || sign.isLetter else { gap = true; continue }
            if gap, let last, counts(last), counts(sign) { return nil }
            last = sign
            gap = false
        }
        var made = "", index = 0
        while index < words.count {
            let start = index
            while index < words.count, digits[words[index]] != nil || powers[words[index]] != nil { index += 1 }
            guard index > start else { made.append(words[index]); index += 1; continue }
            let run = Array(words[start..<index]), powered = run.contains { powers[$0] != nil }
            // 3万, 二三十 and 两三 stay as they are.
            let plain = (start == 0 || !digit(words[start - 1])) && (index == words.count || !digit(words[index]))
            if !plain { made += String(run) }
            else if !powered { made += run.count == 1 || run.count > 3 ? run.map { String(digits[$0]!) }.joined() : String(run) }
            else if run[0] == "十" || digits[run[0]] != nil, !zip(run, run.dropFirst()).contains(where: { digits[$0] ?? 0 > 0 && digits[$1] != nil }) { made += value(run) }
            else { made += String(run) }
        }
        return made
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

    private static let assents = nods.union(["允许", "同意", "确认", "确定", "批准", "付", "付款", "支付", "买", "发", "发送", "就这样", "没错", "allow", "allowit", "approve", "confirm", "accept", "agree", "goahead", "doit", "please", "payit", "pay", "sendit"])
    /// A yes to a question that needs a tap: 允许, 好的，付吧, "go ahead".
    static func agrees(_ text: String) -> Bool {
        var words = Substring(core(text).filter { !"吧啊呀".contains($0) })
        while words.count > 1, let first = words.first, hums.contains(first) { words.removeFirst() }
        return only(words, assents)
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
        /// The microphone only heard the reply, perhaps with a slip or two.
        case whole
        /// The owner spoke before, over or right after it, and this is what they said.
        /// Not alone when it may only make sense with the words it shares with the reply.
        case mixed(String, alone: Bool)
        /// A sentence of the reply with something else in one place: 八点 for 七点.
        case changed
    }
    /// A Chinese character, a word of a language with spaces, or the value of a number.
    private struct Unit { var text: String; var place: Range<Int>; var number = false }

    private static let digits: [Character: Int] = ["零": 0, "〇": 0, "一": 1, "幺": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
    private static let powers: [Character: Int] = ["十": 10, "百": 100, "千": 1000, "万": 10000]
    private static let spelled: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14,
        "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19, "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    /// 二十五 is 25, and 一二三 is 123.
    private static func value(_ run: [Character]) -> String {
        guard run.contains(where: { powers[$0] != nil }) else { return String(Int(run.map { String(digits[$0]!) }.joined()) ?? 0) }
        var whole = 0, part = 0, last = 0
        for sign in run {
            if let digit = digits[sign] { last = digit } else if sign == "万" { whole = (whole &+ part &+ last) &* 10000; part = 0; last = 0 }
            else { part = part &+ max(last, 1) &* powers[sign]!; last = 0 }
        }
        // 一百八 is 180.
        if run.count > 1, last > 0, let power = powers[run[run.count - 2]], power >= 100 { last *= power / 10 }
        return String(whole &+ part &+ last)
    }
    private static let after: Set<String> = ["percent", "dollar", "dollars", "cents", "bucks", "degree", "degrees", "fahrenheit", "celsius"]
    private static let short = ["not": "nt", "have": "ve", "will": "ll", "am": "m", "is": "s", "are": "re"]
    private static let persons: Set<String> = ["i", "you", "we", "they", "it", "he", "she", "that", "there"]
    private static let helpers: Set<String> = ["could", "can", "do", "does", "did", "is", "are", "was", "were", "would", "should", "have", "has"]
    /// `aloud` counts the way a voice reads: 16:48 is 十六点四十八.
    private static func parts(_ level: [Character], aloud: Bool = false) -> [Unit] {
        var found = [Unit](), index = 0
        func word(_ fits: (Character) -> Bool) -> Range<Int> {
            let start = index
            while index < level.count, fits(level[index]) { index += 1 }
            return start..<index
        }
        let han = level.contains { chinese(String($0)) }
        func next(_ words: String, at place: Int) -> Bool { level.count >= place + words.count && zip(level[place...], words).allSatisfy { $0 == $1 } }
        func digit(_ place: Int) -> Bool { level.indices.contains(place) && level[place].isASCII && level[place].isNumber }
        while index < level.count {
            let sign = level[index]
            if next("百分之", at: index) {
                found.append(Unit(text: "%", place: index..<index + 3)); index += 3
            } else if digits[sign] != nil || powers[sign] != nil {
                let place = word { digits[$0] != nil || powers[$0] != nil }
                found.append(Unit(text: value(Array(level[place])), place: place, number: true))
            } else if sign == "半", index > 0, level[index - 1] == "点" {
                found.append(Unit(text: "30", place: index..<index + 1, number: true)); index += 1
            } else if let last = found.last, last.number, let unit = ["摄氏度", "°c", "°f", "块钱", "元钱", "块", "元", "度", "°"].first(where: { next($0, at: index) }) {
                if han { found.append(Unit(text: unit.contains("元") || unit.contains("块") ? "元" : "度", place: index..<index + unit.count)) }
                index += unit.count
            } else if chinese(String(sign)) {
                found.append(Unit(text: String(sign), place: index..<index + 1)); index += 1
            } else if sign.isNumber {
                let start = index
                if han, index == 0 || level[index - 1] != "." && found.last?.text != "点" {
                    var end = index
                    while end < level.count, digit(end) || level[end] == "." || level[end] == "," { end += 1 }
                    // 25% is read 百分之二十五.
                    if next("%", at: end) || next(" %", at: end) { found.append(Unit(text: "%", place: index..<index)) }
                }
                _ = word { $0.isNumber && !chinese(String($0)) }
                var text = String(level[start..<index])
                // 1,699 and 1200 万.
                while text.count <= 3 || index - start > text.count, next(",", at: index), digit(index + 1), digit(index + 2), digit(index + 3), !digit(index + 4) { text += String(level[index + 1...index + 3]); index += 4 }
                var count = Int(text)
                let big = next(" ", at: index) ? index + 1 : index
                if let number = count, level.indices.contains(big), let power = powers[level[big]], power >= 1000 { count = number &* power; index = big + 1 }
                found.append(Unit(text: count.map(String.init) ?? text, place: start..<index, number: true))
                if next(":00", at: index), !digit(index + 3) { if han { found.append(Unit(text: "点", place: index..<index + 3)) }; index += 3 }
                else if aloud, han, next(":", at: index) || next(".", at: index), digit(index + 1) { found.append(Unit(text: "点", place: index..<index + 1)); index += 1 }
            } else if sign.isLetter {
                let start = index
                func more() { while index < level.count, (level[index].isLetter && !chinese(String(level[index]))) || level[index] == "'" || level[index] == "’" { index += 1 } }
                func letter(_ place: Int) -> Bool { level.indices.contains(place) && level[place].isLetter && !chinese(String(level[place])) }
                more()
                // P.m. is pm.
                if index == start + 1, next(".", at: index), letter(index + 1), !letter(index + 2) { index += next(".", at: index + 2) ? 3 : 2 }
                let place = start..<index
                var text = String(level[place].filter(\.isLetter))
                if text == "okay" { text = "ok" }
                if let last = found.last, last.number, after.contains(text) { continue }
                if text == "fahrenheit" || text == "celsius" { continue }
                if let last = found.last, let end = short[text], (text == "not" ? helpers : persons).contains(last.text) {
                    found[found.count - 1] = Unit(text: last.text + end, place: last.place.lowerBound..<place.upperBound)
                } else if let count = spelled[text] {
                    // Twenty five.
                    if count < 10, count > 0, let last = found.last, last.number, let tens = Int(last.text), (20...90).contains(tens), tens % 10 == 0, level[last.place].contains(where: \.isLetter) {
                        found[found.count - 1] = Unit(text: String(tens + count), place: last.place.lowerBound..<place.upperBound, number: true)
                    } else { found.append(Unit(text: String(count), place: place, number: true)) }
                } else { found.append(Unit(text: text, place: place, number: text == "am" || text == "pm")) }
            } else { index += 1 }
        }
        return found
    }
    /// "Air pods" is AirPods when the other side says so.
    private static func joined(_ units: [Unit], like words: Set<String>) -> [Unit] {
        units.reduce(into: []) { all, unit in
            if let last = all.last, !last.number, !unit.number, !chinese(last.text), !chinese(unit.text), words.contains(last.text + unit.text) {
                all[all.count - 1] = Unit(text: last.text + unit.text, place: last.place.lowerBound..<unit.place.upperBound)
            } else { all.append(unit) }
        }
    }
    static func units(_ text: String) -> [String] { parts(Array(level(text))).map(\.text) }

    /// How a sign sounds, with those alike that are often mixed up: zh and z, ng and n.
    private static func sound(_ text: String) -> String {
        let latin = (text.applyingTransform(StringTransform("Han-Latin; Latin-ASCII"), reverse: false) ?? text).lowercased()
        return latin.replacingOccurrences(of: "ng", with: "n").replacingOccurrences(of: "zh", with: "z").replacingOccurrences(of: "ch", with: "c").replacingOccurrences(of: "sh", with: "s")
    }
    /// Recognition slips to words that sound the same: 您 for 你, 听 for 厅.
    private static func alike(_ one: Unit, _ two: Unit, _ sound: (String) -> String) -> Bool {
        if one.number || two.number { return one.text == two.text }
        guard chinese(one.text), chinese(two.text) else { return !chinese(one.text) && !chinese(two.text) && one.text.first == two.text.first }
        let first = sound(one.text), second = sound(two.text)
        return first == second || abs(first.count - second.count) == 1 && min(first.count, second.count) > 1 && (first.hasPrefix(second) || second.hasPrefix(first))
    }
    /// Whoever says one of these for another corrects the reply.
    private static let contrasts = ["今明后昨前", "早晚中", "上下左右", "东南西北", "爸妈爷奶哥姐弟妹", "开关", "大小"]
    private static let denials: Set<String> = ["别", "不要", "先别", "先不要", "取消", "不", "不用", "不是", "不想", "没有", "不能", "先不", "dont", "cancel", "no", "not", "never"]
    /// A short rest that can't be a slip, because it means something by itself.
    static func means(_ text: String) -> Bool {
        stops(text) || nod(text) && !hum(text) || ["不", "不行", "不对", "不是", "不好", "不用", "不发", "没有", "no", "nope", "not"].contains(core(text)) || ChineseCue.instant(text) != nil
    }

    /// The same reply is compared again with every word that is heard. Main thread only.
    nonisolated(unsafe) private static var heardOf = (reply: "", units: [Unit]())
    /// Lays the words along the reply, the way one compares two spellings, and
    /// looks at what doesn't fit: before it, after it and in between.
    static func echo(_ heard: String, of reply: String) -> Echo {
        var sounds = [String: String]()
        func alike(_ one: Unit, _ two: Unit) -> Bool {
            Self.alike(one, two) { text in
                if let known = sounds[text] { return known }
                let new = sound(text)
                sounds[text] = new
                return new
            }
        }
        let level = Array(level(heard)), plain = Array(heard.precomposedStringWithCompatibilityMapping)
        let source = plain.count == level.count ? plain : level
        if heardOf.reply != reply { heardOf = (reply, parts(Array(self.level(reply)), aloud: true)) }
        let every = heardOf.units, own = joined(parts(level, aloud: true), like: Set(every.map(\.text))), said = joined(every, like: Set(own.map(\.text)))
        let signs = own.contains { chinese($0.text) || $0.number && level[$0.place].contains { chinese(String($0)) } }, count = own.count, least = signs ? 4 : 3
        guard count > 0, !said.isEmpty else { return .none }
        // Comparing numbers is much faster than comparing words.
        var known = [String: Int32]()
        func mark(_ text: String) -> Int32 { if let mark = known[text] { return mark }; known[text] = Int32(known.count); return Int32(known.count - 1) }
        let mine = own.map { mark($0.text) }, theirs = said.map { mark($0.text) }
        // 二十 may be all there is so far of 25.
        let start = own[count - 1].number ? String(own[count - 1].text.reversed().drop { $0 == "0" }.reversed()) : ""
        let figures = said.map(\.number), grown = said.map { !start.isEmpty && $0.number && $0.text.count >= own[count - 1].text.count && $0.text.hasPrefix(start) }
        func same(_ row: Int, _ column: Int) -> Bool { mine[row] == theirs[column] || row == count - 1 && grown[column] }
        // Too few to compare any further. One of four may have been misheard.
        if count <= least {
            let misses = said.indices.dropLast(count - 1).map { start in own.indices.filter { !same($0, start + $0) } }
            let exact = misses.contains { $0.isEmpty }
            if count < least { return exact ? .unsure : .none }
            if exact { return .whole }
            for (start, odd) in misses.enumerated() where signs && odd.count == 1 && alike(own[odd[0]], said[start + odd[0]]) { return .unsure }
        }
        // The best stretch of the one along the other: 3 for the same, 3 off for another and 2 off for one that is missing.
        // With less off, one sign in common would pull in the ones before it.
        let wide = said.count + 1
        var score = [Int32](repeating: 0, count: (count + 1) * wide), best = 0
        score.withUnsafeMutableBufferPointer { score in
            for row in 1...count {
                let counted = own[row - 1].number
                for column in 1..<wide {
                    let at = row * wide + column
                    let step: Int32 = mine[row - 1] == theirs[column - 1] || row == count && grown[column - 1] ? 3 : counted && figures[column - 1] ? -2 : -3
                    score[at] = max(0, score[at - wide - 1] + step, score[at - wide] - 2, score[at - 1] - 2)
                    if score[at] > score[best] { best = at }
                }
            }
        }
        var row = best / wide, column = best % wide, fits = 0, slips = 0, odd = [Int](), swaps = [(Int, Int)]()
        let end = row, after = column
        while score[row * wide + column] > 0 {
            let at = row * wide + column, same = same(row - 1, column - 1)
            if score[at] == score[at - wide - 1] + (same ? 3 : own[row - 1].number && figures[column - 1] ? -2 : -3) {
                if same { fits += 1 } else { slips += 1; odd.append(row - 1); swaps.append((row - 1, column - 1)) }
                row -= 1; column -= 1
            } else if score[at] == score[at - wide] - 2 { slips += 1; odd.append(row - 1); row -= 1 } else { slips += 1; column -= 1 }
        }
        // Mostly other words: a request that happens to share some with the reply.
        guard fits >= least, fits * 2 >= count else { return .none }
        func text(_ range: Range<Int>) -> String {
            range.isEmpty ? "" : String(source[own[range.lowerBound].place.lowerBound..<(range.upperBound < count ? own[range.upperBound].place.lowerBound : source.count)])
                .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "，,。.、；;：:？?！!")))
        }
        // 停 in the middle of it, too.
        var run = [Int]()
        for place in odd.reversed() + [-1] {
            if let last = run.last, place != last + 1 {
                let words = text(run[0]..<last + 1)
                if stops(words) { return .mixed(words, alone: true) }
                run = []
            }
            run.append(place)
        }
        let long = count >= 9
        // 八点 for 七点 and 后天 for 明天 are no slips, however long the sentence is.
        func sum(_ units: ArraySlice<Unit>) -> String { units.filter(\.number).map(\.text).joined().filter { $0 != "0" } }
        let counts = sum(own[row..<end]) == sum(said[column..<after])
        func corrected(_ one: Unit, _ two: Unit) -> Bool { one.number && two.number ? !counts || !one.text.contains(where: \.isNumber) : contrasts.contains { $0.contains(one.text) && $0.contains(two.text) } }
        let same = slips <= max(1, (fits + slips) / 5) && !swaps.contains { corrected(own[$0], said[$1]) } && (long || swaps.allSatisfy { !signs && !(own[$0].number && said[$1].number) || alike(own[$0], said[$1]) })
        guard same else { return .changed }
        func slip(_ range: Range<Int>, _ next: Range<Int>, last: Bool) -> Bool {
            let words = text(range)
            if range.isEmpty || hum(words) || ["a", "an", "the", "and"].contains(core(words)) { return true }
            if means(words) { return false }
            // The first sign of the whole reply, and all the others follow.
            if !last, range.count == 1, next == 0..<1, count >= (signs ? 6 : 5), !own[0].number, !corrected(own[0], said[0]) { return true }
            // The reply is over, or hadn't begun. A final 了 or 元 is still no answer.
            guard next.count == range.count else { return last && range.count == 1 && "了吗呢啊吧的呀嘛哦分元块号".contains(words) }
            return range.count <= (signs ? 2 : 1) && count >= (signs ? 6 : 5) && zip(range, next).allSatisfy { alike(own[$0], said[$1]) }
        }
        // 后天… for 明天…, at the edge of what they share.
        if row == 1, column > 0, corrected(own[row - 1], said[column - 1]) { return .changed }
        if end == count - 1, after < said.count, corrected(own[end], said[after]) { return .changed }
        let first = 0..<row, last = end..<count
        // 别发给张三 isn't 别, unless there was a pause.
        if row > 0, denials.contains(core(text(first))), !level[own[row - 1].place.upperBound..<own[row].place.lowerBound].contains(where: \.isPunctuation) { return .mixed(text(0..<count), alone: true) }
        let rest = [slip(first, max(0, column - row)..<column, last: false) ? "" : text(first),
                    slip(last, after..<min(said.count, after + last.count), last: true) ? "" : text(last)].filter { !$0.isEmpty }
        let left = rest.joined(separator: " ")
        return rest.isEmpty ? .whole : .mixed(left, alone: fits >= (signs ? 8 : 6) + slips * 2 || (row == 0 ? means(left) : stops(left)))
    }
    /// Whether the reply ends about where these words do. That part is heard last.
    static func ends(_ reply: String, with heard: String) -> Bool {
        guard let last = units(heard).last else { return false }
        return units(reply).suffix(3).contains(last)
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
        if down.contains(plain) { return .pageDown }
        if up.contains(plain) { return .pageUp }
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
        for extra in ["一下", "我的", "手机上的", "手机里的"] where name.hasPrefix(extra) { name = String(name.dropFirst(extra.count)).trimmingCharacters(in: breaks) }
        if things.contains(name) { return nil }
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
