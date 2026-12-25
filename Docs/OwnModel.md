# Connect your own model

[简体中文](zh-Hans/OwnModel.md)

This is what iOS Dive starts with and recommends. You type the address: OpenRouter, another service, or a computer at home. No provider is filled in. Then you pick from the models that server has, one to see and tap and, if you like, another one to listen.

> This hasn't run on a real iPhone yet. The requests and the logic of a call have offline tests. [Checks](Checks.md) has the details.

## What it takes

- A server that speaks OpenAI's chat format, so an address with `/chat/completions`.
- A model that **sees pictures** and **uses tools** (tool or function calling). It needs both.
- Nothing for listening. Your iPhone turns your voice into words itself. iOS may have to download your language once. A speech model on the server is optional.

## Fill it in

After pairing and checking the connection, tap **Add your own model**. Change it later under Settings → Your AI.

1. **Address.** The base URL, such as `http://192.168.1.20:11434/v1`. `192.168.1.20:11434` is enough, and `http://` and `/v1` are added. For OpenRouter it is `https://openrouter.ai/api/v1`, or just `openrouter.ai`. The line below shows where requests really go.
2. **Key.** Only if the server asks for one. It stays in this iPhone's Keychain and is only sent to this address. Models at home rarely need it.
3. **Load the models.** The app asks the server what it has.
4. **Tap a model.** The app tests it first and only then saves it. It sends a drawn keypad, not your screen, and asks for one tap on it. Only a hit shows that the model can do this. **Test the next 10** tries several, with one request each. **Use anyway** keeps one that failed.

**Is a model missing?** Not every server has a list, and some leave models out. Type the full name in the field above the list and tap **Add**. It is tested like the others and stays in the list, also after you load it again.

If a server doesn't know a setting, the app words it differently or leaves it out, and remembers that.

## Mix them as you like

Settings → Your AI shows the server in use with these rows:

- **Sees and taps.** Any model from the list, or one you added.
- **Hears you.** **This iPhone** is recommended. It is the fastest, and the sound stays on the phone. You can also pick a speech model on the same server, for example if names are often misheard. The app then sends each sentence to `/audio/transcriptions` once you've finished it, and uses the words of the server instead. Commands such as “stop” and “Open Maps” still count at once, as the iPhone hears them. If the server takes longer than three seconds or fails, the words of the iPhone are used. A tap on a speech model tests it with a sentence in the voice of iOS.
- **Advanced.** What is sent with each request.
- **Other servers.** Add as many as you like and tap one to switch. Each keeps its own key, list and choices.

On OpenRouter a few things are different, because we know what it can do. The models that Mobile Dive tested come first, with their time and price. Under **Hears you** there are also two Scribe models by ElevenLabs that listen while you talk. The page shows what is left on a key that has a limit, and what the last call cost.

## A model at home

1. **Let the server accept other devices.** Most only listen to their own computer at first:

   | Program | How | Usual address |
   |---|---|---|
   | Ollama | Set `OLLAMA_HOST=0.0.0.0` in its environment before it starts | `http://<computer>:11434/v1` |
   | LM Studio | Turn on Serve on Local Network in the server settings | `http://<computer>:1234/v1` |
   | vLLM | Add `--host 0.0.0.0 --enable-auto-tool-choice --tool-call-parser <the one for your model>` | `http://<computer>:8000/v1` |
   | llama.cpp | Start `llama-server` with `--host 0.0.0.0 --jinja` and the model's `--mmproj` file | `http://<computer>:8080/v1` |

2. **Raise the context length to at least 16384.** The instructions, the tools and a picture take several thousand tokens together, and some programs start with 4096. If it is too short, the instructions are cut off, and the model taps at random or uses no tools. For Ollama set `OLLAMA_CONTEXT_LENGTH=16384`. LM Studio asks when it loads a model.
3. Put the iPhone and the computer on the same Wi-Fi and allow **Local Network** for iOS Dive. The computer's firewall has to let the port through.
4. The first request waits until the model is loaded. That can take a minute. If the server says that it is still loading (503), the app goes on trying for up to 90 seconds.

Unencrypted `http://` only works for addresses on your own network: `192.168.x.x`, `10.x.x.x`, `172.16–31.x.x`, `100.64–127.x.x` (Tailscale and others) and `.local` names. Anything else needs `https://`, or your screen and key could be read on the way. People on the same network may still be able to read `http://`, so use it only on one you trust. `10.7.0.1` is how the app reaches the phone's controls and can't be used here.

Away from that Wi-Fi the model at home is out of reach, unless you use a VPN of your own. iOS allows one VPN during a call. See [Keep your own VPN](Troubleshooting.md#keep-your-own-vpn).

## Adjust it

Everything is under Settings → Your AI → Advanced.

- **Slow.** Each step looks at a picture, so the model and the graphics card decide the speed. Choose smaller pictures or a smaller model, or turn thinking off.
- **Turn thinking off.** Long thoughts can use up the whole answer, and then nothing happens. Servers word this differently, so put it in **Request JSON**. For the Qwen3 family on vLLM that is `{"chat_template_kwargs":{"enable_thinking":false}}`.
- **Taps land beside the target.** Some models answer in pixels, others in thousandths. The test tells them apart, and you can choose yourself.
- **Spoken language.** It follows your iPhone. Pick one if it hears you wrong. A speech model gets the same choice.

Nothing answers: [MD-77](Troubleshooting.md#md-77). It says no: [MD-78](Troubleshooting.md#md-78). It can't listen: [MD-79](Troubleshooting.md#md-79).
