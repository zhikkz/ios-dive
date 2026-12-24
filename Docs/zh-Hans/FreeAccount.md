# 用免费 Apple 账户安装

iOS Dive 本身是免费的，这里说的“免费”指你的 Apple 账户。免费账户版和普通版是同一个 App，只差一处：操作手机前，App 要先“连回”这台 iPhone，普通版用自带的 VPN 扩展完成，免费账户版借用 LocalDevVPN 或你自己的 VPN。原因是 Apple 只允许付费团队签名 VPN 扩展。

> 免费账户版还没有在真机上验证过。遇到问题请[告诉我们](https://github.com/zhikkz/ios-dive/issues/new)，并附上 App 里“详细信息”中的报告。

## 需要准备

- iOS 27 或更高版本的 iPhone。
- 一个能把 `10.7.0.1` 指回本机的 VPN，二选一：
  - **LocalDevVPN。** 2026 年 12 月已从 App Store 下架，以前下载过的人可以从已购项目重新下载。它自己也需要 VPN 权限，**不能用免费账户重签**，所以已经装好的请不要删除。
  - **sing-box、Clash Mi、Surge 等。** 按[这张表](Troubleshooting.md#keep-your-own-vpn)加一行设置。
- 一种签名方式：SideStore 之类的工具（第一次安装它通常要用一次电脑），或装有 Xcode 27.3 的 Mac。

**平时要靠 VPN 才能访问 AI 服务的话，请选第二种。** iOS 同一时间只能运行一个 VPN，连上 LocalDevVPN 时，你自己的 VPN 会断开。

## 没有 Mac：用 SideStore 之类的工具

1. 在 GitHub 上打开[成功的构建](https://github.com/zhikkz/ios-dive/actions/workflows/checks.yml?query=event%3Apush+is%3Asuccess)，点最新的一次，下载页面底部的 **iOSDive-free**（需要登录 GitHub）。解压后得到 `iOSDive-free.ipa`。不要下载来自 Pull Request 的文件：任何人都能提交，而这个 App 会保存你的配对信息和账户。
2. 用签名工具导入这个文件，以你自己的 Apple ID 签名并安装。
3. 在“设置 → 通用 → VPN 与设备管理”中信任你的开发者证书。

这个文件没有签名，也不含任何人的账户或设备信息。GitHub 只保留 90 天，如果已经过期，请[告诉我们](https://github.com/zhikkz/ios-dive/issues/new)。

## 有 Mac：用 Xcode

先装好 [Homebrew](https://brew.sh) 和 [rustup](https://rustup.rs)，然后运行一次：

```sh
brew install xcodegen
rustup toolchain install 1.95.0
rustup target add --toolchain 1.95.0 aarch64-apple-ios
xcodebuild -downloadComponent MetalToolchain
```

再到本项目的文件夹里运行：

```sh
FLIGHT_FETCH_LOCKED=1 bash Tools/prepare.sh --free
open build/TestFlight/src/iOSDive.xcodeproj
```

在 iOSDive 的 Signing & Capabilities 中选择你的 Personal Team，把 Bundle Identifier 改成你自己的，然后运行到 iPhone 上。`bash Tools/free-ipa.sh` 会生成上面那个未签名的 ipa。

## 第一次使用

1. 连接你选的 VPN。用 LocalDevVPN 的话，轻点 Connect（连接）并允许添加 VPN。用自己的 VPN App 的话，按表格加上那一行，再重新连接。
2. 打开 iOS Dive，按提示配对，然后轻点**检查连接**。
3. 以后如果忘了连接，iOS Dive 会显示 **MD-24**。轻点**打开 LocalDevVPN**，它会连接好并带你回来，刚才要开始的通话会接着进行。如果用的是自己的 VPN App，请在那里连接，再回来重新开始。

## 免费账户的限制

- 签名 7 天后过期，需要重新签名。配对信息和设置会保留，前提是用同一个账户重签，而且不删除 App。
- 一台 iPhone 最多同时装 3 个这样的 App，SideStore 自己也算一个。
- LocalDevVPN 会一直保持连接，不会随通话结束而断开。连接期间，手机上的其他 App 也能访问这个地址，但没有配对就无法控制手机。不用时可以在 LocalDevVPN 里断开。
