import Foundation

/// What short speech means before a model hears it. Words only, no sound.
@main enum CueChecks {
    static func main() {
        // To stop can't wait, so it has to be the whole of what was said.
        for halt in ["停", "停停停", "停下！", "停一下吧", "嗯，等一下", "等等。", "先別動", "算了", "不用了", "取消", "Stop.", "stop stop", "Wait a second", "Never mind", "Hold on!", "Don’t"] { precondition(SpeechCue.stops(halt), halt) }
        for other in ["停车场在哪", "等一下再发", "取消订单", "不要辣的", "别发给他，发给我", "暂停音乐播放", "Stop the music", "wait for the page", "打开微信", "", "嗯"] { precondition(!SpeechCue.stops(other), other) }
        // Thinking sounds never interrupt. A nod does nothing unless there was a question.
        for sound in ["嗯", "嗯嗯。", "呃…", "啊，", "Um", "hmm", "。"] { precondition(SpeechCue.hum(sound) && SpeechCue.nod(sound), sound) }
        for nod in ["好的", "可以", "对对", "是的。", "OK", "Yeah", "谢谢", "明白了"] { precondition(SpeechCue.nod(nod) && !SpeechCue.hum(nod), nod) }
        for real in ["不对", "好的，再发一条", "打开微信", "no", "可以打开微信吗", "换一个"] { precondition(!SpeechCue.nod(real), real) }
        // Softening words, punctuation and script don't make it another request.
        precondition(SpeechCue.core("打開微信吧。") == SpeechCue.core("打开微信") && SpeechCue.core("打开微信") != SpeechCue.core("关掉微信"))
        precondition(SpeechCue.core("Open Maps!") == "openmaps" && SpeechCue.core("吧") == "吧")
        // A pause for breath isn't the end.
        for half in ["帮我", "打开微信给", "请帮我把", "然后", "明天的", "send it to", "Open the", "Can you", "我"] { precondition(SpeechCue.unfinished(half), half) }
        for full in ["打开微信", "明天天气怎么样", "send it to Anna", "往下滑", "现在几点"] { precondition(!SpeechCue.unfinished(full), full) }
        for question in ["要发给他吗？", "要不要发给他吗", "哪一个?", "Which one?”", "你想发什么呢。"] { precondition(SpeechCue.asks(question), question) }
        for answer in ["发好了。", "Done.", ""] { precondition(!SpeechCue.asks(answer), answer) }
        // The reply that is being read out comes back through the microphone.
        let reply = Set(SpeechCue.pieces("已经打开微信，并且给妈妈发了消息。"))
        precondition(SpeechCue.echoes("并且给妈妈发了消息", of: reply) && SpeechCue.echoes("並且給媽媽發了消息", of: reply))
        for own in ["打开微信", "给爸爸也发一条", "停", "再发一遍刚才那条"] { precondition(!SpeechCue.echoes(own, of: reply), own) }
        let english = Set(SpeechCue.pieces("The timer is set for ten minutes."))
        precondition(SpeechCue.echoes("timer is set for ten", of: english) && !SpeechCue.echoes("set another timer please", of: english) && !SpeechCue.echoes("timer", of: english))
        precondition(SpeechCue.pieces("用 QQ音乐 放歌") == ["用", "qq", "音乐", "放歌"])
        precondition(SpeechCue.seconds("你好世界") > 1 && SpeechCue.seconds("你好世界") < 1.3 && SpeechCue.seconds("hello there world") == 1.5)
        precondition(["zh-Hans-CN", "zh-Hans-SG", "en-US", "zh-Hant-TW", "zh-Hant-HK", "yue-Hant-HK", "zh-TW"].map(SpeechCue.dialect) == ["zh-CN", "zh-CN", "zh-CN", "zh-TW", "zh-HK", "zh-HK", "zh-TW"])
        // Values land where the text wants them, and a percent sign stays one.
        precondition(L("In use: %@", "X") == "In use: X" && L("%2$@ of %1$@, %@", 10, 3, "ok") == "3 of 10, 3" && L("5% off") == "5% off" && L("%@ is 5% off", "%@") == "%@ is 5% off" && L("%@") == "%@")
        ChineseCue.known.forEach { precondition(LaunchName.valid($0) && ChineseCue.instant("打开" + $0) == .open($0), $0) }
        print("Passed stop words, thinking sounds, echoes, Chinese app names and filled-in texts")
    }
}
