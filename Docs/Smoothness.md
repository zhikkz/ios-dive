# 丝滑化改动 / What makes it smoother

MiniSkydive 控制的是 Mac、Linux 和 Android，用 Python 编写。这里没有复制它的代码，只把适合 iPhone 的做法用 Swift 和 Rust 重新实现。每一行都注明代码位置，方便对照和调整。

MiniSkydive runs on Mac, Linux and Android and is written in Python. Nothing was copied. What suits an iPhone was built again in Swift and Rust.

| 思路 / Idea | iOS Dive 的做法 / Here | 代码 / Code |
|---|---|---|
| 半句话就执行的零模型指令 / Zero-model commands on partial speech | 只接受含义唯一的整句：打开某个 App、返回、桌面、上下滑。带“然后”“给”“搜”的，以及“视频”“录音”这类也可能指页面内容的词，都交给模型 / Only whole sentences with one meaning | `ChineseCue.instant`, `PhoneMove.instant` |
| 说到一半先行动 / Acting before the sentence ends | 听到“打开微信给…”先打开微信。名称必须在已知列表里，并且不可能再变长，例如“百度地…”会继续等。“文件”“照片”这类日常词还要看后面接的是什么 / Opens a known app once its name can't grow | `ChineseCue.opening` |
| 停止词 / Stop words | 部分识别结果就生效。最终结果如果是别的话，按新请求处理；3 秒没有下文就当作停止。边念边喊“停”也有效 / On the first partial, settled by the final or after 3 s, also over the voice | `SpeechCue.stops`, `RouterCall.halt` |
| 语气词过滤 / Fillers | “嗯”从不打断。“好的”只在它提过问题时才算回答 / Hums never count, nods only after a question | `SpeechCue.hum`, `.nod` |
| 插话时软暂停 / Soft pause on barge-in | 每次听到新内容，操作最多再等 1.4 秒，总共不超过 6 秒 / 1.4 s after each new word, 6 s in all | `RouterCall.hold`, `.held` |
| 分辨自己的声音 / Knowing its own voice | 只在扬声器正在朗读、麦克风能听到时比对。去掉正在念的内容（允许听错个别字、数字写法不同），剩下的才算你说的 / Only while the speaker is on. What remains without the reply is yours, even if a word was misheard or a number is written another way | `SpeechCue.echo`, `SpokenReply.reading` |
| 不相干的话不影响任务 / Aside, then carry on | 模型判断不是对它说的，就继续上一个没做完的请求 / An ignored sentence gives the last request back | `RouterCall.begin` |
| 预测说完了没有 / Guessing the end of a turn | 文字不变且安静 0.3 秒就先请求模型，每句最多两次。“帮我把…”这样的半句除外 / Words and room rest for 0.3 s | `RouterCall.listenForLull` |
| 本地语音识别 / On-device speech recognition | 使用自己的模型时，由 iPhone 自带的识别把声音转成文字，自己判断一句话什么时候结束。共享屏幕时能否稳定后台运行还需要真机验证 / With a model of one's own. Whether it keeps working in the background still needs a phone | `PhoneEars`, `SpeechTurn` |
| 只追加的历史 / Append-only history | 打断后注明已完成的步骤 / Steps already done are noted | `RouterCall.serve` |
| 循环检测 / Cycle detection | 检测长度 1–3 的循环，对比动作和画面。逐个增加数量或翻长列表不算 / Cycles of 1–3 by steps and screens | `LoopWatch` |
| 快速执行，慢速反思 / Fast steps, slow reflection | 只在打转后的那一次提高一级推理强度，模型拒绝就恢复。OpenRouter 上原本关闭思考的模型会临时打开；自己的模型只有在“高级”里把思考设为“极少”或“低”时才会提高 / One level more effort for one answer. A model of one's own only if Thinking is Minimal or Low | `RouterSetup.body` |
| 标出轻点位置 / Showing where a tap landed | 画面没变化时画红色十字，平时不画，以免挡住内容 / Only after a tap that changed nothing | `ScreenPatch.photo` |
| 8 毫秒触点 / 8 ms samples | 竖向滑动用最小加加速度曲线，末尾仍停 50 毫秒，160 毫秒的滑动总时长不变（274 毫秒）。按截止时间发送，过期的触点跳过 / Minimum jerk, the same 50 ms rest and total time, late points skipped | `roamrun` `lib.rs` |

## 没有采用的 / Left out

- **屏幕元素树 / Accessibility tree.** iOS 不允许普通 App 读取其他 App 的界面元素，只能看截图。
- **先执行再确认 / Acting before the sentence is final.** 除了打开 App 和完整的简单指令，说完之前不会碰手机。手机上误触的代价比省下的几百毫秒大。

## 验证 / Checked

`Tests/Flight/Call.swift` 用真实的 `RouterCall` 跑模拟通话，麦克风文字、模型和手机都是模拟的。`Cues.swift`、`Loops.swift` 和 `Moves.swift` 覆盖词句、循环和手势判断。真实的识别延迟、模型行为和手感需要在 iPhone 上确认，见 [Checks](Checks.md)。
