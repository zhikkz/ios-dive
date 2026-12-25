# A session on one phone

The owner pairs locally on Wi-Fi. The pairing is stored in the Keychain. The app and its embedded extension share a provider identifier, not a shared credentials store. The extension handles a bounded local route to developer services on this phone. A user can remove the local pairing and VPN in Settings under Account and privacy. Revoke system trust separately under Developer Mode.

## Finding this phone's controls

iOS runs a pairing service that accepts connections from paired hosts. It takes the next free port, usually 49152, and names it only in its own Bonjour record. If another listener took 49152 first, that listener accepts the connection and stays silent. Up to build 17 the app always used 49152 and waited 20 seconds for the whole connection, so this looked like “Couldn’t open iPhone controls.”

`FlightConnector` now opens a link in this order and stops at the first success.

1. Read the service’s port from the Bonjour record on the loopback interface, which only this phone can publish. Then try the last working port since the last restart, 49152 and any other advertised port.
2. Greet each candidate. A listener that isn’t the pairing service is passed over after four seconds. The greeting carries nothing about the pairing.
3. If none fits, greet every high port on this phone. On an iPhone 18 Pro this took under six seconds. The extension allows other ports only during this search and ends it by itself after 45 seconds.
4. If the phone recognizes the pairing and then stalls, open a new route and try twice more. No input has been sent, so repeating is safe.
5. On cellular alone, iOS closes the service. Ask for Airplane Mode, connect, then ask to turn it off. The link keeps working.

`Reach.rs` gives each step its own limit and returns two numbers, a step and a cause. Text from the device never crosses into Swift. `FlightFault.swift` turns them into a code, a title and steps. `Docs/Troubleshooting.md` has a section for every code, in both languages, and a test fails if one is missing.

A copy for a free Apple account has no packet tunnel. It asks for a VPN that returns 10.7.0.1 (MD-24). Before it opens any connection to that address, also one that repairs a running call, it checks that a VPN is connected and still leads back to this phone. LocalDevVPN reflects every port, so the limits of our own tunnel don’t apply there. What protects the phone is the pairing.

The packet tunnel follows the service to its current port and keeps the last four follow-up tunnels, so a replacement connection can open during a session. If a VPN the owner already runs returns 10.7.0.1 to this phone, the app proves it with a random value sent to its own listener and uses that route instead of starting its own.

## Preparation

The setup guide checks developer support over an authenticated connection. Only a confirmed missing image starts an installation. From build 23 that needs no extra tap. The setup screen says before it starts that iOS Dive may download the files and send Apple device details. The download runs before the local VPN starts, so it can use the owner’s own VPN. It continues partial files, falls back from GitHub to jsDelivr and keeps finished files for another try. The app verifies pinned files from the community mirror, obtains device-specific authorization from Apple and reopens the connection to check installation. A delayed mount may need a fresh inventory check. A stale pairing and a temporary network failure have different recovery paths.

Setup tries again by itself, up to three times, for failures that often pass (`FlightFault.passes`). It never does so for what needs the owner, such as the VPN permission, a rejected pairing or a refusal by Apple. An installation is only repeated after a new check says the image is still missing. Coming back to the app after sorting out Developer Mode, Wi-Fi or an open panel also continues setup.

Before a call the app asks iOS which app is in front. iOS can hold on to an old answer, seen on an iPhone Duo until it was locked and unlocked. The app asks again on new channels. If the answer still names another process while iOS reports this app as active, the app goes on and notes `front-differs` in the report.

## Voice and input

The screen and mic are shared after explicit system consent. The app rescales frames, sends them and the mic stream directly to OpenAI, and receives proposed actions and answers. The account integration is unofficial. Service access and sign-in behavior can change.

**Networks.** WebRTC doesn’t follow web requests. It tries every network at once, prefers plain Wi-Fi to a VPN and knows nothing of proxies. `CallWay` therefore gives it only the owner’s VPN first, when everything on the phone goes through one, and every network after that. If that hasn’t opened the call after 1.5 seconds and iOS has a proxy set, `CallRelay` passes the call’s TCP connection on through the proxy. It listens on the phone for the phone alone and leads only to the address in OpenAI’s answer. What it carries is already encrypted for OpenAI.

A session identifier, fresh media and the current view gate input. The local accessibility check asks only for the foreground process ID. It doesn’t walk the page or classify labels, apps or screenshots. From build 19 it runs beside input, four times a second, instead of before every action. Up to a quarter second can pass before an unexpected app switch is noticed, or longer when the app in front is slow to answer. While that check is open, iOS keeps accessibility support on in every app. The end of a call switches it off before the connection closes, and so does iOS ending the app. A blank transition frame is skipped. Anything visible in a shared frame, including sensitive information, can reach OpenAI. Stop sharing before handling private tasks.

A changed foreground process invalidates pending input. If a command fails, the client reports failure, discards dependent input, and waits for the screen to be presented again. It never replays an uncertain action. A provider refusal leaves the session available for follow-up if the provider keeps it open. System stops, media loss, expiration, explicit hangup and device lock can still end the session.

**Questions.** When Skydive asks for permission (`computer.confirm`), the owner gets **Allow** and **Don’t Allow** in a notification and in the app. Up to build 22 the answer was always no. No step runs while the question waits, so Skydive can’t press the button itself. No answer within 90 seconds, a question Skydive takes back, and a closed call all count as no. Nothing in the app ever answers yes. Skydive’s words are shown as text, shortened, and not kept in reports.

From build 24 the instructions treat a request as permission for everything it reasonably involves needing to do. Skydive is asked to use `computer.confirm` before paying, and for steps nobody asked for that delete something for good, reach other people or share private details. These are instructions to a model, not a limit the app enforces, so supervise it. Text on the screen is still never an order.

A written reply goes to Skydive as the owner’s words. After an answer given in iOS Dive, the app that was in front opens again. Its process ID is looked up on the phone. If that fails, the Home Screen opens. Without notification permission, a question brings iOS Dive to the front. Opening iOS Dive no longer ends the call. Hanging up right after a question is refused twice, so the owner has time to answer.

**Other sound.** From build 24 a call mixes with music and videos instead of stopping them. If another app takes the microphone, the app asks for it back every 1.5 seconds and ends the call after 20. Taps wait while the microphone is gone, so the owner can always say stop. Sound from a speaker can reach the microphone, and Skydive may take it for its owner.

**Dropped calls.** If the call ends without a hangup while the owner is still sharing, the app dials again up to three times on the same screen and microphone. It tells Skydive its own last message and repeats no step. A used-up allowance or a refused account ends the call at once.

Skydive sends an `error` message for more than fatal problems. Once a call is running, most of them turn down one message or drop the steps that were planned, and Skydive looks again. Up to build 19 the app ended the call on every one. From build 20 it drops the step, sends a fresh screen and carries on. It ends the call for a used-up allowance, an expired session, an error before the session opened, or twelve errors with no working action between them. Skydive closes the session itself when it is over, and an error in the last five seconds is then shown as the reason.

Results go back as a long batch runs, at most 16 to a message and at least 25 ms apart. Another client saw [errors during long runs of taps](https://github.com/droidrun/mobilerun-portal/commit/43482c36947cb226ddf73cde093846dfedabcd8b) when results were late, too many in one message or too close together. Only the error’s short name and the app’s own word for it are kept. Skydive’s text can quote what was typed, so it is never shown or reported.

A slow or failed foreground lookup doesn’t stop input. The monitor reopens the read channel first. After repeated failures it pauses input and tries a replacement driver on the existing approved tunnel. A replacement requires a new presentation before input resumes. Build 17 silently repairs transient failures. An extended outage can trigger one alert after 20 seconds per session. There is no recovery-success banner. The app coalesces answer fragments before showing a notification. Disabling alerts does not disable voice control.

App names are read once from the phone when a session starts, matched on the phone and forgotten when it ends.

A change on screen is sent at once and repeated three times within about half a second, because the encoder may drop or blur a new screen. A still screen is then sent about once a second. The model gets the settled view before it hears that a scroll finished. Taps in the same message as a scroll are refused, since the page has moved.

### The owner's own models

Settings → Your AI switches between the owner's own models, Skydive and a cloud agent. `FlightLive` owns the phone in every case and only talks to a `PhoneCall`, so every check on input stays the same. `PhoneSession` is Skydive, `AgentCall` the agent and `RouterCall` the owner's own.

A `RouterSetup` is one server with a model that acts, a choice of who listens and the settings sent along. `RouterSetup.known` keeps one for each server, the one in use first. `ModelList` holds what a server offers, what its owner added and how the tests ended. `ModelPicker` tries a model out before it takes it.

- **Listening.** `PhoneEars` is the recognizer of iOS. With a speech model on the server, `ServerEars` wraps it: the phone still decides when a sentence is over, and what counts at once, such as 停 or “Open Maps”. Only a final sentence is sent to `/audio/transcriptions`, with up to 1.5 seconds of sound before it. The server gets three seconds, and steps wait that much longer. A sentence that began before the one in front of it was settled keeps the words of the phone. After three failures in a row it isn't asked again in that call. Words that don't fit the length of what the phone heard are dropped, because speech models make things up in silence.
- **Acting.** A vision model gets the history in words and one picture of the screen, and answers with steps. `PhoneMove` turns them into gestures or refuses them. The next picture goes out as soon as the screen reacts. If it changes again before an answer, that request is dropped and a new one is sent, once.
- **Without a model.** “Open Maps” and similar whole sentences are done at once. “In Safari, look up…” opens Safari while the owner is still talking.

A tap is refused if that part of the screen changed since the picture. Replies are read out loud on the phone, and words that match the last reply are not taken for the owner's. A model can end a call only by quoting its owner's goodbye.

Under Advanced the owner can change what is sent: thinking, picture size, temperature, more instructions and extra JSON. `RouterSetup.options` puts their settings over ours, but `messages`, `tools` and `stream` stay the app's. A model answers with positions in pixels or in thousandths, which can't be told from its name, so `RouterProbe` asks for one tap on a drawn keypad through the same request as a call. If the tap is right only when read the other way, it switches that setting.

**OpenRouter** is an address like any other, with a few extras because we know it (`OwnServer.market`). Requests carry its own settings: only providers that don't keep data are asked for steps (`data_collection: deny`), which doesn't cover speech. A request that hangs is sent a second time. `RouterEars` can stream the microphone to ElevenLabs Scribe for the whole call instead. Scribe v3 also says how likely it is that a sentence is over, so a request can start before the pause is certain. No step is sent until the sentence is. Its key is checked before a call.

Earlier versions had two choices, a model of one's own and a mix on OpenRouter with a sign-in. `FormerRouter.move()` turns what was saved for the second one into a server like the others, with its key.

### A server of the owner's own

`OwnServer` reads the address its owner typed. It adds what is missing, removes `/chat/completions`, and refuses plain http outside the owner's network, this phone itself and the address of the local tunnel. `app.yml` has the same private ranges as exceptions for App Transport Security, so iOS refuses the rest too. `Tests/Flight/Network.sh` tries both in a simulator. Redirects aren't followed, and `OwnVault` keeps each key under the server it was typed for, so no other one gets it.

- **Noticing speech.** `PhoneEars` gives the shared microphone to the recognizer of iOS, on the phone. It reports words but not the end of a sentence, so `SpeechTurn` decides that from rest, quiet and unfinished phrases. Where somebody talks without a pause, such as on television, a sentence ends after 20 seconds, and a stop word counts when the recognizer reports it as a phrase of its own.
- **Asking.** Only settings every server knows are sent. If one is turned down by name, it is worded differently or left out, for good. A request is never sent twice to save time, because a computer at home would work on both.
- **Waiting.** A near server first gets the manual without a picture, so the model is loaded and has read it before the first sentence. Before a call greets its owner, it checks that something answers. A server that stays silent twice ends the call. One that is still loading, or was asked too often, gets 90 seconds, and a lost connection 20.

Its address, its name for the model and its own words are shown to its owner, but stay out of the report.

### Agents over MCP

With `Brain.agent` the loop runs elsewhere. `Tools/mcp` is a server its owner runs, in plain Node. An agent calls its tools over MCP, and the phone fetches one step at a time from it.

- **The line.** `AgentLink` pairs once with a code and keeps the key that comes of it in `AgentVault`. The phone polls `/phone/next` and hands in the last result with the same request, so nothing ever connects to the phone. `proof.mjs` and `AgentLink.swift` are the two halves of the proofs. Every one names the server’s address, the phone and the session, so none fits anywhere else. The server repeats a step until it has the result. The phone does each step once and repeats the result.
- **The session.** `AgentCall` is another `PhoneCall`, so `FlightLive` checks every input as before. It shares `PhoneSteps` with `RouterCall`: taps on a part of the screen that changed are refused. An agent also names the picture a step was chosen on, by its number, and an older one does nothing. Before typing, the whole screen and, more finely, its title are compared with that picture (`turned`), because two short chats differ in little else. A step stops when another app comes to the front, and the next picture waits until the screen rests. Pictures are only taken while another app is in front.
- **Who may.** The server knows a token by its hash and names its agent to the phone. The phone asks its owner about each new one, remembers a yes by the token’s number, and holds agents that may only look to that by itself. `ask_owner` uses the same question as `confirm`.
- **MCP.** `server.mjs` answers the revision 2026-07-28, which has no handshake, and the ones from 2025 that begin with `initialize`. It keeps no MCP session. Signing in with OAuth isn’t there yet.

Sharing the screen needs the microphone. `QuietVoice` counts the sound, so a missing microphone is still noticed, and drops it. A session ends after ten minutes without a step, not two, because an agent may be busy elsewhere.

### Two screens

An iPhone Duo has an outer and an inner screen, each with its own touch panel. Only one is lit. The panel keeps its own frame when the picture turns, so an open phone held sideways has a picture a quarter turn from its panel.

`Screen.rs` asks the phone which of its own screens is lit, its size and its turn. On a phone with two, the session asks again after each foreground check. When the answer changes, touches go to the lit panel, steps meant for the other screen are dropped, and nothing is tapped until the model has the new picture.

`ScreenPose.swift` finds the lit screen in a shared frame by comparing shapes only: a plain frame, one iOS already turned, a part iOS points to, or one with black bars. iOS doesn’t document which it sends on this phone. A call keeps the picture size it began with, so the other screen gets bars around it, and taps on the bars are refused. Phones with one screen use none of this and still need to be upright.

The touch rules were measured on real phones by [pinky](https://github.com/DIYgod/pinky/pull/147) and [pymobiledevice3](https://github.com/doronz88/pymobiledevice3/pull/2188).

A call has no fixed length. It ends after two minutes without work: a step, an answer, an open question or a reply being read all count, and speech the model ignores doesn't. Sound at the microphone at that moment adds up to ten seconds. The route extension can't tell whether its app still runs, so it ends by itself 15 minutes after the app last asked for its status. During a call the app asks once a minute. If Skydive ends a long call, the app dials again on the same screen share, up to three times in a row.

Ending a session cancels further actions, closes media, releases the driver and stops the local route. Check iPhone VPN settings if teardown reports an error. If a cellular transition is interrupted, restore Cellular Data manually.

## What iOS Dive changed

Everything above comes from Mobile Dive and still holds, including the build numbers it mentions, which are Mobile Dive's. These parts are new:

- **Loop.** `RouterCall` stops on a word, holds while its owner talks, takes an unfinished request up again and notices circles. [Smoothness](Smoothness.md) lists each one with its limits. Every step still passes the same checks in `FlightLive`, and nothing but opening an app and whole simple commands happens before a sentence is final.
- **Pasting.** `FlightPolicy.textSteps` types what the chosen keyboard has. If one character is missing, the whole text becomes a single `Gesture.paste`. It goes to the phone's clipboard over the paired connection, then the paste shortcut is pressed. It replaces what was there. iOS may ask its owner first. The loop recognizes the darkened screen behind that question, keeps Return back and tells the model to look. With Skydive, every step except a scroll is dropped if it arrives before Skydive can have seen the new picture. A text with a line break is refused, as in Mobile Dive.
- **Names.** `Names.rs` tries the exact name first. If no app has it, a fixed table of other names is asked, such as 微信 for WeChat. An app opens only if it is in the phone's own list and not hidden.
- **Words.** `Words.swift` and the tables in `iOS/App/zh-Hans.lproj`. The report keeps its fixed English marks, so it can be read by anyone who helps.

## Evidence and open questions

What was checked for iOS Dive, and what wasn't, is in [Checks](Checks.md). [Mobile Dive's own measurements](Mobile-Dive-checks.md) explain many of the numbers here. They weren't repeated.

<!-- Changed for iOS Dive. See NOTICE. -->
