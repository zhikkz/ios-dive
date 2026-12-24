// Changed for iOS Dive. See NOTICE.
import Foundation

/// Takes the shared microphone: 48 kHz mono Int16.
protocol VoiceInput: AnyObject {
    func pushPCM(_ pcm: Data)
    var deliveredFrames: UInt { get }
    var droppedFrames: UInt { get }
}

/// The reply that is read out now, or was last.
struct Reading {
    let text: String
    /// The microphone hears it too: neither headphones nor a paused microphone.
    let leaks: Bool
    /// Seconds since it ended. Zero while it goes on.
    let ago: Double
}

/// Whoever is on the other end of a call. FlightLive owns the phone and the
/// sharing, and decides whether a step reaches the screen. A call only asks.
@MainActor protocol PhoneCall: AnyObject {
    var voice: any VoiceInput { get }
    var alive: Bool { get }
    /// Whether dialling again could help after this call dropped.
    var mayRejoin: Bool { get }
    /// Fixed names and counts for the report. Never contents.
    var counters: [String: Int] { get }
    var errors: Int { get }
    /// When it last worked on something its owner asked for.
    var busyAt: Double { get }
    /// How long it may go on without a request.
    var quietLimit: Double { get }

    /// The screen and sound still arrive.
    var valid: (() -> Bool)? { get set }
    /// Taps can be sent right now. False while the controls are being repaired.
    var clear: (() -> Bool)? { get set }
    var perform: ((Gesture) async throws -> Bool)? { get set }
    var onConnected: (() async throws -> Void)? { get set }
    var onAnswer: ((String) -> Void)? { get set }
    var onAsk: ((OwnerAsk) async -> Bool)? { get set }
    var onAsked: ((OwnerAsk) -> Void)? { get set }
    var onStep: ((SessionStep) -> Void)? { get set }
    var onFrame: (() -> Void)? { get set }
    var onError: ((FlightFault?) -> Void)? { get set }
    var onHangup: (() -> Void)? { get set }
    var onTrouble: ((String) -> Void)? { get set }
    /// The owner is saying something, so a reply that is being read out can stop.
    var onTalk: (() -> Void)? { get set }
    /// What the voice says out loud, so that a call can tell it from its owner.
    var reading: (() -> Reading?)? { get set }

    /// Returns when the call is over. `earlier` is set when it is dialled again.
    func connect(account: GlideAccount, capture: PhoneCapture, earlier: String?) async throws
    /// Takes over what a dropped call knew.
    func resume(after previous: any PhoneCall)
    /// Turns on the microphone, once another app is in front.
    func arm()
    /// Another app or screen is in front since `time`.
    func changeView(_ revision: UInt64, after time: Double)
    /// Taps work again after a repair, and the same app is still in front.
    func keepView(_ revision: UInt64, after time: Double)
    /// Steps planned before now no longer count.
    func fence()
    func say(_ text: String) -> Bool
    func answer(_ id: UUID, _ yes: Bool)
    func close()
}
extension PhoneCall {
    func resume(after previous: any PhoneCall) {}
    func keepView(_ revision: UInt64, after time: Double) { changeView(revision, after: time) }
    var quietLimit: Double { QuietLimit.seconds }
}
