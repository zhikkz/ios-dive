# 隐私说明

[English](../Privacy.md)

iOS Dive 是独立的开源 App，由你自己构建。它没有自己的服务器、账户、统计或广告。本页说明代码实际做了什么，在 Mobile Dive 的隐私说明基础上改写。

## 开始通话前

- 配对信息、登录凭据和 OpenRouter 密钥只保存在 iPhone 的钥匙串中。
- 本地 VPN 只连接这台 iPhone 上的开发者服务。通话结束前，它可能会断开你的其他 VPN。用免费 Apple 账户签名的版本改为使用 LocalDevVPN 或你自己的 VPN App。**测试一次轻点**不会把屏幕或声音发送到任何地方。
- 如果缺少 Apple 的控制文件，设置过程会从 GitHub 上的社区镜像下载，连不上时改用 jsDelivr。它们都会收到下载请求。App 会校验这些文件，并把这台 iPhone 的标识符发送给 Apple 以获得批准。
- 打开**朗读回复**时，如果系统语言不是中文，App 会从 Hugging Face 下载一次英文语音。中文系统直接使用 iPhone 自带的声音。朗读的内容不会发送给任何人。

## 通话期间

**共享的是整个屏幕，包括通知和你切换到的每个 App**，直到你停止共享。

- **使用 Skydive 时**，OpenAI 会收到共享的屏幕、你的声音和你写下的回复。登录方式是非官方的，可能显示为 Codex。
- **使用 OpenRouter 时**，你的声音会发送给 ElevenLabs。处理请求期间，屏幕截图、你说的话和执行过的步骤会发送给你所选模型的提供商。你话快说完时，请求可能会提前发出。这些内容都经过 OpenRouter。App 会要求只使用不保留数据的模型服务，除非你在“高级”中更改。这个要求不包括语音识别。
- iOS Dive 没有中转服务器。以上服务分别适用 [OpenAI](https://openai.com/policies/privacy-policy/)、[OpenRouter](https://openrouter.ai/privacy) 和 [ElevenLabs](https://elevenlabs.io/privacy-policy) 的隐私政策。

## 剪贴板

键盘布局打不出的文字（例如中文）会用粘贴的方式输入。**这会替换你之前拷贝的内容**，而且文字之后会留在剪贴板里，其他 App 可以请求读取。如果你开启了通用剪贴板，它还可能同步到你的其他 Apple 设备。想避免这一点，可以在“设置 → 键盘”中选择**屏幕键盘**。App 不会读取你的剪贴板，除非你轻点“改为粘贴密钥”来填入 OpenRouter 密钥。

## 在你的手机上

报告只记录连接状态、时间和次数，不包含录音、截图、输入的文字、人名或 App 名称。只有你主动发送时，它才会离开手机。通知预览可能会在锁定屏幕上显示回答，可以在 iPhone 的“设置”中更改。

要清除所有内容，请在 App 的“设置 → 账户与隐私”中轻点**移除配对**（会同时删除本地 VPN），再退出登录，然后在“开发者模式”中撤销信任，最后删除 App。

有疑问请[新建 issue](https://github.com/zhikkz/ios-dive/issues/new)，不要写入私人信息。
