<p align="center"><img src="iOS/App/Assets.xcassets/LaunchMark.imageset/Art@3x.png" alt="" width="96"></p>
<h1 align="center">iOS Dive</h1>
<p align="center">Say what you need and watch it tap, swipe, type and switch apps on your iPhone. In Chinese and English.</p>
<p align="center"><a href="README.md">简体中文</a> · <b>English</b> · <a href="Docs/Troubleshooting.md">Fix a problem</a> · <a href="Docs/Development.md">Build from source</a></p>

iOS Dive runs on the iPhone itself, without a computer in between. It is a modified version of [Mobile Dive](https://github.com/PallavAg/mobile-dive) by PallavAg (Apache-2.0). It adds Chinese throughout, and borrows ideas from [MiniSkydive](https://github.com/MiG-NJU/MiniSkydive) by Nanjing University to feel quicker and calmer.

> **Early version, not yet tried on a real iPhone.** The logic has offline tests. The interface, the feel of the gestures and live calls still need a phone. [Checks](Docs/Checks.md) lists what was and wasn't verified. There is no TestFlight release. Build it with Xcode, or sign [the ready copy for a free account](Docs/FreeAccount.md) yourself.

## What is different from Mobile Dive

**Chinese.** The whole interface, faults, notifications and shortcuts. Instant commands such as 打开微信, 返回 and 往下滑一下 in either script. Apps open while you are still saying 打开微信给妈妈发…. Chinese, emoji and mixed text are pasted in one piece. Apps are found by their Chinese name even if the phone shows an English one. Replies are read in the right Chinese voice, and the app no longer takes them for a new request. Instant commands, opening apps mid-sentence and telling its own voice from yours work with your own model, not with Skydive.

**Your own model.** No particular service to sign up for. Enter an address: OpenRouter, another service or a computer on your own network. The app reads which models it has and tests them, you add what the list left out, and then combine one that sees with one that listens. Unless you pick another, your iPhone turns your voice into words itself. [How to connect it](Docs/OwnModel.md)

**Agents in the cloud (MCP).** Run a small server of your own, and agents that speak MCP, such as Claude, can see and use this iPhone. Each needs a token and your yes on the phone, and only acts during a session you start. Phone and server prove every message to each other. [How to set it up](Docs/MCP.md)

**Smoother.** Except for gestures and scrolling, these apply to **your own model**, since Skydive decides its own pace.

- **Stop means stop.** The first sound of “stop”, “wait” or 停 ends the work at once, without a model. If it turns out to be 停车场在哪 (where is the car park), it is a new request.
- **“Mhm” doesn't interrupt.** Small sounds and “okay” leave the work alone, unless it had asked you something.
- **It waits while you talk.** The next step holds until you finish, for up to six seconds. If your words were for somebody else, it goes on where it left off.
- **It starts thinking earlier.** Once the recognized words rest and the room is quiet, a request goes out. Until you have really finished, it only opens an app you named or does a whole simple command such as 返回. Nothing else touches the phone.
- **It doesn't go in circles.** Three taps without effect, or the same two or three pages over and over, and the model is told to try another way. If the model allows it, it also thinks one level harder. A tap that changed nothing is marked with a red cross in the next picture.
- **It remembers what was done.** Steps finished before you interrupted are noted, so nothing should be sent or bought twice.
- **Finer gestures.** Touch points every 8 ms instead of 16. Scrolls start and stop on a minimum-jerk curve and take no longer than before. On a slow link, late points are skipped instead of adding up.
- **Scrolls that land.** With a keyboard open the finger starts above it, and one swipe turns a full-screen video. It can press and hold, and stays in the open app. These three come from Mobile Dive 1.0 (31), whose author tried them on an iPhone. Here the starting point is chosen more carefully, and 往下滑 that moved nothing is done once more from above the keyboard.
- **No waiting for videos.** On a page with a video or an animation it finds out which part moves by itself, and only waits for the rest.

How each one works: [Smoothness](Docs/Smoothness.md).

## First call

You need an iPhone with iOS 27 or later, a Mac with Xcode 27.3 and a paid Apple developer account. [Build it](Docs/Development.md), then follow the steps below.

With a free Apple account, use [the copy without its own VPN](Docs/FreeAccount.md) together with LocalDevVPN, Clash or sing-box. It needs no Mac, but has to be signed again every 7 days.

1. On trusted Wi-Fi tap **Pair this iPhone**, allow Local Network and approve iOS Dive in Settings → Privacy & Security → Developer Mode. [No Developer Mode?](Docs/Troubleshooting.md#no-developer-mode)
2. Tap **Check connection** and approve the temporary VPN. If iOS needs Apple's control files, the app downloads 20.5 MB and sends Apple device details to approve them. Try **Test one tap** before signing in. Only step 1 needs Wi-Fi. [How the rest works without it](Docs/Troubleshooting.md#without-wi-fi)
3. Tap **Add your own model** (recommended). Enter the address of a server, such as `http://192.168.1.20:11434/v1` or `https://openrouter.ai/api/v1`, and a key if it needs one. Tap **Load the models** and pick one. It is saved once it passes a test. The server has to speak OpenAI's chat format, and the model has to see pictures and use tools. [More about it](Docs/OwnModel.md) **Use something else** offers two other ways: a [cloud agent](Docs/MCP.md) through your own server, and Skydive by OpenAI, which needs a ChatGPT account with access. Skydive is unofficial and experimental here, and the sign-in may appear as Codex.
4. Start a call and choose **Share Entire Screen**. Say “Open Calculator and multiply 47 by 29.”
5. Say “stop” at any time. To end the call, say goodbye, stop sharing, or return to the app and tap the stop button. Opening the app alone doesn’t end it.

**Typing.** iOS Dive types on a US keyboard, or on the one you choose under Settings → Keyboard. What that keyboard doesn't have is pasted, which **replaces what you copied**, and iOS may ask first. Choose **Chinese** if a Chinese keyboard is active, or **On-screen keyboard** to tap the keys instead.

**Your whole shared screen, including notifications, and your voice go to the AI service you choose.** Stay present, and stop sharing before anything sensitive. [Privacy](Docs/Privacy.md) · [Security](SECURITY.md)

## Credits

[Apache 2.0](LICENSE). Nearly all of the code is Mobile Dive by PallavAg. The ideas for the loop come from MiniSkydive, without copying its code. [NOTICE](NOTICE) has every source and license. Independent project, unaffiliated with Apple, OpenAI, OpenRouter, Mobile Dive or MiniSkydive.
