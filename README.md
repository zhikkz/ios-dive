<p align="center"><img src="iOS/App/Assets.xcassets/LaunchMark.imageset/Art@3x.png" alt="" width="96"></p>
<h1 align="center">iOS Dive</h1>
<p align="center">说一句话，看它在你的 iPhone 上轻点、滑动、输入、切换 App。支持中文。</p>
<p align="center"><b>简体中文</b> · <a href="README.en.md">English</a> · <a href="Docs/zh-Hans/Troubleshooting.md">解决问题</a> · <a href="Docs/Development.md">从源码构建</a></p>

iOS Dive 直接运行在 iPhone 上，不需要电脑中转。它基于 PallavAg 的 [Mobile Dive](https://github.com/PallavAg/mobile-dive)（Apache-2.0）改写，补上了完整的中文支持，并借鉴南京大学 [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) 的思路，让操作更跟手。

> **当前状态：早期版本，还没有在真机上验证过。** 逻辑部分有离线测试，界面、手势手感和真实通话还需要在 iPhone 上确认。验证过什么、没验证什么，都写在 [Docs/Checks.md](Docs/Checks.md) 里。没有 TestFlight 版本，需要用 Xcode 自己构建，或者下载[未签名的安装包](Docs/zh-Hans/FreeAccount.md)自己签名。

## 和 Mobile Dive 有什么不同

### 中文

| | Mobile Dive | iOS Dive |
|---|---|---|
| 界面 | 只有英文 | 简体中文和英文，跟随系统语言，包括错误说明、通知和快捷指令 |
| 不经过模型的指令 | “Open Maps”“Go home” | 另外支持“打开微信”“返回”“回到桌面”“往下滑一下”，简体、繁体和语气词都能识别 |
| 边说边打开 App | “In Safari, look up…” | “打开微信给妈妈发……”，话没说完微信就已经打开 |
| 输入中文 | 只能一个个点屏幕键盘 | 整段粘贴，包括中文、表情和中英混排 |
| App 名称 | 只认手机上显示的名称 | 系统显示英文名时，说“微信”“设置”“备忘录”也能找到 |
| 朗读回复 | 可能用粤语声音念普通话 | 按你的地区选择普通话、台湾国语或粤语声音 |
| 回声判断 | 按空格分词，中文基本失效 | 按字比对正在朗读的内容，分得清是它在说还是你在说 |

其中“不经过模型的指令”“边说边打开 App”和“回声判断”在使用**自己的模型**时生效。

### 可以用自己的模型

不用注册指定的服务，填一个地址就行：OpenRouter、其他平台或局域网里的电脑都可以。App 会读取这个服务的模型列表，逐个测试，漏掉的可以自己添加，然后自由搭配看屏幕的模型和听你说话的模型。默认由 iPhone 自己把声音转成文字。[怎样连接](Docs/zh-Hans/OwnModel.md)

### 可以让云端 agent 操作（MCP）

自己运行一台小服务器，Claude 等支持 MCP 的 agent 就能看到屏幕并操作这台 iPhone。每个 agent 都要有令牌，第一次还要你在手机上同意，而且只能在你开始的会话里操作。手机和服务器之间的每条消息都双向验证。[怎样设置](Docs/zh-Hans/MCP.md)

### 更丝滑

以下思路大多来自 MiniSkydive，在 iPhone 上重新实现。除了手势和滚动，它们都用在**自己的模型**里，因为 Skydive 自己掌握听和想的节奏。

- **说“停”就停。** 刚听到“停”“等一下”“别动”就立即停手，不等整句识别完，也不问模型。如果后面接着说的是“停车场在哪”，就当成新的请求。
- **“嗯”“好的”不会打断它。** 你在它干活时随口应一声，它会继续做。它问了问题时，“好的”才算回答。
- **你一开口，它先等一等。** 下一步操作会暂停，直到你说完，最多等 6 秒。如果这句话其实是对别人说的，它会接着做刚才的事。
- **更早开始想。** 识别文字稳定、周围也安静下来后，就提前请求模型。除了打开你点名的 App 和“返回”“回到桌面”这类完整的简单指令，在你真正说完之前不会碰手机。
- **不原地打转。** 连续三次轻点没有反应，或在两三个页面之间来回，就告诉模型换个办法。模型支持时还会让它多想一层。点空时，下一张截图会用红色十字标出刚才点在哪里。
- **记得做到哪一步。** 被你打断时，已经做完的步骤会记下来，避免重复发送或重复下单。
- **手势更细腻。** 触点间隔从 16 毫秒缩短到 8 毫秒，竖向滑动按最小加加速度曲线起步和停下，总时长不变。发送变慢时会跳过过期的触点，不会越拖越久。

- **滚动更准。** 键盘打开时，从键盘上方起手；全屏视频一次滑到下一个。长按和“留在当前 App”也支持。这三项来自 Mobile Dive 1.0 (31)，作者在真机上测过；这里又改进了起手位置，“往下滑”没有效果时会自己换到键盘上方再滑一次。
- **画面一直在动也不多等。** 页面里有视频或动画时，它会认出是哪一块在动，只看其余部分是否已经停下，不再每一步都等。

每一项的做法和参数见 [Docs/Smoothness.md](Docs/Smoothness.md)。

## 开始使用

需要：iOS 27 或更高版本的 iPhone、装有 Xcode 27.3 的 Mac，以及付费的 Apple 开发者账户。[构建步骤](Docs/Development.md)

**只有免费 Apple 账户？** 有一个不自带 VPN 的版本，配合 LocalDevVPN 或 Clash、sing-box 等使用，不需要 Mac，但签名每 7 天要更新一次。[免费账户安装步骤](Docs/zh-Hans/FreeAccount.md)

1. 在可信的 Wi-Fi 下打开 App，轻点**配对这台 iPhone**，允许访问本地网络，再到“设置 → 隐私与安全性 → 开发者模式”中批准 iOS Dive。[没有“开发者模式”？](Docs/zh-Hans/Troubleshooting.md#no-developer-mode)
2. 轻点**检查连接**，同意临时 VPN。iOS 需要时，App 会下载 20.5 MB 的 Apple 控制文件，并把设备信息发送给 Apple 以获得授权。登录前可以先**测试一次轻点**。只有第 1 步必须用 Wi-Fi，[之后没有 Wi-Fi 也可以](Docs/zh-Hans/Troubleshooting.md#without-wi-fi)。
3. 连接 AI：
   - **添加自己的模型（推荐）**：填写地址和密钥（没有就空着），例如 `http://192.168.1.20:11434/v1` 或 `https://openrouter.ai/api/v1`，再轻点**获取模型列表**，从中选一个，测试通过就会保存。需要兼容 OpenAI 聊天接口，模型要能看图、会使用工具。[详细说明](Docs/zh-Hans/OwnModel.md)
   - 也可以轻点**使用其他方式**：
     - **Skydive**：使用 OpenAI 的 Skydive，需要账户有 Skydive 权限。这是非官方的实验性接入，登录页可能显示为 Codex。
     - **云端 agent（MCP）**：不用说话，由连接到你自己服务器的 agent 来操作。[怎样设置](Docs/zh-Hans/MCP.md)
4. 开始通话，选择**共享整个屏幕**。然后说“打开计算器，算 47 乘以 29”。
5. 随时说“停”让它停手。结束通话可以说“挂断电话”、停止屏幕共享，或回到 App 轻点停止按钮。只是打开 App 不会结束通话。

### 输入中文

系统语言是中文时，默认用粘贴输入文字。有两点需要知道：

- **会替换你拷贝过的内容。**
- iOS 可能会询问是否允许粘贴。它会自己去点“允许粘贴”。如果总是询问，可以看看“设置 → App → 对应的 App”里有没有“从其他 App 粘贴”，改为“允许”。

如果 App 不接受粘贴，可以在**设置 → 键盘**里改用**屏幕键盘**，逐个轻点看到的按键，速度会慢一些。

## 安全和隐私

- **共享的整个屏幕（包括通知）和你的声音会发送给你选择的 AI 服务。** 请全程看着它操作，涉及密码、付款或私密内容前先停止共享。
- 付款前它应该先问你，而且只有你能点“允许”。但这是给模型的要求，不是 App 能强制保证的限制，请留意它的每一步。
- 只能用在你自己的、已解锁的 iPhone 上。

详见[隐私说明](Docs/zh-Hans/Privacy.md)和[安全](SECURITY.md)。

## 遇到问题

每个问题都有代码，例如 **MD-31**，并附带解决步骤。在[中文指南](Docs/zh-Hans/Troubleshooting.md)里可以按代码查找。

## 参与开发

`make linux` 不需要 Mac，约一分钟跑完全部逻辑测试。`make test` 在 Mac 上运行完整的离线测试。改了界面文字后运行 `python3 Tools/strings-check.py`，它会指出漏掉的翻译。

[架构](Docs/Architecture.md) · [开发](Docs/Development.md) · [贡献](CONTRIBUTING.md)

## 致谢和许可

采用 [Apache-2.0](LICENSE) 许可。绝大部分代码来自 PallavAg 的 Mobile Dive，操作循环的思路来自 MiniSkydive（没有复制它的代码）。完整的来源和许可见 [NOTICE](NOTICE)。

本项目是独立项目，与 Apple、OpenAI、OpenRouter、Mobile Dive 和 MiniSkydive 均无隶属关系。

<!-- Changed for iOS Dive. See NOTICE. -->
