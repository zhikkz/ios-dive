# Development

Use Xcode 27.3 with its iOS SDK, XcodeGen, Rust 1.95.0, Python 3 and a signing team supporting Network Extensions for both identifiers. For a free account see [below](#free-apple-account). For a first build on macOS from the repository root, run

```sh
brew install xcodegen
rustup toolchain install 1.95.0
rustup target add --toolchain 1.95.0 aarch64-apple-ios
xcodebuild -downloadComponent MetalToolchain
FLIGHT_FETCH_LOCKED=1 bash Tools/prepare.sh
open build/TestFlight/src/iOSDive.xcodeproj
```

The script checks the WebRTC 159 binary download against SHA-256, stages the vendored Rust sources with the pinned lockfile and generates a physical iPhone project. Later builds use the local crate cache. Edit iOS sources, then rerun preparation. Generated files are disposable. Internal Flight type names and existing storage keys remain for compatibility.

The app’s identifier is in iOS/app.yml and the extension’s in iOS/project.yml. Both belong to this repository. To sign with your own team, change both and the matching provider in iOS/App/RecoveryTunnel.swift, then adjust the archive assertions and tests. Do not share signing keys, tokens or pairing material.

## Free Apple account

`bash Tools/prepare.sh --free` generates the project without `iOSDiveRoute` and without entitlements, and `bash Tools/free-ipa.sh` packs an unsigned copy. [How to install it](FreeAccount.md).

`iOS/app.yml` has what both copies share. `project.yml` adds the extension, `free.yml` the link that LocalDevVPN uses to come back. There is no compile flag. `LocalRoute` in `FlightPort.swift` looks for the extension in the app that is running, so a copy whose extension a signing tool removed also works. Its owner then comes back from LocalDevVPN by hand.

## Adding a failure

Give it a new code in `FlightFault.swift`, a title of at most 38 characters, one or two sentences and the steps that fix it. Add the same code and title to `Docs/Troubleshooting.md`. Codes are never reused. `Tests/Flight/Faults.sh` checks both on a Mac, and `Tools/strings-check.py` compares them with `Docs/zh-Hans/Troubleshooting.md`.

## Changing words

English is the key. SwiftUI looks up `Text("…")`, titles and notes by itself, and `L("…")` in `Words.swift` does it for everything else. Put values in with `%@`, or `%1$@` and `%2$@` if Chinese needs another order. Then add the line to `iOS/App/zh-Hans.lproj/Localizable.strings`. `python3 Tools/strings-check.py` fails on a missing or unused text and on values that differ. Words for a model, marks in the report and queue names stay English. If the checker takes one for text, list it in `Tools/strings-same.json`.

Chinese follows Apple's own wording: 轻点, 设置, 通话, 配对, 你.

## Changing the loop

`RouterCall` is the loop for the owner's own models. What a short phrase means is in `SpeechCue.swift`, which has no state and is easy to extend. Add a phrase together with one that must not match, in `Tests/Flight/Cues.swift` or `Moves.swift`. Anything with timing belongs in `Tests/Flight/Call.swift`, which runs the real class against a made-up model, recognizer and phone. See [Smoothness](Smoothness.md).

## Changing the MCP mode

`Tools/mcp/tools.mjs` describes the steps to agents, and `PhoneMove` reads them. A new one needs both, and its name in `AgentCall`. `Tests/MCP/server.test.mjs` sends real requests to the server with a made-up phone. `Tests/Flight/Agent.sh` builds the phone’s real session, and `Tests/MCP/phone.mjs` plays agents and the owner against it. Both need Node 18. A change to the proofs needs a new number in each of their names, in both halves.

## Checks

- `make linux` runs the plain logic without a Mac: input policy, whole calls, stop words, loops, notices, receipts, startup, the route and the translations. It takes about a minute and needs Swift 6.2 or later and Python 3.
- `make test` runs those and the parts that need Apple's frameworks on macOS. Run it before every release.
- `.github/workflows/checks.yml` runs both, the Rust tests and an unsigned build for every push. It keeps the built Rust libraries for the next run. It uses no secrets, no signing and no phone. It also packs the free copy, which each run for a push keeps as iOSDive-free for 90 days.
- `.github/workflows/interface.yml` is the slow half: the Chinese screens, plain http on the own network and connecting a model, all in a simulator. It doesn't run for a push. Start it before merging into `main`, under Actions or with `gh workflow run interface.yml --ref <branch>`. A pull request to `main` starts it too.
- `make ui` creates a disposable iOS 27.2 simulator and exports screenshots under build/TestFlight. It uses local service doubles and never signs in.
- `bash Tests/Flight/Link.sh --vpn` after `Tools/prepare-media.sh` connects two real WebRTC ends, also inside a VPN that lets nothing through and over a proxy. It needs `sudo` for the VPN interface. `Tests/Flight/Ways.sh` checks the same choices without WebRTC.
- `make extended` after preparation runs the remaining asset, application name, gesture timing, native preparation, native connection and WebRTC checks. Offline host tests require a populated Cargo cache.
- `bash Tests/Flight/run.sh --preview fault-31 fault-42` captures any failure screen by its code.
- Debug builds can check a paired iPhone from the command line. `-selfcheck link` measures the port lookup, a silent port, a replaced connection and the full port search. `-selfcheck check` runs Check connection. `-selfcheck tap` runs the one-tap test. `-selfcheck speed` times taps, scrolls, typing, lookups on a heavy web page, and one trip to the Home Screen and back. Results are numbers in `Documents/selfcheck.json`. Release builds don’t contain this code.

  ```sh
  xcrun devicectl device process launch --terminate-existing --device <device> <bundle id> -- -selfcheck link
  ```

## Release

Increment CURRENT_PROJECT_VERSION in iOS/app.yml. It applies to both targets. Archive the iOSDive scheme with Release and a generic iOS destination. Run `python3 Tests/Flight/archive.py path/to/iOSDive.xcarchive`, export using App Store Connect signing with automatic build renumbering off, and verify the final app and extension signatures. Preserve the camera purpose string for the linked WebRTC SDK even though the app does not request camera access.

Upload only with authorization. Check processing and the account holder’s export declaration before requesting external review. Describe the independent login, device control, local tunnel and developer support flow accurately. An accepted upload does not establish on-device behavior.

<!-- Changed for iOS Dive. See NOTICE. -->
