#!/bin/bash
# The end of a call lets go of the phone: accessibility off, link closed, route
# off, also when iOS ends the app. Offline, with stand-ins for the phone.
set -euo pipefail
cd "$(dirname "$0")/../.."
work=$(mktemp -d "${TMPDIR:-/tmp}/flight-ending.XXXXXXXX")
trap 'rm -r "$work"' EXIT
part() { sed -n "/^    $1/,/^    }\$/p" iOS/App/FlightLive.swift; }
{
    echo 'import Foundation'
    sed -n '/^enum SoloPhase /p' iOS/App/Consent.swift
    sed -n "/^struct FlightScene:/,/^}\$/p" iOS/App/FlightPolicy.swift
    sed -n '/^final class TestRun:/,/^}$/p' iOS/App/FlightModel.swift
    # Without the inputs, which nothing here sends.
    sed '/^    func resolve(/,$d' iOS/App/FlightDriver.swift
    echo '}'
    cat <<'SWIFT'
@MainActor final class Live {
    enum Follow {case retry, prepare, start}
    enum Brain {case skydive, agent}
    var phase=SoloPhase.idle,fault:FlightFault?,status="",level:Float=0,lastAnswer:String?,ask:Int?
    var checking=false,checked=false,supportStep=SupportStep.idle,readyForLogin=false,signedIn=false,preparing=false
    var follow:Follow?,tries=0,restoreData=false,aloft=false,pending=false
    var link:FlightPath?,connector:Int?,ticket=UUID(),driver:FlightDriver?,others=[FlightDriver]()
    var tunnel:RecoveryTunnel?,capture:PhoneCapture?,session:Call?
    var call:Task<Void,Never>?,monitor:Task<Void,Never>?,watchdog:Task<Void,Never>?
    var started=0.0,taps=0,switches=0,retiredReads=[String:Int](),brain=Brain.skydive
    let app=UIApplication(),notices=Quiet(),voice=Quiet(),desk=Quiet(),connected=true
    var now:Double {ProcessInfo.processInfo.systemUptime}
    func audit(_ code:String){}
    func explain(_ problem:FlightFault?,path:FlightPath?=nil){fault=problem}
    func begin(test:Bool,prepare:Bool){}
    func enter(_ driver:FlightDriver,_ screen:PhoneCapture){
        ticket=UUID();self.driver=driver;capture=screen;tunnel=RecoveryTunnel();link=FlightPath();session=Call();phase = .live
    }
    var current:FlightDriver? {driver}
    func replace(_ old:FlightDriver) async->Bool {await replaceDriver(ticket,old:old) != nil}
    /// Only until the new one is in use. The old one may still be closing.
    func begin(_ old:FlightDriver) async->Bool {
        Task {await replaceDriver(ticket,old:old)}
        for _ in 0..<200 where driver===old {try? await Task.sleep(for:.milliseconds(5))}
        return driver !== old
    }
SWIFT
    grep '^    func stop(){' iOS/App/FlightLive.swift
    part 'func ending()'
    part 'private func finish('
    part 'private func replaceDriver('
    part 'private func letGo('
    echo '}'
} > "$work/End.swift"
[[ $(grep -c 'func ending()\|func finish(_ reason\|func replaceDriver\|func letGo\|func stop(){follow' "$work/End.swift") == 5 ]]
swiftc -swift-version 5 -parse-as-library iOS/App/{Words,FlightOpening,FlightFault,FlightSupport,ScreenPose,TapReceipt}.swift "$work/End.swift" Tests/Flight/Ending.swift -o "$work/ending"
"$work/ending"
