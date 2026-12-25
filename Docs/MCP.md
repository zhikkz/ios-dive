# Let an agent in the cloud use this iPhone (MCP)

[简体中文](zh-Hans/MCP.md)

In this mode the phone isn’t run by a model the app calls, but by any agent that speaks MCP, such as Claude. You run a small server of your own, and both sides connect to it:

```
agent in the cloud ──token──▶ your server ◀──paired key── your iPhone
```

The iPhone only calls out. Nobody can connect to it from outside.

> It hasn’t been tried on a real iPhone or with a real agent in the cloud yet. The server, the protocol and the phone’s own session were tested against each other with real requests. See [what was checked](Checks.md).

## What you need

- A computer or cloud machine that stays on, with Node 18 or later. There are no packages to install.
- A public https address. Agents such as Claude come in from the internet, so an address on your own network won’t do.

## 1. Start the server

```sh
git clone https://github.com/zhikkz/ios-dive.git
cd ios-dive/Tools/mcp
node dive-mcp.mjs serve --url https://phone.example.com
```

`--url` is the address others use for it. By default it only listens on this machine, at port 8787, and something in front of it does https. Choose one:

- **You have a domain:** run [Caddy](https://caddyserver.com/docs/quick-starts/reverse-proxy) on the same machine. It gets a certificate by itself.

  ```sh
  caddy reverse-proxy --from phone.example.com --to 127.0.0.1:8787
  ```

- **No public address:** publish `http://127.0.0.1:8787` at a fixed https address with [Cloudflare Tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/) or [Tailscale Funnel](https://tailscale.com/kb/1223/funnel). A service that ends the encryption on the way could read what passes through, including pictures and tokens.
- **You have a certificate:** leave out the part in front and add `--listen 0.0.0.0:443 --cert cert.pem --key key.pem`.

Keep the address. After it changes, the phone has to be paired again.

## 2. Pair the iPhone

In another window:

```sh
node dive-mcp.mjs pair
```

It shows the address and a code of 25 characters. In iOS Dive, open Settings, Your AI, Cloud agent (MCP), enter both and tap **Pair**. The code works once, within ten minutes.

An iPhone that is still paired keeps its place when you pair it again, so tokens you gave out go on working. If you unpaired it in the app first or installed the app anew, it comes as a new iPhone: give your agents new tokens and remove the old one with `unpair`.

## 3. Give the agent a token

```sh
node dive-mcp.mjs token add Claude
```

Give each agent its own. A token is shown once and runs out after 30 days, or `--days`, up to 365. With `--look` it can only see the screen.

Then tell the agent:

- **Claude on the web, desktop and phone:** [add a custom connector](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp) for `https://phone.example.com/mcp`. Choose API key as the sign-in, sent as `Authorization: Bearer`, and enter the token.
- **Claude Code:**

  ```sh
  claude mcp add --transport http iphone https://phone.example.com/mcp --header "Authorization: Bearer dive_…"
  ```

- **Claude API:** in the [MCP connector](https://platform.claude.com/docs/en/agents-and-tools/mcp-connector), `url` is that address and `authorization_token` the token.
- **Other agents:** anything that speaks remote MCP (Streamable HTTP) and can send an `Authorization: Bearer` header. Clients that only sign in with OAuth don’t work yet, which probably includes ChatGPT on the web.

## 4. Start a session

Tap **Open for agents** on the iPhone and choose **Share Entire Screen**. Once the Home Screen appears, the agent can begin.

- The iPhone asks you before a new agent does anything. Until you allow it, it sees nothing and can do nothing. After a no, or three questions without an answer, it doesn’t ask again in that session.
- An agent can ask you something or send a message. Its name stands in front of whatever it says. What you write in the app reaches the agent at work with the result of its next step.
- Every picture has a number. For each tap, scroll or text the agent names the one it was looking at, and only the newest counts. Otherwise nothing is done and it gets the new screen. So steps it sends all at once, or after you went to another app or page, don’t land in the wrong place.
- Text needs the same page as well: if the screen or the name at its top changed since that picture, nothing is typed. On a page that never rests this holds a text up once or twice, then it goes through. Don’t open another chat of the same app while a long text is being typed, because only another app stops that.
- If you switch to another app while it types a long text, it stops at once and hears how much was typed.
- When you say no, or nothing, the steps it sent along with the question aren’t done either. When you press stop on the agent’s side, steps that haven’t begun are canceled. One the iPhone is already doing may still finish.
- End it at any time: stop sharing the screen, or go back to the app and tap the stop button. While iOS Dive is open, nothing is done and no picture is sent.
- Ten minutes without a step end the session.

An agent can’t start a session. That is on purpose: you start each one on the phone, and iOS also wants your yes to share the screen each time.

iOS only shares the screen together with the microphone, so it still asks for that. The sound is thrown away on the phone and never sent.

## How it is kept safe

| Where | What |
|---|---|
| Agent → server | Every request needs the token, without exception. The server only keeps its SHA-256, compares in constant time and checks again each time. Taking a token away counts at once: steps that wait are dropped, and one under way doesn’t get its picture |
| Pairing | The code has 125 random bits and is never sent. Both sides only prove that they know it. It works once |
| iPhone ↔ server | New keys for every session. Each message carries an HMAC-SHA256 proof and a rising number, checked both ways. Whatever was changed, repeated or made up isn’t acted on, and no step is done twice. This comes on top of https |
| Your yes | You start the session and you allow each new agent. Tokens that may only look are held to it on the server and again on the phone |
| Web pages | A page in a browser can’t call it |
| Strangers | At most 30 failures a minute from one address, with limits on sizes and on connections from each. A connection that proved nothing is closed at once. When there are too many, the oldest strangers go first, not your phone or an agent with a token |
| What is kept where | The phone’s key is in the Keychain and only readable while unlocked. The server’s files are readable by you alone, in `~/.ios-dive-mcp` |
| Log | `node dive-mcp.mjs log` lists who did what kind of step and when, without typed text, app names or pictures. Whoever was turned away is listed apart, by `log --refused` |

What it can’t do:

- **An agent you allowed sees the whole screen, including notifications.** Asking before it pays is something the agent is told, not a limit a program can enforce. Watch it, and stop sharing before anything with passwords or private content.
- Text on the screen can mislead an agent, such as a web page that says to send it a code.
- Whoever can sign in to the server can give themselves a token. You would still be asked about it on the phone.
- A token is a key. Keep it out of addresses, chats and repositories, and take it away as soon as you doubt it.

## Taking access away

```sh
node dive-mcp.mjs token list
node dive-mcp.mjs token revoke <token id>
node dive-mcp.mjs phones
node dive-mcp.mjs unpair <phone id>
```

On the phone, Settings, Your AI, Cloud agent (MCP) removes one agent, and Settings, Account and privacy unpairs from the server.

## When something is wrong

First see that the server can be reached from outside: `https://phone.example.com/healthz` should show `{"ok":true}`. Then try the token:

```sh
curl https://phone.example.com/mcp -H "Authorization: Bearer dive_…" -H "Content-Type: application/json" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/list"}'
```

| What you see | Why |
|---|---|
| The server didn’t accept this code | It ran out or was used, or the address differs from `--url` |
| The agent gets 401 | The token is mistyped, ran out or was taken away |
| The agent gets “The iPhone isn’t connected” | No session was started on the phone |
| The agent gets “The owner has to allow you” | Look at the phone, allow it and have the agent try again |
| The agent gets “may or may not have been done” | The session broke off and started again during that step. It isn’t sent again, so that nothing is done twice. The agent should look at the screen first |
| The phone says something in front of the server turned it away | A firewall or bot rule blocks requests below `/phone/`. Let them through |
| The phone can’t reach the server | It isn’t running, or the VPN during a session is in the way. After a short break the phone connects again by itself. A session ends after a minute without a connection |
