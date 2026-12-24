import Foundation

/// What short speech means before a model hears it. Words only, no sound.
@main enum CueChecks {
    static func main() {
        // To stop can't wait, so it has to be the whole of what was said.
        for halt in ["停", "停停停", "停下！", "停一下吧", "嗯，等一下", "等等。", "先別動", "算了", "不用了", "取消", "Stop.", "stop stop", "Wait a second", "Never mind", "Hold on!", "Don’t",
                     "快停下来", "先停下来", "停下停下", "等一下等一下", "你停一下", "赶紧停", "算了，不要了", "别别别", "嗯，快停", "OK, stop", "stop, wait"] { precondition(SpeechCue.stops(halt), halt) }
        for other in ["停车场在哪", "等一下再发", "取消订单", "不要辣的", "别发给他，发给我", "暂停音乐播放", "别停", "不要停", "先别停", "不要取消", "取消暂停", "快点", "你好", "停车", "don't stop", "Stop the music", "wait for the page", "打开微信", "", "嗯"] { precondition(!SpeechCue.stops(other), other) }
        // Thinking sounds never interrupt. A nod does nothing unless there was a question.
        for sound in ["嗯", "嗯嗯。", "呃…", "啊，", "Um", "hmm", "。"] { precondition(SpeechCue.hum(sound) && SpeechCue.nod(sound), sound) }
        for nod in ["好的", "可以", "对对", "是的。", "OK", "Yeah", "谢谢", "明白了", "嗯，好的", "哦好的", "好的好的", "好的，谢谢", "可以可以", "是是是", "嗯对", "没问题", "yes, yes"] { precondition(SpeechCue.nod(nod) && !SpeechCue.hum(nod), nod) }
        for real in ["不对", "好的，再发一条", "打开微信", "no", "可以打开微信吗", "换一个", "好的帮我打开微信", "好友", "行程", "对不起", "是不是", "没问题就发"] { precondition(!SpeechCue.nod(real), real) }
        // Softening words, punctuation and script don't make it another request.
        precondition(SpeechCue.core("打開微信吧。") == SpeechCue.core("打开微信") && SpeechCue.core("打开微信") != SpeechCue.core("关掉微信"))
        precondition(SpeechCue.core("Open Maps!") == "openmaps" && SpeechCue.core("吧") == "吧")
        // A recognizer often writes the number down only at the end.
        for (one, two) in [("明天三点叫我", "明天3点叫我。"), ("转二十五块", "转25块吧"), ("定十分钟", "定10分钟"), ("音量调到一百", "音量调到100"), ("打幺三八零零", "打13800"), ("Open Maps", "open maps."), ("好，三点叫我", "好 3点叫我")] { precondition(SpeechCue.same(one, two), one) }
        for (one, two) in [("明天三点叫我", "明天4点叫我"), ("转二十五", "转2.5"), ("三百三十叫我", "3:30叫我"), ("转三十", "转3万"), ("买二三十个", "买30个"), ("买两三个", "买23个"), ("send 5", "send 5 dollars"), ("转五百", "转五百万"), ("转5", "转五十"), ("删除三、十", "删除30"), ("买3, 4个", "买三十四个"), ("选二、十五", "选25")] { precondition(!SpeechCue.same(one, two), "\(one) \(two)") }
        // A pause for breath isn't the end.
        for half in ["帮我", "打开微信给", "请帮我把", "然后", "明天的", "send it to", "Open the", "Can you", "我"] { precondition(SpeechCue.unfinished(half), half) }
        for full in ["打开微信", "明天天气怎么样", "send it to Anna", "往下滑", "现在几点"] { precondition(!SpeechCue.unfinished(full), full) }
        for question in ["要发给他吗？", "要不要发给他吗", "哪一个?", "Which one?”", "你想发什么呢。"] { precondition(SpeechCue.asks(question), question) }
        for answer in ["发好了。", "Done.", ""] { precondition(!SpeechCue.asks(answer), answer) }
        // The reply that is being read out comes back through the microphone.
        let reply = "已经打开微信，并且给妈妈发了消息，时间是早上七点。"
        for own in ["并且给妈妈发了消息", "並且給媽媽發了消息", "已经打开微信并且给妈妈发了笑息"] { precondition(SpeechCue.echo(own, of: reply) == .whole, own) }
        for few in ["微信", "消息", "早"] { precondition(SpeechCue.echo(few, of: reply) == .unsure, few) }
        for own in ["停", "给爸爸也发一条", "再发一遍刚才那条", "几点了"] { precondition(SpeechCue.echo(own, of: reply) == .none, own) }
        // Talking over it, and a correction that only changes a number.
        precondition(SpeechCue.echo("停，给妈妈发了消息", of: reply) == .mixed("停", alone: true) && SpeechCue.echo("并且给妈妈发了消息停", of: reply) == .mixed("停", alone: true))
        precondition(SpeechCue.echo("时间是早上八点", of: reply) == .changed && SpeechCue.echo("给爸爸发了消息吗", of: reply) != .whole)
        let english = "The timer is set for ten minutes, starting now."
        precondition(SpeechCue.echo("timer is set for ten", of: english) == .whole && SpeechCue.echo("a timer is set for ten minutes", of: english) == .whole)
        precondition(SpeechCue.echo("set another timer please", of: english) == .none && SpeechCue.echo("timer", of: english) == .unsure && SpeechCue.echo("timer is set for five", of: english) == .mixed("five", alone: false))
        // Badly heard, and numbers in another form.
        for (heard, reply) in [("正在帮您找附近的餐厅", "正在帮你找附近的餐厅"), ("正在帮你找附近的餐听", "正在帮你找附近的餐厅"), ("正再帮你找附近的餐厅", "正在帮你找附近的餐厅"), ("已经找到三家餐厅", "已经找到 3 家餐厅"), ("已经设好十分钟的倒计时", "已经设好 10 分钟的倒计时。"),
                               ("闹钟定在7点半", "闹钟定在 7:30"), ("可以这样做吗付款二十五元", "可以这样做吗？付款 25 元？"), ("一共一百零五块", "一共 105 块"), ("you have three new messages from Anna", "You have 3 new messages from Anna."),
                               ("set for twenty five minutes", "The timer is set for 25 minutes."), ("I found a restaurant near by", "I found the restaurant near by.")] { precondition(SpeechCue.echo(heard, of: reply) == .whole, "\(heard) \(SpeechCue.echo(heard, of: reply))") }
        // Said right before or after it, in one breath with the voice.
        for (heard, reply, own) in [("已经给妈妈写好了消息，要发出去吗？好的。", "已经给妈妈写好了消息，要发出去吗？", "好的"), ("这家店今天不营业，要换一家吗，不用", "这家店今天不营业，要换一家吗？", "不用"), ("要换一家吗不行", "这家店今天不营业，要换一家吗？", "不行"),
                                    ("Do you want me to send it to Anna now? No.", "Do you want me to send it to Anna now?", "No"), ("明天白天多云，最高气温二十三度打开微信", "明天白天多云，最高气温 23 度，傍晚可能有小雨。", "打开微信"),
                                    ("正在帮你停找附近的餐厅", "正在帮你找附近的餐厅", "停"), ("別動，正在幫你找附近的餐廳", "正在帮你找附近的餐厅", "別動"), ("要发给张三还是李四李四", "要发给张三还是李四？", "李四"), ("是否现在发送，不", "是否现在发送部分照片？", "不")] {
            precondition(SpeechCue.echo(heard, of: reply) == .mixed(own, alone: true), "\(heard) \(SpeechCue.echo(heard, of: reply))")
        }
        // These need the words that they share with the reply.
        for (heard, reply) in [("定在早上七点半", "闹钟定在早上七点。"), ("给爸爸发消息，说我晚点回家", "已经给妈妈发了消息，说你晚点回家。"), ("最近的是哪家", "附近有三家餐厅，最近的是海底捞。"), ("send it to Tom", "I can send it to Anna.")] {
            guard case .mixed(_, alone: false) = SpeechCue.echo(heard, of: reply) else { preconditionFailure("\(heard) \(SpeechCue.echo(heard, of: reply))") }
        }
        precondition(SpeechCue.echo("cancel the timer", of: english) == .none && SpeechCue.ends("要发给张三还是李四？", with: "还是李四") && !SpeechCue.ends("要发给张三还是李四？", with: "发给张三"))
        for own in ["打开微博", "发给李四吧", "不是这家，换一家", "帮我查一下明天的天气然后告诉妈妈", String(repeating: "万", count: 30)] { precondition(SpeechCue.echo(own, of: "已经打开微信，发给张三了，附近有三家餐厅。") == .none, own) }
        // The same words written another way.
        for (heard, reply) in [("电量还剩百分之二十，要打开低电量模式吗", "电量还剩 20%，要打开低电量模式吗？"), ("电量还剩百分之二十", "电量还剩 25%，要打开低电量模式吗？"), ("比昨天便宜了百分之二十五", "比昨天便宜了 25%。"), ("最高气温二十八摄氏度", "最高气温 28°C，多云。"),
                               ("十六点四十八分到南京南", "高铁 16:48 到南京南。"), ("耳机现在卖一千六百九十九元", "耳机现在卖 ¥1,699。"), ("一共一千二百万人", "一共 1200 万人。"), ("your alarm is set for 6:45 a.m. tomorrow", "Your alarm is set for 6:45 AM tomorrow."), ("Wi-Fi 已经连上了", "WiFi 已经连上了。"), ("我已经帮你连上 Wi-Fi", "我已经帮你连上 WiFi 了。"), ("九点三十分开会", "9:30 开会。"), ("这副耳机卖一百九十九元", "这副耳机卖 ¥199。")] {
            precondition(SpeechCue.echo(heard, of: reply) == .whole, "\(heard) \(SpeechCue.echo(heard, of: reply))")
        }
        // Another number, day or person in a long sentence corrects it.
        for (heard, reply) in [("下午三点和设计组对稿", "今天有 5 个日程：9:00 产品例会，下午 2 点和设计组对稿。"), ("把闹钟定在后天早上七点", "已经把闹钟定在明天早上七点。"), ("把闹钟定在明天晚上七点", "已经把闹钟定在明天早上七点。"), ("取消今天下午四点的会议", "已经取消了今天下午 3 点的会议。"),
                               ("book a table for two at Nopa tomorrow at 8 PM", "I've booked a table for two at Nopa tomorrow at 7 PM.")] {
            let found = SpeechCue.echo(heard, of: reply)
            if case .mixed(_, alone: false) = found { continue }
            precondition(found == .changed, "\(heard) \(found)")
        }
        // One sign at either end is enough.
        for (heard, reply) in [("后天早上七点半叫你起床", "好的，明天早上 7:30 叫你起床。"), ("把声音调到最小", "已经把声音调到最大。")] { precondition(SpeechCue.echo(heard, of: reply) == .changed, "\(heard) \(SpeechCue.echo(heard, of: reply))") }
        // 别发给张三 isn't 别, and 好的 in front of more isn't all of the answer.
        let choice = "找到两个联系人，要把这条消息发给张三还是李四？"
        for no in ["别发给张三", "先别发给张三", "不要发给张三"] { precondition(SpeechCue.echo(no, of: choice) == .mixed(no, alone: true) && !SpeechCue.stops(no), "\(no) \(SpeechCue.echo(no, of: choice))") }
        precondition(SpeechCue.echo("好的发给张三", of: choice) == .mixed("好的", alone: false) && SpeechCue.echo("don't send the photo to Anna", of: "I'll send the photo to Anna and Tom.") == .mixed("don't send the photo to Anna", alone: true))
        // Compared on the main thread, with every new word. Counted in its own time, so other tests on the same computer don't matter.
        func spent() -> Double { var time = timespec(); clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &time); return Double(time.tv_sec) + Double(time.tv_nsec) / 1e9 }
        let long = String(repeating: "明天白天多云，最高气温二十三度，傍晚可能有小雨。", count: 90), began = spent()
        for _ in 0..<5 { _ = SpeechCue.echo(String(long.prefix(150)), of: long) }
        let took = spent() - began
        precondition(took < 2, "\(took)")
        for yes in ["允许", "确认付款", "好的，付吧", "嗯，同意", "Allow", "go ahead", "Yes please"] { precondition(SpeechCue.agrees(yes), yes) }
        for no in ["不允许", "不行", "取消", "换一个再付", "付款方式", "no", "嗯"] { precondition(!SpeechCue.agrees(no), no) }
        precondition(SpeechCue.units("用 QQ音乐 don't 二十五 7:30 七点半 twenty five 一二三") == ["用", "qq", "音", "乐", "dont", "25", "7", "30", "7", "点", "30", "25", "123"] && SpeechCue.telling("放一首歌") && !SpeechCue.telling("放歌"))
        // The phone may list a name in either script.
        precondition(SpeechCue.spellings("設定") == ["設定", "设定"] && SpeechCue.spellings("虾皮购物") == ["虾皮购物", "蝦皮購物"] && SpeechCue.spellings("Maps") == ["Maps"])
        precondition(["zh-Hans-CN", "zh-Hans-SG", "en-US", "zh-Hant-TW", "zh-Hant-HK", "yue-Hant-HK", "zh-TW"].map(SpeechCue.dialect) == ["zh-CN", "zh-CN", "zh-CN", "zh-TW", "zh-HK", "zh-HK", "zh-TW"])
        // Values land where the text wants them, and a percent sign stays one.
        precondition(L("In use: %@", "X") == "In use: X" && L("%2$@ of %1$@, %@", 10, 3, "ok") == "3 of 10, 3" && L("5% off") == "5% off" && L("%@ is 5% off", "%@") == "%@ is 5% off" && L("%@") == "%@")
        ChineseCue.known.filter { $0 != "翻译" }.forEach { precondition(LaunchName.valid($0) && ChineseCue.instant("打开" + $0) == .open($0), $0) }
        print("Passed stop words, thinking sounds, echoes, Chinese app names and filled-in texts")
    }
}
