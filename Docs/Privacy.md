# Privacy

[简体中文](zh-Hans/Privacy.md)

iOS Dive is an independent open-source app. You build it yourself, or sign the copy that this repository’s checks build from the same source. It has no server, account, analytics or advertising of its own. This page describes what the code does. It builds on Mobile Dive's notice.

## Before a call

- Your pairing, your sign-in and your keys stay in the iPhone's Keychain.
- The local VPN connects only to developer services on this iPhone. It can disconnect another VPN until the call ends. A copy for a free Apple account uses LocalDevVPN or your own VPN app for this instead. **Test one tap** sends neither your screen nor your voice anywhere.
- If Apple's control files are missing, setup downloads them from a community mirror on GitHub, or from jsDelivr if GitHub can't be reached. It uses cellular data only if you agree. The files stay on the phone. Both see the download request. The app checks the files and sends identifiers of this iPhone to Apple, which has to approve them.
- With **Speak replies** on, an English voice is downloaded once from Hugging Face, unless your iPhone is set to Chinese. Then the phone's own voices are used. What is read out isn't sent to anyone.

## During a call

**Your entire screen is shared, including notifications and every app you switch to**, until you stop it.

- **With your own model**, pictures of your screen, your words and the steps taken go to the address you entered, and nowhere else. If you talk, a request can go out just before you finish the sentence. Your iPhone turns your voice into words itself, and the sound isn't sent anywhere. That changes only if you pick a speech model under **Hears you**. Then the sound of what you say goes to the same address, too. What happens there is up to whoever runs that server. An address that begins with `http://` isn't encrypted, so others on the same network may be able to read it. The app only allows that on your own network. iOS may download your spoken language from Apple.
- **If that address is OpenRouter**, it passes everything on to the company that runs the model you picked. The app asks for model services that don't keep data, unless you change that under Advanced. That doesn't cover speech models. With Scribe, the whole call's sound goes to ElevenLabs.
- **Testing a model** sends a drawn keypad, or a sentence in the voice of iOS. Never your screen or your voice.
- **With Skydive**, OpenAI receives the shared screen, your voice and what you write. The sign-in is unofficial and may appear as Codex.
- **With a cloud agent (MCP),** pictures of the screen and the result of each step go through the server you run yourself to the agents you allowed on the phone, and so does what you write in the app. A picture is only sent when an agent asks for a step. What the microphone hears is thrown away on the phone. The server keeps no pictures, only who did what kind of step and when. What an agent’s provider does with what it gets is up to them. [How it is kept safe](MCP.md#how-it-is-kept-safe)
- iOS Dive has no relay in between. For Skydive, OpenRouter and Scribe, the privacy policies of [OpenAI](https://openai.com/policies/privacy-policy/), [OpenRouter](https://openrouter.ai/privacy) and [ElevenLabs](https://elevenlabs.io/privacy-policy) apply.

## Clipboard

Text your keyboard layout can't type, such as Chinese, is pasted. **That replaces what you had copied**, and the text stays on the clipboard afterwards, where other apps can ask for it. If you use Universal Clipboard, it may reach your other Apple devices. Choose **On-screen keyboard** under Settings → Keyboard to avoid this. The app never reads your clipboard, except when you paste into one of its fields, such as a key.

## On your phone

Reports hold connection states, times and counts. They leave out recordings, screenshots, typed text and names of people or apps. They leave the phone only if you send them. Notification previews can show answers on the Lock Screen. Change that in iPhone Settings.

To remove everything, open Settings in the app. Under **Account and privacy** tap **Remove pairing**, which also deletes the local VPN. Then tap **Remove address and key**, or **Remove all addresses and keys** if you added several servers. With ChatGPT it is **Sign out**, and with a cloud agent **Unpair from your server**. This covers the AI in use, so choose each one you ever connected under **Your AI** and repeat it. Then revoke trust under Developer Mode and delete the app. Deleting the app alone can leave keys in the Keychain.

Questions: [open an issue](https://github.com/zhikkz/ios-dive/issues/new), without private details.
