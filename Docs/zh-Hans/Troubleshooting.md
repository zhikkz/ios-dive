<a id="fix-a-problem"></a>

# 解决问题

iOS Dive 中的每个问题都有一个代码，例如 **MD-31**。App 会告诉你发生了什么、该怎么做。这一页列出了相同的步骤，并补充了更多背景。在 App 中轻点**详细信息**，可以拷贝报告。

<a id="try-these-first"></a>

## 先试试这些

1. 连接 Wi-Fi，保持 iPhone 解锁，并留在 iOS Dive。
2. 断开其他 VPN，或者[让 iOS Dive 共用你的 VPN](#keep-your-own-vpn)。
3. 重启 iPhone 并解锁。这会重启 iOS Dive 要连接的那项 iOS 服务。
4. 轻点**检查连接**，然后轻点**测试一次轻点**。这两项都不需要 ChatGPT 账户。

<a id="no-developer-mode"></a>

## 没有“开发者模式”

“开发者模式”在“设置 → 隐私与安全性”中，靠近页面底部。如果那里没有：

1. 连接 Wi-Fi，在 iOS Dive 中轻点**配对这台 iPhone**，让它保持等待。
2. 大约 10 秒后，在 App 切换器中关闭“设置”，再重新打开“隐私与安全性”。
3. 打开“开发者模式”，重启，解锁并确认。然后重新配对。

另一个项目[提到](https://github.com/barismd/BariStore/blob/main/docs/pairing.md)，等待配对会让这个开关出现。我们还没有在从未用过 Xcode 的手机上确认这一点。如果它没有出现，已知的办法是把 iPhone 连接到装有 Xcode 的 Mac 一次。请告诉我们哪种办法对你有用。

<a id="keep-your-own-vpn"></a>

## 让你自己的 VPN 保持连接

iOS 同一时间只能运行一个 VPN。通常，iOS Dive Local 会取代你的 VPN，直到通话结束，这期间访问 OpenAI 也就不会经过你的 VPN。

[用免费 Apple 账户签名的版本](FreeAccount.md)不自带 VPN，必须有一个能做到下面这件事的 VPN。

如果你的 VPN App 能把 `10.7.0.1` 指回这台 iPhone，iOS Dive 会发现这一点，直接使用它，并让你的 VPN 保持连接。你不需要在 iOS Dive 中更改任何内容。这时报告中会显示 `Route: your VPN`。

| App | 设置 |
|---|---|
| LocalDevVPN | 不用设置。它只做这一件事，所以访问 AI 服务时不经过 VPN（[来源](https://github.com/jkcoxson/LocalDevVPN)） |
| sing-box 1.12 或更高版本 | 在 `tun` 入站中加入 `"loopback_address": ["10.7.0.1"]`（[文档](https://sing-box.sagernet.org/configuration/inbound/tun/)） |
| Clash Mi 和其他 mihomo App | 在 `tun:` 下加入 `loopback-address: [10.7.0.1]`（[示例](https://github.com/StikDebug/StikDebug/blob/main/loopback.yaml)） |
| Surge 5.23 或更高版本 | 在增强模式（Enhanced Mode）下，将 `10.7.0.1/32` 加入 `tun-included-routes`，并在 `[IP Rewrite]` 下加入 `10.7.0.1 = reflect`（[文档](https://manual.nssurge.com/features/ip-rewrite.html)） |
| Shadowrocket 2.2.91 到 2.2.93 | 设置 → 其它（Misc 或 Other）→ Include Route 10.7.0.1/32（也可能显示为“包含路由 10.7.0.1/32”），然后重新连接。[2.2.94 中没有这一项](#shadowrocket-2294) |

这些设置来自各个 App 的文档，或其他在设备上运行的工具。我们没有测试过每一个 App。其他 VPN，包括 Tailscale 和大多数商业 VPN，都不提供这项功能。普通版会在通话期间取代它们，用免费 Apple 账户签名的版本则无法和它们一起使用。

### Shadowrocket 2.2.94

有人反映，2.2.94 中已经没有 Include Route（包含路由）开关。配置中的 TUN Included Routes 不能代替它。[还有人发现](https://github.com/nikiz24/shadowrocket-sidestore-rules)，无论如何都需要那个开关，而且如果列表中只有 `10.7.0.1/32`，就会缺少通往互联网的路由。如果你加过这一项，请将它移除。

在这个版本中，我们不知道还有没有别的办法。请让 Shadowrocket 保持原样，iOS Dive 会在通话期间使用自己的 VPN。之后再重新连接 Shadowrocket。用免费 Apple 账户签名的版本不自带 VPN，通话时请改为连接 LocalDevVPN，或使用上面列出的其他 App。如果你只有通过 VPN 才能访问 OpenAI，请使用上面列出的其他 App。

<a id="read-a-report"></a>

## 看懂报告

报告中只有固定的词语和数字，绝不会包含姓名、地址、账户信息、屏幕内容或你输入的任何文字。

| 报告中的行 | 含义 |
|---|---|
| `Route` | 连接走的是 iOS Dive Local，还是你自己的 VPN |
| `Pairing service: advertised` | iOS 说明了它正在使用的端口 |
| `silent · greeting no-answer port 49152` | 有程序接受了连接，但它不是配对服务 |
| `search-found 8953 ports` | 配对服务换了端口，iOS Dive 找到了它 |
| `renew-route` | 连接卡住了，所以 iOS Dive 建立了新的连接 |
| `ready · connected ok port 58104` | 安全连接已建立 |
| `Screens` | 在有两块屏幕的手机上：有几块屏幕、哪一块亮着、它的尺寸和方向 |
| `Shared picture` | 在有两块屏幕的手机上：iOS 给出的共享内容尺寸、最新的一帧，以及 iOS Dive 使用的部分。只有尺寸和方向。`SCStream` 后面带的数字是 iOS 自己的代码，说明共享为什么结束 |
| `Call` | 通话持续了多久，以及轻点、切换 App 和 Skydive 出错的次数 |
| `skydive-said · limit_exceeded backlog` | Skydive 报告了一个错误。第一个词是它自己对这个错误的叫法，第二个词是 iOS Dive 对它的判断 |

你可以[新建一个 issue](https://github.com/zhikkz/ios-dive/issues/new)来发送报告。请说明你当时在做什么，以及重启有没有帮助。

<a id="debug-text"></a>

## 屏幕上有调试或自动化的文字

iOS Dive 不会带来这样的文字。“自动化正在运行”（Automation Running）是 iOS 在 Xcode 的界面测试运行时显示的，一些控制手机的工具靠它工作，iOS Dive 不用。它也不打开投屏通道，所以不会像有些工具那样，在灵动岛留下电脑正在查看的标志。

如果还是看到了：

1. 如果 App 是从 Xcode 直接运行的，请在 Xcode 里停止，再从主屏幕打开。用[安装包](FreeAccount.md)安装就完全不经过 Xcode。
2. 如果这台 iPhone 上用过其他控制工具，它们的测试程序可能还在运行。重启 iPhone 就会结束。

iOS 自己的屏幕共享和麦克风标志在通话期间会一直显示。那是给你的提醒，任何 App 都不能去掉。

<a id="pairing"></a>

## 配对

### MD-10

**允许访问本地网络**

iOS 阻止了 iOS Dive 查找这台 iPhone。

1. 轻点“打开设置”，然后打开“本地网络”。
2. 如果没有这一项，请前往“设置 → 隐私与安全性 → 本地网络”，打开 iOS Dive。
3. 回到这里，再试一次。

iOS 只会询问一次本地网络权限。如果你轻点了“不允许”，就只能在“设置”中更改。

### MD-11

**请连接 Wi-Fi 后配对**

iOS 只能通过 Wi-Fi 配对。这个网络不需要能上网。

1. 关闭飞行模式，连接一个你信任的 Wi-Fi 网络。
2. 身边没有 Wi-Fi 时，用另一部手机的热点也可以。
3. 轻点“重新配对”。

### MD-12

**配对超时**

iOS 一直没有收到确认，iOS Dive 只好停止等待。

1. 轻点“重新配对”，然后马上前往“设置 → 隐私与安全性 → 开发者模式”。
2. 如果没有“开发者模式”，请等 10 秒，在 App 切换器中关闭“设置”，再重新打开。iOS Dive 等待配对时，它可能会出现。
3. 如果开发者模式没有打开，请打开它。重启后解锁并确认，再重新配对。
4. 选择 iOS Dive 并批准。

iOS Dive 会等四分钟，并在 App 外显示进度。如果 iOS 没有给它这段后台运行时间，它只能等大约 30 秒，所以请马上打开“设置”。

### MD-13

**配对没有完成**

iOS 建立了连接，但没有确认配对。

1. 轻点“重新配对”，然后在“开发者模式”中选择 iOS Dive。
2. 如果连续两次失败，请重启 iPhone。

### MD-14

**请保持 iPhone 解锁**

配对还没完成，手机就锁定了。

1. 解锁 iPhone，然后轻点“重新配对”。

### MD-15

**重新配对这台 iPhone**

iOS Dive 无法读取已保存的配对信息。

1. 解锁 iPhone，然后轻点“重新配对”。

### MD-16

**无法开始配对**

iOS Dive 无法启动配对服务。

1. 在 App 切换器中关闭 iOS Dive，再重新打开。
2. 轻点“重新配对”。如果仍然失败，请重启 iPhone。

<a id="local-vpn"></a>

## 本地 VPN

### MD-20

**请允许本地 VPN**

iOS 需要你批准添加 iOS Dive Local。它只会让这台 iPhone 连接自己。

1. 轻点“重试”，再轻点“允许”，然后输入锁屏密码。
2. 如果是公司或学校的 iPhone，管理员可能禁用了 VPN。

这个 VPN 配置只把一个私有地址 `10.7.0.1` 指回这台 iPhone。它没有服务器，也不传输任何互联网流量。

### MD-21

**本地 VPN 没有启动**

连接可能被其他 VPN 或 VPN 规则占用了。

1. 在“设置 → 通用 → VPN 与设备管理”中断开其他 VPN。
2. 如果某个 VPN 总是自动重连，请关闭它的“按需连接”。
3. 轻点“重试”。

### MD-22

**本地 VPN 断开了**

iOS Dive 正在使用的 VPN 断开了，通常是因为另一个 VPN 重新连接。

1. 关闭另一个 VPN 的“按需连接”，或者先断开它。
2. 如果 iOS Dive 当时共用的是你自己的 VPN，请重新连接它。
3. 轻点“重试”。

如果不想断开你的 VPN，请参阅[让你自己的 VPN 保持连接](#keep-your-own-vpn)。

### MD-23

**请关闭本地 VPN**

iOS Dive 无法确认 iOS Dive Local 已经关闭。

1. 在“设置 → 通用 → VPN 与设备管理 → VPN”中关闭 iOS Dive Local。
2. 回到这里，再试一次。

### MD-24

**请连接 LocalDevVPN**

这个版本的 iOS Dive 不自带 VPN，需要通过 LocalDevVPN 连接这台 iPhone。

1. 轻点“打开 LocalDevVPN”。它会自动连接，然后带你回到这里。
2. 第一次使用时，请自己打开 LocalDevVPN，轻点 Connect（连接）并允许添加 VPN。
3. 如果想保留你自己的 VPN，请让它把 `10.7.0.1` 指回这台 iPhone。见[让你自己的 VPN 保持连接](#keep-your-own-vpn)。

只有[用免费 Apple 账户签名的版本](FreeAccount.md)才会出现这个提示。Apple 只允许付费团队签名 VPN，所以 LocalDevVPN 本身也不能用免费账户重签。

2026 年 12 月，Apple 把 LocalDevVPN 从 App Store 下架了。以前下载过的话，仍然可以在 App Store 的已购项目里重新下载。没有下载过，请改用[能做到同样事情的 VPN App](#keep-your-own-vpn)。请不要修改 LocalDevVPN 里的地址，iOS Dive 只使用 `10.7.0.1`。

报告中的 `no VPN` 表示没有连接任何 VPN，`other VPN on` 表示你的 VPN 没有把 `10.7.0.1` 指回来。

<a id="opening-controls"></a>

## 打开控制功能

### MD-30

**开始时请先断开蜂窝网络**

只有蜂窝网络时，iOS 会拒绝新的控制连接。

1. 连接 Wi-Fi，或在控制中心打开飞行模式。
2. 轻点“重试”，等待 iOS Dive 完成连接。
3. 看到提示后再恢复蜂窝网络，通话会继续。

只有蜂窝网络时，iOS 会关闭配对服务。在 Wi-Fi 和飞行模式下，这项服务是开放的。在这两种情况下建立的连接，蜂窝网络恢复后仍会继续工作。

### MD-31

**控制服务没有运行**

iOS 目前没有在这台 iPhone 上提供控制服务。

1. 确认“设置 → 隐私与安全性”中的“开发者模式”已打开。
2. 连接 Wi-Fi。
3. 重启 iPhone，解锁后再试一次。重启会让这项服务重新运行。

iOS Dive 向 iOS 查询了这项服务的端口，试过常用的端口，然后又逐个试探了这台 iPhone 上其他所有的高位端口。没有一个端口以配对服务的身份响应。

### MD-32

**有其他 VPN 在响应**

iOS Dive 通过一个地址连接这台 iPhone，但响应这个地址的是其他程序。

1. 断开其他 VPN、代理和广告拦截 App。
2. 轻点“重试”。如果问题依旧，请重启 iPhone。

有超过 48 个端口接受了连接却没有响应，这说明有代理或 VPN 在替整个地址应答。

### MD-33

**重新配对这台 iPhone**

iOS 不再认可这次配对。更改锁屏密码、还原 iPhone，或在“开发者模式”中移除 iOS Dive 之后，都会出现这种情况。

1. 连接 Wi-Fi，然后轻点“重新配对”。
2. 在“设置 → 隐私与安全性 → 开发者模式”中选择 iOS Dive。

旧的条目仍会列在“开发者模式”中。你可以在那里将它移除。

### MD-34

**响应的不是这台 iPhone**

响应的设备无法证明自己是你配对的那台 iPhone。iOS Dive 在发送任何内容之前就停止了。

1. 断开其他 VPN，然后再试一次。
2. 如果你恢复或更换过 iPhone，请重新配对。

### MD-35

**配对验证卡住了**

iOS 有响应，但在确认配对之前停住了。

1. 保持手机解锁，然后轻点“重试”。
2. 如果连续两次失败，请重启 iPhone。
3. 还是不行？打开 iOS Dive 里的“设置”，选择“重新配对”。

### MD-36

**控制连接卡住了**

iOS 认出了这台 iPhone，但没有完成安全控制连接。iOS Dive 已经重试过了。

1. 重启 iPhone，解锁后再试一次。
2. 断开其他 VPN。
3. 如果问题依旧，请在 iOS Dive 的“设置”里选择“重新配对”。

其他在设备上运行的工具也报告过，在 iOS 27.2 和 27.2.1 上会这样卡住。iOS Dive 会打开新的路由，再试两次，之后才会显示这个问题。

### MD-37

**iOS 控制服务没有响应**

安全连接已建立，但 iOS 没有列出控制服务。

1. 等几秒钟，然后轻点“重试”。
2. 如果连续两次失败，请重启 iPhone。

### MD-38

**请解锁 iPhone**

手机解锁时，iOS 才会开放控制功能。

1. 解锁 iPhone，然后轻点“重试”。

### MD-39

**iOS Dive 出了点问题**

App 内部无法启动连接。

1. 在 App 切换器中关闭 iOS Dive，再重新打开。
2. 如果一直这样，请轻点“详细信息”并发送报告。

<a id="setting-up-controls"></a>

## 设置控制功能

### MD-40

**请打开开发者模式**

开发者模式打开时，iOS 才会提供这些控制功能。

1. 前往“设置 → 隐私与安全性 → 开发者模式”，将其打开。
2. 重启并解锁，轻点“打开”，然后输入锁屏密码。
3. 回到这里，轻点“重试”。

手机用过 Xcode 之后，通常就会出现“开发者模式”。在 iOS 27 上，有 App 正在等待配对时，它也可能会出现。请参阅[没有“开发者模式”](#no-developer-mode)。

### MD-41

**请连接 Wi-Fi**

设置需要下载 20.5 MB，要用一次 Wi-Fi。之后就可以使用蜂窝网络。

1. 连接一个可以上网的 Wi-Fi 网络。
2. 轻点“重试”。

### MD-42

**下载没有完成**

iOS Dive 无法从 GitHub 或备用来源 jsDelivr 获取 Apple 的控制文件。已下载完的文件会保留。

1. 确认当前 Wi-Fi 可以上网。
2. 如果你的网络屏蔽了这两个网站，请连接你平时用的 VPN，再轻点“重试”。下载会在本地 VPN 启动之前进行。

iOS Dive 会先试 GitHub，再试两个 jsDelivr 地址，每个试两次。它会接着下载没下完的部分，不会从头开始，并对照 App 内置的摘要检查每个文件。

### MD-43

**请腾出一些空间**

iOS Dive 无法保存控制文件。设置大约需要 60 MB 空间。

1. 查看“设置 → 通用 → iPhone 储存空间”。
2. 轻点“重试”。

### MD-44

**文件不匹配**

下载的文件与 iOS Dive 预期的不同，所以没有安装任何内容。

1. 轻点“重试”，重新下载一份。
2. 如果再次出现，请换一个网络。有些网络会替换下载的内容。

### MD-45

**iOS 没有提供签名请求**

iOS Dive 还没来得及请 Apple 批准控制文件，手机就停下了。

1. 保持手机解锁，然后轻点“重试”。
2. 如果连续两次失败，请重启 iPhone。

### MD-46

**无法连接 Apple**

这台 iPhone 的控制文件需要 Apple 批准，但 Apple 的签名服务器没有响应。

1. 确认当前 Wi-Fi 可以上网。
2. 关闭内容过滤或 DNS 拦截工具，它们经常会屏蔽 gs.apple.com。
3. 轻点“重试”。

这个请求通过 HTTPS 发送到 `gs.apple.com`，其中包含这台 iPhone 的标识符。Xcode 使用的也是这个服务器。

### MD-47

**Apple 没有批准这个版本**

Apple 的签名服务器拒绝为这台 iPhone 批准这些控制文件。

1. 到 GitHub 看看 iOS Dive 有没有新版本。
2. 如果你用的是 iOS 测试版，可能要等 Apple 下一次发布后才能支持。

### MD-48

**iOS 没有安装控制文件**

Apple 批准了文件，但 iOS 没有确认安装。iOS Dive 会先检查，不会直接重复安装。

1. 轻点“重试”，检查已安装的内容。
2. 如果仍未就绪，请重启 iPhone，再检查一次。

### MD-49

**iOS 还在准备**

控制文件已安装，但 iOS 还没有启动控制服务。

1. 等 30 秒，然后轻点“重试”。
2. 如果还要更久，请重启 iPhone。

### MD-50

**请重启 iPhone**

Apple 的控制文件已安装，但控制服务没有运行。

1. 重启 iPhone 并解锁。
2. 轻点“重试”。
3. 如果你在这台 iPhone 上使用 Xcode，连接一次也会更新这些文件。

### MD-51

**无法检查已安装的内容**

iOS 没有说明控制文件是否已经安装，所以 iOS Dive 没有做任何改动。

1. 保持手机解锁并连接 Wi-Fi，然后轻点“重试”。
2. 如果连续两次失败，请重启 iPhone。

### MD-52

**设置已暂停**

设置还没完成，iOS Dive 就离开了屏幕。

1. 让 iOS Dive 保持打开，然后轻点“重试”。已下载完的内容会保留。

<a id="screen-and-network"></a>

## 屏幕与网络

### MD-60

**iOS 没有提供屏幕状态**

控制功能已打开，但 iOS 没有说明最前面的是哪个 App。同一时间只能有一台设备查询。

1. 拔掉这台 iPhone 与 Mac 之间的连接线，或关闭 Xcode、Device Hub 和“辅助功能检查器”。
2. 关闭其他控制这台 iPhone 的 App。
3. 如果问题依旧，请重启 iPhone。

iOS 同一时间只响应一个辅助功能客户端。如果连接了一台打开着 Xcode、Device Hub 或“辅助功能检查器”的 Mac，这个位置可能会被它占用。

### MD-61

**请回到 iOS Dive**

有系统面板一直开着，所以设置停止了。

1. 关闭面板，让 iOS Dive 留在屏幕上，然后轻点“重试”。

### MD-62

**网络没有及时切换**

iOS Dive 一直在等你切换飞行模式或蜂窝数据。

1. 如果还需要蜂窝网络，请重新打开。
2. 准备好后，轻点“重试”。

### MD-63

**主屏幕没有打开**

iOS Dive 无法确认可以安全开始的位置。

1. 保持手机解锁并竖着拿，然后重新开始。

### MD-64

**设置用时过长**

设置没有在规定时间内完成，所以 iOS Dive 停止了。

1. 轻点“重试”。
2. 如果再次出现，请重启 iPhone。

### MD-65

**请重新打开蜂窝网络**

iOS Dive 停止时，这台 iPhone 处于离线状态。

1. 在控制中心关闭飞行模式，或重新打开蜂窝数据。

<a id="during-a-session"></a>

## 通话期间

### MD-70

**通话已结束**

屏幕上的信息会说明通话为什么结束。准备好后可以重新开始。

### MD-71

**麦克风已关闭**

没有麦克风，iOS Dive 听不到你说话。

1. 轻点“打开设置”，然后打开“麦克风”。

### MD-72

**iOS Dive 收不到你的屏幕**

收不到屏幕画面或麦克风的声音了。

1. 重新开始，打开“麦克风”，并选择“共享整个屏幕”。
2. 检查网络连接。如果你平时使用 VPN，请从“详细信息”打开指南，了解怎样让它保持连接。

要在通话期间使用 VPN，请参阅[让你自己的 VPN 保持连接](#keep-your-own-vpn)。

### MD-73

**无法连接 Skydive**

iOS Dive 无法与 OpenAI 开始或保持通话。App 会显示原因。

1. 检查网络连接，然后再试一次。
2. 如果你平时使用 VPN，它在这次通话中被本地 VPN 取代了。请从“详细信息”打开指南，了解怎样共用一个 VPN。

这种接入方式不是官方提供的，所以 OpenAI 随时可能更改它。账户被拒绝时会显示 [MD-76](#md-76)。

### MD-74

**ChatGPT 账户需要处理**

你的登录已过期，或没有获得批准。App 会显示原因。

请重新连接 ChatGPT。配对和设置都会保持不变。

### MD-75

**Skydive 结束了通话**

Skydive 报告了一个导致通话结束的问题，或者拒绝开始通话。App 会显示能从这个错误中了解到的内容。配对和设置不受影响。

1. 如果信息中提到用量上限，请在 ChatGPT 中查看你的 Skydive 用量，等用量额度重置后再开始。
2. 否则请轻点“重试”。如果一直这样，请从“详细信息”发送报告。

如果错误只是拒绝了某一个步骤，通话会继续。

### MD-76

**这个账户无法使用 Skydive**

OpenAI 拒绝了你连接的 ChatGPT 账户（HTTP 401 或 403）。这与你的 ChatGPT 套餐有关，与 iOS Dive 无关。iOS Dive 是免费的，没有套餐。

1. 查看你的 ChatGPT 套餐。按照 OpenAI 的说明，Pro 和 Business Premium 席位包含 Skydive，Plus 和 Business Standard 席位只有有限的试用。
2. 在欧洲经济区、英国和瑞士，只有 Business Premium 包含 Skydive。
3. 如果你有多个账户或工作空间，请在 iOS Dive 中退出登录，再连接正确的那一个。

套餐和适用地区会有变化。[OpenAI 的 Skydive 页面](https://help.openai.com/en/articles/20001745-using-skydive-on-your-mac)有最新的列表。

### MD-77

**你自己的模型没有响应**

你填写的地址没有响应，或者 iOS 不信任它的证书。App 会显示是哪一种。配对和设置不受影响。

如果模型在局域网里：

1. 确认电脑已开机，并且上面的模型服务允许局域网里的其他设备访问。大多数程序默认只允许本机访问。[怎样更改](OwnModel.md#局域网里的模型)
2. 让这台 iPhone 和那台电脑连接同一个 Wi-Fi。访客网络通常会把设备互相隔开。
3. 在 iPhone 的“设置 → 隐私与安全性 → 本地网络”中打开 iOS Dive。
4. 在这台 iPhone 的 Safari 里打开地址加上 `/models`，例如 `http://192.168.1.20:11434/v1/models`。如果 Safari 也打不开，请检查电脑和它的防火墙。

如果模型在网上：

1. 在“设置 → 你的 AI”中检查地址。
2. 检查网络连接，然后再试一次。
3. 如果你平时使用 VPN，它在这次通话中被本地 VPN 取代了。请参阅[让你自己的 VPN 保持连接](#keep-your-own-vpn)。

如果 App 提示 iOS 不信任证书：在自己的局域网里，地址请以 `http://` 开头。在其他地方，服务器需要有 iOS 认可的证书。

### MD-78

**你自己的模型拒绝了请求**

服务器有响应，但拒绝了请求。App 会显示它的说明，报告里只有错误编号。

1. 在“设置 → 你的 AI”中检查地址、密钥和模型，并在那里测试。
2. 模型必须能看图，并且会使用工具。很多模型只会其中一样。
3. 如果说明里提到 context 或 token 太多，请[把上下文长度调大](OwnModel.md#局域网里的模型)。
4. 如果说明里提到 `tool_choice` 或 parser，请在启动服务时打开工具调用。vLLM 需要 `--enable-auto-tool-choice` 和 `--tool-call-parser`。

### MD-79

**语音识别还没准备好**

使用自己的模型时，由这台 iPhone 把你说的话转成文字，但 iOS 还缺少所需的内容。

1. 先连接一次互联网，让 iOS 下载你的语言。
2. 在“设置 → 你的 AI → 高级 → 说话语言”中换一种语言。
3. 如果还是不行，请在“你的 AI”中改用 OpenRouter 或 Skydive，它们不需要这项功能。
