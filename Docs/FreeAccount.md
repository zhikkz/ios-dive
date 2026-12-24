# Install with a free Apple account

[中文](zh-Hans/FreeAccount.md)

It is the same app with one difference. Before it can control the phone, the app has to connect back to it. The normal build does that with its own VPN extension. The free build borrows LocalDevVPN or a VPN you already run, because Apple lets only paid teams sign a VPN extension.

> The free build hasn’t been checked on a real iPhone yet. Please [report](https://github.com/zhikkz/ios-dive/issues/new) what happens, with the report from Details in the app.

## What you need

- An iPhone with iOS 27 or later.
- A VPN that returns `10.7.0.1` to the phone, one of:
  - **LocalDevVPN.** Apple removed it from the App Store in December 2026. If you had it before, you can download it again from your purchases. It needs the VPN permission too, so **a free account can’t sign it**. Don’t delete a copy you have.
  - **sing-box, Clash Mi, Surge and others**, with one more line from [this table](Troubleshooting.md#keep-your-own-vpn).
- A way to sign: SideStore or a similar tool, which usually needs a computer once to install, or a Mac with Xcode 27.3.

**If you need a VPN to reach your AI service, take the second kind.** iOS runs one VPN at a time, and LocalDevVPN disconnects yours.

## Without a Mac

1. Open [the runs that passed](https://github.com/zhikkz/ios-dive/actions/workflows/checks.yml?query=event%3Apush+is%3Asuccess) on GitHub, choose the latest and download **iOSDive-free** at the bottom of the page. You have to be signed in. Unpack it to get `iOSDive-free.ipa`. Never take one from a pull request: anyone can open one, and the app would hold your pairing and accounts.
2. Import that file into your signing tool, and sign and install it with your own Apple ID.
3. Trust your developer certificate in Settings → General → VPN & Device Management.

The file isn’t signed and contains nobody’s account or device details. GitHub keeps it for 90 days. If it is gone, [open an issue](https://github.com/zhikkz/ios-dive/issues/new).

## With a Mac

Install [Homebrew](https://brew.sh) and [rustup](https://rustup.rs) if you don’t have them, then once:

```sh
brew install xcodegen
rustup toolchain install 1.95.0
rustup target add --toolchain 1.95.0 aarch64-apple-ios
xcodebuild -downloadComponent MetalToolchain
```

In the folder of this repository:

```sh
FLIGHT_FETCH_LOCKED=1 bash Tools/prepare.sh --free
open build/TestFlight/src/iOSDive.xcodeproj
```

Under Signing & Capabilities of iOSDive, choose your Personal Team and change the bundle identifier to one of your own. Then run it on the iPhone. `bash Tools/free-ipa.sh` makes the unsigned file from above.

## The first time

1. Connect the VPN you chose. In LocalDevVPN, tap Connect and allow the VPN. In your own VPN app, add the line from the table and connect again.
2. Open iOS Dive, pair as it says and tap **Check connection**.
3. If you forget to connect later, iOS Dive shows **MD-24**. Tap **Open LocalDevVPN**. It connects, brings you back, and the call you asked for goes on. If you use your own VPN app, connect it there, come back and start again.

## Limits of a free account

- The signature ends after 7 days and has to be renewed. The pairing and settings stay if you sign with the same account and don’t delete the app.
- An iPhone holds at most 3 such apps, and SideStore is one of them.
- LocalDevVPN stays connected after a call. While it is, other apps on the phone can reach that address as well, but can’t control the phone without a pairing. Disconnect it in LocalDevVPN when you don’t need it.
