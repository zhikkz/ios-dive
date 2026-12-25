import Foundation

/// What a recognizer hears, sentence by sentence.
struct HeardWords: Equatable, Sendable {
    let text: String
    let final: Bool
    let finished: Double
    /// The newest phrase alone, where a sentence can have several.
    var latest: String?
    /// The next sentence has begun already.
    var more = false
}

/// Something that turns the microphone into words during a call.
protocol Listener: AnyObject, Sendable {
    /// Whether dialling again could help after this one failed.
    var mayRetry: Bool { get }
    /// It works, but doesn't take the language it was given.
    var refused: Bool { get }
    func open() async throws
    /// 16 kHz mono Int16, in pieces of 50 ms.
    func send(_ sound: Data)
    /// Nil when the line was closed on purpose.
    func next() async throws -> HeardWords?
    func close()
}

/// Puts together what the recognizer on this iPhone hears, and tells when a
/// sentence is over. It reports phrases: first guesses, then a final text for
/// each. A sentence can take several, and nobody else says when it ends.
struct SpeechTurn {
    enum Step: Equatable { case wait, settle(through: Double), done(String) }
    private var settled = "", guess = "", settledTo = 0.0
    /// Words after the end of this sentence, while it is still being finished.
    private var later = (settled: "", guess: "", to: 0.0)
    private var changedAt = 0.0, startedAt = 0.0
    /// There were words, even if the recognizer has taken them back since.
    private var begun = false
    private(set) var latest = ""
    /// Someone who never pauses, such as a television, still gets sentences.
    private static let longest = 20.0
    /// The end of the sentence in the sound, once it seems to be over.
    private var ending: Double?
    private var endedAt = 0.0, answeredAt: Double?
    /// Results about sound before this belong to a sentence that is over.
    private var cut = 0.0

    var words: String { (settled + guess).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Times are seconds of sound, except `now`. Returns whether the words changed.
    mutating func hear(_ text: String, final: Bool, from start: Double, through end: Double, at now: Double) -> Bool {
        guard end > cut + 0.01 else { return false }
        if let ending, start >= ending - 0.01 {
            if final { later = (later.settled + text, "", end) } else { later.guess = text }
            return false
        }
        let before = words
        if final { settled += text; guess = ""; settledTo = end } else { guess = text }
        latest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words != before else { return false }
        if !begun { begun = true; startedAt = now }
        changedAt = now
        return true
    }
    /// The recognizer has looked at everything up to `end`. One that took too
    /// long says nothing about the sentence after it.
    mutating func answered(through end: Double, at now: Double) { if ending == end, answeredAt == nil { answeredAt = now } }

    /// `loud` is when the microphone last heard something loud, `sound` how many
    /// seconds of it were passed on.
    mutating func step(at now: Double, loud: Double, sound: Double) -> Step {
        if let end = ending {
            // Its last words arrive just after the answer.
            guard answeredAt.map({ now - $0 >= 0.12 }) == true || now - endedAt >= 1.5 else { return .wait }
            let text = words
            (settled, guess, settledTo) = later
            later = ("", "", 0)
            latest = guess.isEmpty ? settled : guess
            ending = nil; answeredAt = nil; cut = end
            begun = !words.isEmpty; startedAt = now; changedAt = now
            return .done(text)
        }
        let still = now - changedAt, quiet = now - loud
        guard !words.isEmpty else {
            // Whoever waits for the end of the sentence has to learn that there is none.
            guard begun, still >= 0.6 else { return .wait }
            begun = false
            return .done("")
        }
        let endless = now - startedAt >= Self.longest
        if endless, !settled.isEmpty {
            let text = settled.trimmingCharacters(in: .whitespacesAndNewlines)
            settled = ""; cut = settledTo
            begun = !words.isEmpty; startedAt = now
            return .done(text)
        }
        // 打开微信给… isn't over yet, so it gets more time. In a noisy place only
        // the words can tell.
        let least = SpeechCue.unfinished(words) ? 1.2 : 0.6
        guard still >= 0.35 && quiet >= least || still >= 1.8 || endless else { return .wait }
        ending = sound; endedAt = now; answeredAt = nil
        return .settle(through: sound)
    }

    /// The names a language goes by, best first. Nil is the owner's own.
    static func languages(_ wanted: String?, preferred: [String]) -> [String] {
        let first = wanted.map { want in preferred.first { $0 == want || $0.hasPrefix(want + "-") } ?? want } ?? preferred.first ?? "en-US"
        var names = [first]
        if first.hasPrefix("yue") { names += ["yue-CN", "zh-HK"] }
        else if first.hasPrefix("zh") {
            names.append(first.contains("HK") || first.contains("MO") ? "zh-HK" : first.contains("Hant") || first.contains("TW") ? "zh-TW" : "zh-CN")
        } else if first.hasPrefix("en") { names.append("en-US") } else { names.append(String(first.prefix { $0 != "-" })) }
        return names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}

/// Tells a voice from a room that is never quiet, such as a car or a fan. It is
/// good enough to start thinking, not to decide that a sentence is over.
struct RoomNoise {
    private var quietest = [Int32](), peak: Int32 = 0, began = 0.0
    /// Whether a peak is more than what the room does all the time.
    mutating func rises(_ loudest: Int32, at now: Double) -> Bool {
        peak = max(peak, loudest)
        if now - began >= 0.05 {
            quietest.append(peak)
            if quietest.count > 80 { quietest.removeFirst() }
            peak = 0; began = now
        }
        // Nobody speaks for four seconds without a gap, so the quietest moment
        // of them is the room. Until then, and in a quiet one, 900 is loud.
        let room = quietest.count == 80 ? quietest.min()! : 0
        return Double(loudest) > max(900, 2.5 * Double(room))
    }
}
