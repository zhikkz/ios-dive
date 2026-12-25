# What was checked / 验证记录

**还没有在真机上运行过。** 下面分别列出已经跑过的检查和没有做的事，结论只对列出的内容有效。

**iOS Dive has not run on a real iPhone yet.** This page lists what was run and what wasn't.

## 跑过的 / What ran

`.github/workflows/checks.yml` 在每次推送后运行较快的检查，标有“合并前”的较慢，由 `interface.yml` 在合并到 `main` 前运行。都不使用密钥、签名和手机。[最近的结果 / Latest results](https://github.com/zhikkz/ios-dive/actions/workflows/checks.yml)

| 检查 / Check | 内容 / What it covers |
|---|---|
| Logic and translations (Linux) | 输入规则、停止词、语气词、回声、循环、45 段模拟通话、自己的服务器的地址和回答格式、模型列表和手动添加的模型、旧版设置的迁移、服务上的语音模型、通知、启动流程、本地路由，以及译文和文档链接是否齐全 / Input rules, stop words, echoes, circles, 45 made-up calls, addresses and replies of servers of one's own, model lists and added models, settings of earlier versions, speech models on a server, notices, startup, the local route, translations and links |
| Logic and translations: MCP | 真实的服务器收到真实的请求：没有令牌、令牌过期或撤销、伪造、重放和改动过的消息都被拒绝，新旧两代 MCP 都能用。再由 `AgentCall` 真实的会话代码配对、连接、执行 24 段场景，只有屏幕和手指是假的。另外手动用官方的 MCP 客户端库（TypeScript SDK 1.32.3 和 client 2.6.0）连过，两代协议都正常，在它们那边停止或超时后，手机也不再继续操作 / The real server with real requests: missing, expired and revoked tokens, forged, repeated and changed messages are refused, and both generations of MCP work. Then the real session of `AgentCall` pairs, connects and plays 24 scenes. Only the screen and the finger are made up. The official client libraries (TypeScript SDK 1.32.3 and client 2.6.0) were also connected by hand, and both generations worked. After a stop or a time limit on their side, the phone did nothing more |
| Gestures and app names (Linux) | 手势曲线、时长、过期触点、中文 App 名称 / Gesture curves, timing, late points and Chinese names |
| Mac: Apple frameworks | `make test`：Skydive 会话、错误目录、屏幕折叠与旋转、音频队列、认出画出来的聊天换了人等 / Skydive session, fault catalogue, folds and turns, audio queue, telling drawn chats apart |
| 合并前 / Before merging: Local network | 模拟器里的小程序带着同样的设置，用 `http://` 能连上局域网地址，连不上其他网站 / A small program with the same settings reaches an address in the network over plain http, and no website |
| Mac: Speech recognition | iOS 的语音识别接口能编译。虚拟 Mac 上有中文识别时，还会听一句合成的“打开微信”，没有就跳过，日志里会写明 / The recognizer of iOS compiles. If the virtual Mac has Chinese, it also hears one spoken sentence. Otherwise it is skipped, and the log says so |
| Mac: App without signing | 完整 App 用 Xcode 27.3 以 Release 配置编译，并确认中文资源已打包 / The whole app builds for iPhone in Release, with its Chinese texts |
| 合并前 / Before merging: Chinese screens | 在模拟器里用中文打开主要页面并截图，再由 Linux 任务用文字识别确认显示的是中文、没有漏译的长句。排版是否美观仍要人看 / Opens the main pages in Chinese in a simulator. A Linux job reads the stills back and looks for English that has a translation. Whether they look right still takes a person |
| 合并前 / Before merging: Connecting a model | 在模拟器里点一遍填写地址、获取列表、添加和测试模型、选语音模型、切换服务和 AI 的页面，手机和模型都是假的 / Taps through the pages for an address, its list, adding and testing models, speech models, other servers and other AIs in a simulator, with a pretend phone and model |

模拟通话使用真实的 `RouterCall`，但识别文字、模型回答、屏幕和手机都是假的。它们证明的是逻辑和先后顺序，不是真实的速度或准确率。

The made-up calls run the real `RouterCall`. The recognized words, the model's answers, the screen and the phone are invented. They prove logic and order, not real speed or accuracy.

在模拟的通话里，屏幕上方三分之一一直在播放视频，同样的四次轻点加一句回答，从 5.1 秒降到 1.5 秒。这里模型几乎立刻回答，所以差别只是等待时间，不代表真机速度。

In a made-up call with a video playing on a third of the screen, the same four taps and a reply took 1.5 s instead of 5.1 s. The pretend model answers at once, so this is only the waiting, not the speed of a phone.

滚动、长按和留在当前 App 的改动来自 Mobile Dive 1.0 (31)。它的作者在 iPhone 18 Pro 上测过，见 [Mobile Dive 的记录](Mobile-Dive-checks.md)。合并后的版本还没有在真机上测过。

Scrolling, long presses and staying in the app come from Mobile Dive 1.0 (31), whose author measured them on an iPhone 18 Pro. What was merged and changed here hasn't been on a phone.

## 没有做的 / What didn't

- **真机上的一切 / Anything on a phone.** 配对、VPN、录屏、手势是否更顺、滑动后是否还有惯性、返回手势是否每次都生效。
- **没有 Wi-Fi 时 / Without Wi-Fi.** 用蜂窝数据下载、飞行模式下安装控制文件、之后切回蜂窝网络，这些只有模拟的启动流程测试过。/ Downloading over cellular, installing in Airplane Mode and going back to cellular only ran in made-up starts.
- **真实的语音模型 / Real speech models.** 没有连接过任何服务的 `/audio/transcriptions`，请求格式按 OpenAI、OpenRouter 和 vLLM 的文档编写。/ No server's `/audio/transcriptions` was ever called. The request follows the documentation of OpenAI, OpenRouter and vLLM.
- **真实通话 / Live calls.** 自己的模型（包括 OpenRouter）和 Skydive 都没有接通过。中文识别的延迟和断句、各个模型的中文表现、费用都没有测量。
- **云端 agent / A real agent in the cloud.** Claude 等 agent 没有通过公网连接过，只在同一台机器上测过。/ No agent has connected over the internet. Everything ran on one machine.
- **后台语音识别 / Listening in the background.** 通话时 iOS Dive 总是在后台。Apple 的文档没有说明 iPhone 自带的识别在后台能否一直工作。/ During a call iOS Dive is always in the background. Apple doesn't document whether the recognizer keeps working there.
- **粘贴 / Pasting.** iOS 什么时候弹出“允许粘贴”、询问时屏幕是否像预期那样变暗，以及特殊硬件键盘布局（如 Dvorak）下能否粘贴。
- **朗读时说话 / Talking over the voice.** 用扬声器时麦克风实际听到什么。阈值来自推算。
- **中文系统上的按钮名称 / Apple's own Chinese labels.** 指南里引用的系统菜单名称没有在 iOS 27 中文系统上逐一核对。
- **模型测试成绩 / Model scores.** App 中的成绩是 Mobile Dive 在模拟器里用旧的提示词测的，见 [Mobile Dive 的记录](Mobile-Dive-checks.md)，没有重测。

## 第一次在手机上试 / First run on a phone

建议按这个顺序，每一步都不涉及付款或发送：测试一次轻点 → 打开计算器算一道题 → 在备忘录里输入一句中文 → 键盘还开着时说“往下滑” → 在全屏视频里说“往下滑” → 长按一个 App 图标 → 连续滑动时说“停” → 打开“朗读回复”后边听边说“停”。
