import Foundation

/// What a recognizer hears, sentence by sentence.
struct HeardWords: Equatable, Sendable { let text: String; let final: Bool; let finished: Double }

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
    private var settled = "", guess = ""
    private var changedAt = 0.0
    /// The end of the sentence in the sound, once it seems to be over.
    private var ending: Double?
    private var endedAt = 0.0, answeredAt: Double?
    /// Results about sound before this belong to a sentence that is over.
    private var cut = 0.0

    var words: String { (settled + guess).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Times are seconds of sound, except `now`. Returns whether the words changed.
    mutating func hear(_ text: String, final: Bool, through end: Double, at now: Double) -> Bool {
        guard end > cut + 0.01 else { return false }
        let before = words
        if final { settled += text; guess = "" } else { guess = text }
        guard words != before else { return false }
        changedAt = now
        return true
    }
    /// The recognizer has looked at everything up to `end`.
    mutating func answered(at now: Double) { if ending != nil, answeredAt == nil { answeredAt = now } }

    /// `loud` is when the microphone last heard something loud, `sound` how many
    /// seconds of it were passed on.
    mutating func step(at now: Double, loud: Double, sound: Double) -> Step {
        if let end = ending {
            // Its last words arrive just after the answer.
            guard answeredAt.map({ now - $0 >= 0.12 }) == true || now - endedAt >= 1.5 else { return .wait }
            let text = words
            settled = ""; guess = ""; ending = nil; answeredAt = nil; cut = end
            return .done(text)
        }
        guard !words.isEmpty else { return .wait }
        let still = now - changedAt, quiet = now - loud
        // 打开微信给… isn't over yet, so it gets more time. In a noisy place only
        // the words can tell.
        let least = SpeechCue.unfinished(words) ? 1.2 : 0.6
        guard still >= 0.35 && quiet >= least || still >= 1.8 else { return .wait }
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
