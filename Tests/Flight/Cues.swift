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
        precondition(SpeechCue.echo("停，给妈妈发了消息", of: reply) == .mixed("停") && SpeechCue.echo("并且给妈妈发了消息停", of: reply) == .mixed("停"))
        precondition(SpeechCue.echo("时间是早上八点", of: reply) == .mixed("八点") && SpeechCue.echo("给爸爸发了消息吗", of: reply) != .whole)
        let english = "The timer is set for ten minutes, starting now."
        precondition(SpeechCue.echo("timer is set for ten", of: english) == .whole && SpeechCue.echo("a timer is set for ten minutes", of: english) == .whole)
        precondition(SpeechCue.echo("set another timer please", of: english) == .none && SpeechCue.echo("timer", of: english) == .unsure && SpeechCue.echo("timer is set for five", of: english) == .mixed("five"))
        precondition(SpeechCue.units("用 QQ音乐 don't") == ["用", "qq", "音", "乐", "dont"] && SpeechCue.telling("放一首歌") && !SpeechCue.telling("放歌"))
        // The phone may list a name in either script.
        precondition(SpeechCue.spellings("設定") == ["設定", "设定"] && SpeechCue.spellings("虾皮购物") == ["虾皮购物", "蝦皮購物"] && SpeechCue.spellings("Maps") == ["Maps"])
        precondition(["zh-Hans-CN", "zh-Hans-SG", "en-US", "zh-Hant-TW", "zh-Hant-HK", "yue-Hant-HK", "zh-TW"].map(SpeechCue.dialect) == ["zh-CN", "zh-CN", "zh-CN", "zh-TW", "zh-HK", "zh-HK", "zh-TW"])
        // Values land where the text wants them, and a percent sign stays one.
        precondition(L("In use: %@", "X") == "In use: X" && L("%2$@ of %1$@, %@", 10, 3, "ok") == "3 of 10, 3" && L("5% off") == "5% off" && L("%@ is 5% off", "%@") == "%@ is 5% off" && L("%@") == "%@")
        ChineseCue.known.filter { $0 != "翻译" }.forEach { precondition(LaunchName.valid($0) && ChineseCue.instant("打开" + $0) == .open($0), $0) }
        print("Passed stop words, thinking sounds, echoes, Chinese app names and filled-in texts")
    }
}
