# 让云端 agent 操作这台 iPhone（MCP）

[English](../MCP.md)

在这个模式里，操作手机的不是 App 自己连接的模型，而是任何一个支持 MCP 的 agent，例如 Claude。你自己运行一台小服务器，agent 和 iPhone 都连到它：

```
云端 agent ──令牌──▶ 你的服务器 ◀──配对密钥── 你的 iPhone
```

iPhone 只会主动连出去，没有人能从外面连到它。

> 还没有在真机上，也没有用真实的云端 agent 试过。服务器、协议和手机端的会话已经用真实请求互相测过，见[验证记录](../Checks.md)。

## 需要什么

- 一台能一直开着的电脑或云主机，装有 Node 18 或更高版本。不需要安装别的包。
- 一个公网 https 地址。Claude 这类云端 agent 要从互联网连进来，所以局域网地址不行。

## 1. 启动服务器

```sh
git clone https://github.com/zhikkz/ios-dive.git
cd ios-dive/Tools/mcp
node dive-mcp.mjs serve --url https://phone.example.com
```

`--url` 填别人访问它时用的地址。它默认只监听本机的 8787 端口，由前面的程序负责 https。选一种：

- **有自己的域名**：在同一台机器上运行 [Caddy](https://caddyserver.com/docs/quick-starts/reverse-proxy)，它会自动申请证书。

  ```sh
  caddy reverse-proxy --from phone.example.com --to 127.0.0.1:8787
  ```

- **没有公网 IP**：用 [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/) 或 [Tailscale Funnel](https://tailscale.com/kb/1223/funnel) 把 `http://127.0.0.1:8787` 发布成固定的 https 地址。转发时它们会解开加密，所以理论上能看到经过的内容，包括截图和令牌。
- **已有证书**：不用前面的程序，直接加上 `--listen 0.0.0.0:443 --cert 证书.pem --key 私钥.pem`。

地址要固定。换了地址，就要重新配对。

## 2. 配对 iPhone

另开一个窗口：

```sh
node dive-mcp.mjs pair
```

它会显示地址和一个 25 位的配对码。在 iPhone 上打开 iOS Dive，进入“设置 → 你的 AI → 云端 agent（MCP）”，填入这两项，轻点**配对**。配对码十分钟内有效，只能用一次。

以后再次配对时，只要手机上原来的配对还在，它会保留原来的编号，已发的令牌继续有效。如果先在 App 里解除了配对，或重装了 App，它会成为一台新的 iPhone：请给 agent 重新发令牌，并用 `unpair` 移除旧的那台。

## 3. 给 agent 发令牌

```sh
node dive-mcp.mjs token add Claude
```

每个 agent 单独发一个。令牌只显示一次，默认 30 天后失效，可以用 `--days` 更改，最长 365 天。加上 `--look` 的令牌只能看屏幕，不能操作。

然后在 agent 那边填写：

- **Claude（网页、桌面和手机）**：[添加自定义连接器](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp)，地址填 `https://phone.example.com/mcp`，登录方式选 API key，以 `Authorization: Bearer` 发送，填入令牌。
- **Claude Code**：

  ```sh
  claude mcp add --transport http iphone https://phone.example.com/mcp --header "Authorization: Bearer dive_…"
  ```

- **Claude API**：在 [MCP connector](https://platform.claude.com/docs/en/agents-and-tools/mcp-connector) 里，`url` 填上面的地址，`authorization_token` 填令牌。
- **其他 agent**：只要支持远程 MCP（Streamable HTTP），并且能发送 `Authorization: Bearer` 请求头，就可以用。只支持 OAuth 登录的客户端目前用不了，ChatGPT 网页版很可能就是这样。

## 4. 开始会话

在 iPhone 上轻点**开放给 agent**，选择**共享整个屏幕**，回到主屏幕后，agent 就可以开始了。

- 每个新的 agent 第一次操作前，iPhone 都会问你是否允许。你同意之前，它看不到屏幕，也不能操作。拒绝它，或三次都没有回应，这次会话就不会再问。
- agent 可以向你提问或发消息。它的话前面都会标出它的名字。你也可以在 App 里写一句话，正在操作的 agent 会随下一步的结果收到。
- 每张截图都有编号。agent 的点按、滑动和输入都要写明是看着哪一张决定的，只有最新的那张才算数，否则不执行，只会收到新的屏幕。所以它一次发来好几步，或在你切换 App、换了页面之后才发来，都不会点错地方。
- 输入文字还要求页面没变：和那张截图相比，屏幕内容或顶部的名字变了，就不会输入。一直在动的页面最多拦一两次，之后会放行。正在输入长文字时，不要在同一个 App 里切到别的聊天，因为只有切换 App 才会让它停下。
- 如果你在它输入长文字的中途切换了 App，它会立即停下，并得知已经输入了多少。
- 你回答“不允许”或没有回答，它和问题一起发来的步骤也不会执行。你在 agent 那边按停止，还没开始的步骤就会取消；手机上正在做的那一步可能来不及停。
- 随时可以结束：停止屏幕共享，或回到 App 轻点停止按钮。只要打开 iOS Dive，操作就会暂停，也不会再发送截图。
- 10 分钟没有任何操作，会话会自动结束。

agent 不能自己开始会话。这是有意的：每次都要你在手机上开始，iOS 也要求每次由你同意共享屏幕。

iOS 只能连同麦克风一起共享屏幕，所以仍会请求麦克风。声音在手机上就被丢弃，不会发送。

## 怎样保证安全

| 环节 | 做法 |
|---|---|
| agent → 服务器 | 每个请求都要带令牌，没有例外。服务器只保存令牌的 SHA-256，用相同的时间比较，每次都重新检查，所以撤销立即生效：排队的步骤不再执行，正在进行的一步也拿不到截图 |
| 配对 | 配对码有 125 位随机，本身从不发送，双方只证明自己知道它。用一次就作废 |
| iPhone ↔ 服务器 | 每次会话都用新的密钥。每条消息都带 HMAC-SHA256 证明和递增的编号，双向检查。被改过、重放或冒充的消息都不会执行，同一步也不会做两次。这是在 https 之外再加的一层 |
| 你的同意 | 会话由你开始，新 agent 由你允许。“只看屏幕”的限制在服务器和手机上各检查一次 |
| 网页 | 浏览器里的网页不能调用它 |
| 陌生人 | 每个地址每分钟最多失败 30 次，请求大小和每个地址的连接数都有限制，没有通过验证的连接会立即关闭。连接太多时先断开最早的陌生连接，不影响你的手机和有令牌的 agent |
| 保存在哪里 | 手机的密钥在钥匙串里，只能在解锁时读取。服务器的文件只有你能读，在 `~/.ios-dive-mcp` |
| 记录 | `node dive-mcp.mjs log` 列出谁在什么时候做了哪一类操作，不包含输入的文字、App 名称或截图。被拒绝的连接另外记录，用 `log --refused` 查看 |

它做不到的：

- **被你允许的 agent 能看到整个屏幕，包括通知。** 付款前先问你，是给 agent 的要求，不是程序能强制的限制。请看着它操作，涉及密码或私密内容前先停止共享。
- 屏幕上的文字可能会误导 agent，例如网页里写着“请把验证码发给……”。
- 能登录这台服务器的人，就能给自己发令牌。不过新令牌仍要你在手机上同意。
- 令牌等于钥匙。不要放进网址、聊天或代码仓库。怀疑泄露就立即撤销。

## 收回权限

```sh
node dive-mcp.mjs token list
node dive-mcp.mjs token revoke <令牌编号>
node dive-mcp.mjs phones
node dive-mcp.mjs unpair <手机编号>
```

在手机上，“设置 → 你的 AI → 云端 agent（MCP）”里可以移除某个 agent，“设置 → 账户与隐私”里可以与服务器解除配对。

## 有问题时

先确认服务器能从外面访问，`https://phone.example.com/healthz` 应显示 `{"ok":true}`。再检查令牌：

```sh
curl https://phone.example.com/mcp -H "Authorization: Bearer dive_…" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

| 看到的 | 原因 |
|---|---|
| 服务器不接受这个配对码 | 已过期、用过了，或填的地址和 `--url` 不一样 |
| agent 收到 401 | 令牌打错、过期或已撤销 |
| agent 收到 “The iPhone isn’t connected” | 手机上还没有开始会话 |
| agent 收到 “The owner has to allow you” | 看一下手机，同意后让它再试一次 |
| agent 收到 “may or may not have been done” | 会话在这一步中途断开并重新开始。为了不做两次，这一步不会重发，让它先看屏幕 |
| 手机提示服务器前面的程序拒绝了它 | 防火墙或防机器人规则挡住了 `/phone/` 开头的请求，请放行 |
| 手机提示无法连接服务器 | 服务器没有运行，或通话期间的 VPN 挡住了它。短暂断网会自动重连，超过一分钟才会结束会话 |
