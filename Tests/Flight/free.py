"""Checks that a free Apple account can sign this copy: python3 Tests/Flight/free.py path/to/iOSDive.app"""
import ipaddress
import pathlib
import plistlib
import sys

app = pathlib.Path(sys.argv[1])
info = plistlib.loads((app / "Info.plist").read_bytes())
# iOS Dive looks for the extension to decide which route to use.
assert not list(app.rglob("*.appex")), "a free account can't sign a VPN extension"
assert not [path for path in app.rglob("*") if "luxtts" in path.name.lower()], "GPL word list"
assert not list(app.rglob("*.mobileprovision")) and not list(app.rglob("*.mobiledevicepairing")), "nobody's own files"
assert [kind["CFBundleURLSchemes"] for kind in info["CFBundleURLTypes"]] == [["iosdive"]], "the way back from LocalDevVPN"
assert info["BGTaskSchedulerPermittedIdentifiers"] == [info["CFBundleIdentifier"] + ".pairing.*"]
assert set(info["UIBackgroundModes"]) == {"audio", "screen-capture"}
# Plain http reaches the owner's own network and nothing else.
web = info["NSAppTransportSecurity"]
assert set(web) == {"NSAllowsLocalNetworking", "NSExceptionDomains"} and web["NSAllowsLocalNetworking"] is True
assert all(ipaddress.ip_network(place).is_private or place == "100.64.0.0/10" for place in web["NSExceptionDomains"]), "only private addresses"
assert "192.168.0.0/16" in web["NSExceptionDomains"], "a computer at home"
program = (app / info["CFBundleExecutable"]).read_bytes()
assert b"localdevvpn://enable" in program
assert b"selfcheck.json" not in program, "a release build"
assert (app / "zh-Hans.lproj/Localizable.strings").exists(), "Chinese"
print("Passed the checks for a free account")
