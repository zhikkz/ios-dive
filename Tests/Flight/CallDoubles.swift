import Foundation

// What the real RouterCall talks to, made of memory: a phone with gray screens,
// a model that answers from a script and a recognizer that hears typed words.
// These types stand in for Apple's of the same name.

final class CGImage: @unchecked Sendable {
    let width = 603, height = 1311, cells: [UInt8]
    init(_ cells: [UInt8]) { self.cells = cells }
}
enum ScreenFrame { static func hasContrast(_ image: CGImage) -> Bool { true } }
enum ScreenPatch {
    static func outline(_ image: CGImage) -> [UInt8] { image.cells }
    static func title(_ image: CGImage, above end: Double = 1) -> [UInt8] { Array(image.cells.prefix(48 * min(8, Int(((end - 0.07) / 0.93 * 96).rounded())))) }
    static func differs(_ old: [UInt8], _ new: [UInt8]) -> Bool { old.count != new.count || zip(old, new).count { abs(Int($0) - Int($1)) > 10 } >= 3 }
    static func change(_ old: CGImage, _ new: CGImage, x: Double, y: Double) -> Double? { old.cells == new.cells ? 0 : 90 }
    static func photo(_ image: CGImage, tall: Int = 1024, quality: Double = 0.75, cross: CGPoint? = nil) -> (data: Data, width: Int, height: Int)? {
        (Data("cell \(image.cells[0]) cross \(cross.map { String(format: "%.2f %.2f", $0.x, $0.y) } ?? "none")".utf8), 1000, 1000)
    }
}
struct ScreenPose { var folds = false }
@MainActor final class PhoneCapture {
    var latestFrame: CGImage?
    var lastFrameAt = 0.0
    var pose: ScreenPose?
}
final class GlideAccount {}
enum GlideError: Error { case account(String) }
enum SpeechChoice { nonisolated(unsafe) static var aloud = false }
enum OwnVault {
    /// Each call reads its own, so many can run side by side.
    nonisolated(unsafe) static var next = ""
    static func read(_ server: OwnServer) -> String? { next }
}
/// Hears what the scene says, like the recognizer of the phone after SpeechTurn.
final class PhoneEars: Listener, @unchecked Sendable {
    let mayRetry = true, refused = false
    private let name = OwnVault.next
    init(language: String?, loud: @escaping @Sendable () -> Double) {}
    func open() async throws {}
    func send(_ sound: Data) {}
    func next() async throws -> HeardWords? { try await Desk.words(name) }
    func close() {}
}

/// One line to the pretend OpenRouter.
@MainActor final class Desk {
    static var all = [String: Desk]()
    /// Every request to the model, in order.
    var asked = [[String: Any]]()
    /// Requests that were dropped because the screen moved on. On a slow machine
    /// that can happen anywhere, so they don't count as a turn.
    var restarts: () -> Int = { 0 }
    var turns: Int { asked.count - restarts() }
    /// Answers for them, by turn. Nil leaves one open for good.
    var answer: (Int, Desk) -> [Reply]? = { _, _ in [.say("Done.")] }
    var delay = 0.03
    var heard = [String](), listeners = [CheckedContinuation<String, Error>]()
    var addresses = [String](), refuses: (String) -> Bool = { _ in false }
    /// Other requests, and whether nobody is at that address.
    var others = [URLRequest](), away = false, turnsAway = false
    /// What a speech model writes down for a sentence. Nil when it fails, and `writing` is how long it takes.
    var writes: (URLRequest) -> String? = { _ in nil }, writing = 0.03
    /// `raw` is one event as a server sends it, and `drop` breaks the connection after what came before.
    enum Reply { case say(String), step(String, String), fail(Int), refuse(Int, String), hang, offline, raw(String), drop }
    static func words(_ name: String) async throws -> HeardWords {
        guard let desk = all[name] else { throw URLError(.cannotConnectToHost) }
        let line = !desk.heard.isEmpty ? desk.heard.removeFirst() : try await withCheckedThrowingContinuation { desk.listeners.append($0) }
        let event = try JSONSerialization.jsonObject(with: Data(line.utf8)) as! [String: Any]
        return HeardWords(text: event["text"] as! String, final: event["message_type"] as? String == "committed_transcript", finished: event["turn_probability"] as? Double ?? 0, latest: event["latest"] as? String)
    }

    func hear(_ text: String, final: Bool = false, finished: Double = 0, latest: String? = nil) {
        var body: [String: Any] = ["message_type": final ? "committed_transcript" : "partial_transcript", "text": text, "turn_probability": finished]
        body["latest"] = latest
        push(String(decoding: try! JSONSerialization.data(withJSONObject: body), as: UTF8.self))
    }
    func push(_ line: String) { if listeners.isEmpty { heard.append(line) } else { listeners.removeFirst().resume(returning: line) } }
    /// The words that went with the picture, and the last thing the owner asked.
    func note(_ index: Int) -> String {
        let parts = (messages(index).last?["content"] as? [[String: Any]]) ?? []
        let picture = ((parts.last?["image_url"] as? [String: Any])?["url"] as? String ?? "").split(separator: ",").last.flatMap { Data(base64Encoded: String($0)) } ?? Data()
        return (parts.first?["text"] as? String ?? "") + " " + String(decoding: picture, as: UTF8.self)
    }
    func messages(_ index: Int) -> [[String: Any]] { asked.indices.contains(index) ? asked[index]["messages"] as? [[String: Any]] ?? [] : [] }
    func request(_ index: Int) -> String {
        // For a server of one's own, the words and the picture are one message.
        let said = messages(index).filter { $0["role"] as? String == "user" }.compactMap { $0["content"] as? String ?? ($0["content"] as? [[String: Any]])?.first?["text"] as? String }
        return said.last { !$0.hasPrefix("The screen now") } ?? ""
    }
    func story(_ index: Int) -> String { messages(index).dropFirst().compactMap { $0["content"] as? String }.joined(separator: " | ") }
}

struct URLRequest: @unchecked Sendable {
    enum Kind { case responsiveData }
    var url: URL, httpMethod = "GET", httpBody: Data?, networkServiceType: Kind?, fields = [String: String]()
    let limit: Double
    init(url: URL, timeoutInterval: Double = 60) { self.url = url; limit = timeoutInterval }
    mutating func setValue(_ value: String, forHTTPHeaderField name: String) { fields[name] = value }
    var key: String { String((fields["Authorization"] ?? "").dropFirst(7)) }
}
class URLResponse: @unchecked Sendable {}
final class HTTPURLResponse: URLResponse, @unchecked Sendable {
    let statusCode: Int
    init(_ statusCode: Int) { self.statusCode = statusCode }
    func value(forHTTPHeaderField name: String) -> String? { nil }
}
final class URLSessionTask {}
protocol URLSessionTaskDelegate {}
final class URLSessionTaskMetrics {
    struct Part { let fetchStartDate, requestStartDate, requestEndDate, responseStartDate: Date?; let networkProtocolName: String?; let isReusedConnection: Bool; let countOfRequestBodyBytesSent: Int64 }
    let transactionMetrics = [Part]()
}
final class URLSessionWebSocketTask: @unchecked Sendable {
    enum Message { case string(String), data(Data) }
    enum CloseCode { case normalClosure }
    var maximumMessageSize = 0, response: URLResponse?
    private let request: URLRequest
    private var opened = false
    init(_ request: URLRequest) { self.request = request }
    func resume() {}
    func send(_ message: Message, completionHandler: @escaping (Error?) -> Void) {}
    func receive() async throws -> Message { .string(try await next()) }
    @MainActor private func next() async throws -> String {
        guard let desk = Desk.all[request.key] else { throw URLError(.cannotConnectToHost) }
        if !opened {
            opened = true
            desk.addresses.append(request.url.absoluteString)
            return desk.refuses(request.url.absoluteString) ? #"{"message_type":"input_error"}"# : #"{"message_type":"session_started"}"#
        }
        if !desk.heard.isEmpty { return desk.heard.removeFirst() }
        return try await withCheckedThrowingContinuation { desk.listeners.append($0) }
    }
    func cancel(with code: CloseCode, reason: Data?) {}
}
final class URLSession: @unchecked Sendable {
    struct AsyncBytes: AsyncSequence, Sendable {
        typealias Element = UInt8
        let lines: AsyncThrowingStream<String, Error>
        var all = [UInt8]()
        struct AsyncIterator: AsyncIteratorProtocol { var rest: ArraySlice<UInt8>; mutating func next() async throws -> UInt8? { rest.popFirst() } }
        func makeAsyncIterator() -> AsyncIterator { AsyncIterator(rest: all[...]) }
    }
    init(configuration: URLSessionConfiguration) {}
    func invalidateAndCancel() {}
    func webSocketTask(with request: URLRequest) -> URLSessionWebSocketTask { URLSessionWebSocketTask(request) }
    func data(for request: URLRequest, delegate: URLSessionTaskDelegate? = nil) async throws -> (Data, URLResponse) {
        try await MainActor.run {
            Desk.all[request.key]?.others.append(request)
            if Desk.all[request.key]?.away == true { throw URLError(.cannotConnectToHost) }
        }
        let status = await MainActor.run { Desk.all[request.key]?.turnsAway == true ? 401 : 200 }
        guard request.url.path.hasSuffix("/audio/transcriptions") else { return (Data(), HTTPURLResponse(status)) }
        let (text, takes) = await MainActor.run { (Desk.all[request.key]?.writes(request), Desk.all[request.key]?.writing ?? 0) }
        try await Task.sleep(for: .seconds(takes))
        guard let text else { return (Data(#"{"error":{"message":"no such model"}}"#.utf8), HTTPURLResponse(404)) }
        return (try! JSONSerialization.data(withJSONObject: ["text": text]), HTTPURLResponse(200))
    }
    func data(from url: URL) async throws -> (Data, URLResponse) { (Data(), HTTPURLResponse(200)) }
    func bytes(for request: URLRequest, delegate: URLSessionTaskDelegate?) async throws -> (AsyncBytes, URLResponse) {
        let (replies, delay) = await MainActor.run { () -> ([Desk.Reply]?, Double) in
            let desk = Desk.all[request.key]!, turn = desk.turns
            desk.asked.append((try? JSONSerialization.jsonObject(with: request.httpBody!)) as? [String: Any] ?? [:])
            return (desk.answer(turn, desk), desk.delay)
        }
        try await Task.sleep(for: .seconds(replies == nil ? 60 : delay))
        if case .hang? = replies?.first { throw URLError(.timedOut) }
        if case .offline? = replies?.first { throw URLError(.notConnectedToInternet) }
        if case .refuse(let status, let words)? = replies?.first {
            let reply = try! JSONSerialization.data(withJSONObject: ["error": ["message": words]])
            return (AsyncBytes(lines: AsyncThrowingStream { $0.finish() }, all: Array(reply)), HTTPURLResponse(status))
        }
        if case .fail(let status)? = replies?.first { return (AsyncBytes(lines: AsyncThrowingStream { $0.finish() }), HTTPURLResponse(status)) }
        return (AsyncBytes(lines: AsyncThrowingStream { feed in
            for (index, reply) in (replies ?? []).enumerated() {
                var delta = [String: Any]()
                switch reply {
                case .say(let words): delta["content"] = words
                case .step(let name, let arguments): delta["tool_calls"] = [["index": index, "id": "s\(index)", "function": ["name": name, "arguments": arguments]] as [String: Any]]
                case .raw(let event): feed.yield("data: " + event); continue
                case .drop: feed.finish(throwing: URLError(.networkConnectionLost)); return
                case .fail, .refuse, .hang, .offline: break
                }
                feed.yield("data: " + String(decoding: try! JSONSerialization.data(withJSONObject: ["choices": [["delta": delta]]]), as: UTF8.self))
            }
            feed.yield("data: [DONE]")
            feed.finish()
        }), HTTPURLResponse(200))
    }
}
