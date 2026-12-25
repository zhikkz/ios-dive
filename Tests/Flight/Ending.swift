#if !os(macOS) && !os(Linux)
#error("This test double must never ship on a phone")
#endif
import Foundation

/// What is let go of at the end of a call, and in which order. The real
/// FlightDriver and the end of FlightLive run here. Only the native library,
/// the screen, the VPN and the phone's own services are stand-ins.
final class Log: @unchecked Sendable {
    private let lock = NSLock()
    private var all = [String]()
    func add(_ one: String) { lock.withLock { all.append(one) } }
    func take() -> [String] { lock.withLock { defer { all = [] }; return all } }
}
let log = Log()

// MARK: The native library
struct FlightReach { var stage: Int32 = 0, cause: Int32 = 0, stage_ms: UInt32 = 0, total_ms: UInt32 = 0 }
struct FlightSweep { var tried: UInt32 = 0, silent: UInt32 = 0, total_ms: UInt32 = 0 }
nonisolated(unsafe) var links = 0, slow: UInt32 = 0, lazy = 0, front = #"{"ok":true,"pid":77}"#
typealias Words = UnsafeMutablePointer<CChar>
func flight_reach_open(_ port: UInt16, _ bytes: UnsafePointer<UInt8>?, _ count: Int, _ stop: UnsafePointer<UInt8>?, _ out: inout FlightReach) -> OpaquePointer? {
    links += 1
    return OpaquePointer(bitPattern: links)
}
func name(_ device: OpaquePointer?) -> String { device.map { "\(Int(bitPattern: $0))" } ?? "none" }
func rr_flag_raise(_ flag: UnsafeMutablePointer<UInt8>) { flag.pointee = 1 }
func rr_device_stop_at(_ d: OpaquePointer, _ stop: UnsafePointer<UInt8>) {}
func rr_device_bare_inputs(_ d: OpaquePointer, _ on: Bool) {}
func rr_device_close(_ d: OpaquePointer) { log.add("link \(name(d)) closed") }
func rr_string_free(_ text: Words) { free(text) }
func flight_context_new() -> OpaquePointer? { OpaquePointer(bitPattern: 900 + links) }
func flight_context_reset(_ c: OpaquePointer) { log.add("reader reset") }
/// With a device, iOS is told to switch accessibility off.
func flight_context_free(_ c: OpaquePointer, _ d: OpaquePointer?, _ ms: UInt32) { log.add(d == nil ? "reader closed" : "accessibility off \(name(d))") }
func flight_context_read(_ c: OpaquePointer, _ d: OpaquePointer, _ ms: UInt32) -> Words? { if slow > 0 { usleep(slow * 1000) }; if lazy == Int(bitPattern: d) { usleep(700_000) }; return strdup(front) }
func flight_names_new() -> OpaquePointer? { OpaquePointer(bitPattern: 800) }
func flight_names_free(_ n: OpaquePointer?) {}
func flight_names_load(_ n: OpaquePointer?, _ d: OpaquePointer) -> Bool { true }
func flight_warm(_ d: OpaquePointer) -> Bool { true }
func flight_reach_sweep(_ p: UnsafePointer<UInt16>?, _ n: Int, _ ms: UInt32, _ stop: UnsafePointer<UInt8>?, _ out: inout FlightSweep) -> UInt16 { 0 }
func flight_screen_read(_ d: OpaquePointer, _ ms: UInt32) -> Words? { nil }
func flight_image_probe(_ d: OpaquePointer) -> Int32 { 0 }
func flight_image_refresh(_ d: OpaquePointer) -> Int32 { 0 }
func flight_image_installed(_ d: OpaquePointer) -> Int32 { 0 }
func flight_image_request(_ d: OpaquePointer, _ path: String, _ out: inout UnsafeMutablePointer<UInt8>?, _ n: inout Int) -> Int32 { 0 }
func flight_image_free(_ p: UnsafeMutablePointer<UInt8>, _ n: Int) {}
func flight_image_install(_ d: OpaquePointer, _ path: String, _ p: UnsafePointer<UInt8>?, _ n: Int) -> Int32 { 0 }
func rr_device_tap(_ d: OpaquePointer, _ x: Double, _ y: Double) -> Words? { nil }

// MARK: The rest of a call
enum FlightPort { static let usual: UInt16 = 49152; static func remembered() -> UInt16? { nil } }
enum PairStore { static func read() throws -> Data { Data([1]) } }
enum PhoneSpeech { static func rest() async { log.add("speech rests") } }
@MainActor final class UIApplication {
    enum State { case active }
    var applicationState = State.active, isProtectedDataAvailable = true, isIdleTimerDisabled = true
    struct Grace: Equatable { static let invalid = Self() }
    func beginBackgroundTask(withName: String) -> Grace { Grace() }
    func endBackgroundTask(_ id: Grace) {}
}
@MainActor final class PhoneCapture {
    var note: String?, onReady: (() -> Void)?, onEnd: ((String?) -> Void)?, slow = 0
    func stop() async { try? await Task.sleep(for: .milliseconds(slow)); log.add("screen stopped") }
}
@MainActor final class RecoveryTunnel {
    static var slow = 0
    func holds() async -> Bool { try? await Task.sleep(for: .milliseconds(Self.slow)); return true }
    func close() async -> Bool { log.add("route off"); return true }
}
@MainActor final class FlightPath {
    enum Kind { case wifi, cellular }
    var kind = Kind.wifi
    func fact(_ name: String, _ value: String) {}
    func mark(_ stage: String, note: String? = nil) {}
    func close() {}
}
@MainActor final class Call { var errors = 0; func close() { log.add("call closed") } }
@MainActor struct Quiet { func finish(_ message: String? = nil) {}; func withdraw() {} }

@main struct EndChecks {
    static func opened() async -> FlightDriver {
        let driver = FlightDriver()
        let attempt = await driver.open(Data([1]), port: 49152)
        precondition(attempt.opening == .ready)
        return driver
    }
    static func main() async {
        // iOS is told before the link goes, and only once.
        var driver = await opened()
        let answer1 = await driver.current()?.valid == true
        precondition(answer1)
        await driver.close()
        await driver.close()
        precondition(log.take() == ["accessibility off 1", "link 1 closed"])
        // Whoever takes over still needs it.
        driver = await opened()
        await driver.close(handingOver: true)
        precondition(log.take() == ["reader closed", "link 2 closed"])
        // A stalled channel is dropped, and the end is still told.
        driver = await opened()
        let answer2 = await driver.reopenContext()?.valid == true
        precondition(answer2)
        await driver.close()
        precondition(log.take() == ["reader reset", "accessibility off 3", "link 3 closed"])

        // iOS ends the app. A lookup under way is waited for, but never for long.
        driver = await opened()
        slow = 250
        let last = driver
        Task.detached { _ = await last.current() }
        try? await Task.sleep(for: .milliseconds(60))
        var began = ProcessInfo.processInfo.systemUptime
        await MainActor.run { FlightDriver.leave([last], within: 2) }
        precondition(log.take() == ["accessibility off 4", "link 4 closed"])
        precondition(ProcessInfo.processInfo.systemUptime - began < 1)
        driver = await opened()
        slow = 1500
        let stuck = driver
        Task.detached { _ = await stuck.current() }
        try? await Task.sleep(for: .milliseconds(60))
        began = ProcessInfo.processInfo.systemUptime
        await MainActor.run { FlightDriver.leave([stuck], within: 0.3) }
        precondition((0.25..<1).contains(ProcessInfo.processInfo.systemUptime - began) && log.take().isEmpty)
        slow = 0
        await stuck.close()
        _ = log.take()
        await calls()
        print("Passed the end of a call, a hand-over and a swiped-away app")
    }

    @MainActor static func calls() async {
        func live(slow: Int = 0) async -> (Live, FlightDriver) {
            let one = Live(), driver = await opened(), screen = PhoneCapture()
            screen.slow = slow
            one.enter(driver, screen)
            return (one, driver)
        }
        func idle(_ one: Live) async { while one.phase != .idle { try? await Task.sleep(for: .milliseconds(5)) } }
        // The phone is free again even while the screen is slow to stop, and
        // the route stays until both are done.
        var (one, _) = await live(slow: 400)
        let mine = links
        one.stop()
        try? await Task.sleep(for: .milliseconds(150))
        precondition(log.take() == ["call closed", "accessibility off \(mine)", "link \(mine) closed"])
        await idle(one)
        precondition(log.take() == ["screen stopped", "route off", "speech rests"])
        one.ending()
        precondition(log.take().isEmpty)

        // Swiped away during a call.
        (one, _) = await live()
        one.ending()
        precondition(log.take() == ["call closed", "accessibility off \(links)", "link \(links) closed"])
        // Or just after it, while the driver still closes behind a slow lookup.
        var driver: FlightDriver
        (one, driver) = await live(slow: 900)
        slow = 300
        let busy = driver
        Task.detached { _ = await busy.current() }
        try? await Task.sleep(for: .milliseconds(60))
        one.stop()
        one.ending()
        precondition(log.take() == ["call closed", "accessibility off \(links)", "link \(links) closed"])
        slow = 0
        await idle(one)
        _ = log.take()

        // A new connection takes over during a call.
        (one, driver) = await live()
        let old = links
        let answer3 = await one.replace(driver) == true
        precondition(answer3)
        precondition(log.take() == ["reader closed", "link \(old) closed"] && links == old + 1)
        // Another one that can't read may have switched it on, and the next to end the call may be dead.
        front = "{}"
        let now = links
        let answer4 = await one.replace(one.current!) == false
        precondition(answer4)
        precondition(log.take() == ["accessibility off \(now + 1)", "link \(now + 1) closed"])
        // If the call ends in between, nobody reads any more.
        slow = 200
        let using = one.current!
        async let result = one.replace(using)
        try? await Task.sleep(for: .milliseconds(80))
        one.stop()
        let answer5 = await result == false
        precondition(answer5)
        await idle(one)
        let said = log.take()
        precondition(said.contains("accessibility off \(now)") && said.contains("accessibility off \(now + 2)") && !said.contains("reader closed"), "\(said)")
        // The route stays until both connections are gone.
        precondition(Array(said.suffix(2)) == ["route off", "speech rests"] && said.contains("link \(now + 2) closed"), "\(said)")

        // The app is swiped away while another connection is about to take over.
        (one, driver) = await live()
        let first = links, dying = one, held = driver
        async let late = dying.replace(held)
        try? await Task.sleep(for: .milliseconds(80))
        one.ending()
        let gone = log.take()
        precondition(gone.contains("accessibility off \(first)") && gone.contains("accessibility off \(first + 1)") && gone.contains("link \(first + 1) closed"), "\(gone)")
        let taken = await late
        precondition(!taken)
        _ = log.take()
        // Nothing opens after the end of a call that asked about a shared VPN just before.
        slow = 0
        front = #"{"ok":true,"pid":77}"#
        (one, driver) = await live()
        let all = links, ended = one, kept = driver
        RecoveryTunnel.slow = 100
        async let never = ended.replace(kept)
        try? await Task.sleep(for: .milliseconds(30))
        one.stop()
        await idle(one)
        let none = await never == false
        precondition(none && links == all && one.others.isEmpty, "\(links - all)")
        RecoveryTunnel.slow = 0
        _ = log.take()
        // Or one that was replaced is slow to close when the call ends.
        slow = 0
        front = #"{"ok":true,"pid":77}"#
        (one, driver) = await live()
        lazy = links
        let past = driver
        Task.detached { _ = await past.current() }
        let swapped = await one.begin(past)
        precondition(swapped)
        one.stop()
        await idle(one)
        let order = log.take()
        precondition(Array(order.suffix(2)) == ["route off", "speech rests"] && order.filter { $0.hasPrefix("link ") }.count == 2, "\(order)")
        slow = 0
    }
}
