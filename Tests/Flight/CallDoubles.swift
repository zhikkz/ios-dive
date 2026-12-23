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
enum RouterVault {
    /// Each call reads its own, so many can run side by side.
    nonisolated(unsafe) static var next = ""
    static func read() -> String? { next }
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
    enum Reply { case say(String), step(String, String), fail(Int) }

    func hear(_ text: String, final: Bool = false, finished: Double = 0) {
        let body: [String: Any] = ["message_type": final ? "committed_transcript" : "partial_transcript", "text": text, "turn_probability": finished]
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
    func request(_ index: Int) -> String { messages(index).last { $0["role"] as? String == "user" && $0["content"] is String }?["content"] as? String ?? "" }
    func story(_ index: Int) -> String { messages(index).dropFirst().compactMap { $0["content"] as? String }.joined(separator: " | ") }
}

struct URLRequest: @unchecked Sendable {
    enum Kind { case responsiveData }
    var url: URL, httpMethod = "GET", httpBody: Data?, networkServiceType: Kind?, fields = [String: String]()
    init(url: URL, timeoutInterval: Double = 60) { self.url = url }
    mutating func setValue(_ value: String, forHTTPHeaderField name: String) { fields[name] = value }
    var key: String { String((fields["Authorization"] ?? "").dropFirst(7)) }
}
class URLResponse: @unchecked Sendable {}
final class HTTPURLResponse: URLResponse, @unchecked Sendable {
    let statusCode: Int
    init(_ statusCode: Int) { self.statusCode = statusCode }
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
        struct AsyncIterator: AsyncIteratorProtocol { mutating func next() async throws -> UInt8? { nil } }
        func makeAsyncIterator() -> AsyncIterator { AsyncIterator() }
    }
    init(configuration: URLSessionConfiguration) {}
    func invalidateAndCancel() {}
    func webSocketTask(with request: URLRequest) -> URLSessionWebSocketTask { URLSessionWebSocketTask(request) }
    func data(for request: URLRequest) async throws -> (Data, URLResponse) { (Data(), HTTPURLResponse(200)) }
    func data(from url: URL) async throws -> (Data, URLResponse) { (Data(), HTTPURLResponse(200)) }
    func bytes(for request: URLRequest, delegate: URLSessionTaskDelegate?) async throws -> (AsyncBytes, URLResponse) {
        let (replies, delay) = await MainActor.run { () -> ([Desk.Reply]?, Double) in
            let desk = Desk.all[request.key]!, turn = desk.turns
            desk.asked.append((try? JSONSerialization.jsonObject(with: request.httpBody!)) as? [String: Any] ?? [:])
            return (desk.answer(turn, desk), desk.delay)
        }
        try await Task.sleep(for: .seconds(replies == nil ? 60 : delay))
        if case .fail(let status)? = replies?.first { return (AsyncBytes(lines: AsyncThrowingStream { $0.finish() }), HTTPURLResponse(status)) }
        return (AsyncBytes(lines: AsyncThrowingStream { feed in
            for (index, reply) in (replies ?? []).enumerated() {
                var delta = [String: Any]()
                switch reply {
                case .say(let words): delta["content"] = words
                case .step(let name, let arguments): delta["tool_calls"] = [["index": index, "id": "s\(index)", "function": ["name": name, "arguments": arguments]] as [String: Any]]
                case .fail: break
                }
                feed.yield("data: " + String(decoding: try! JSONSerialization.data(withJSONObject: ["choices": [["delta": delta]]]), as: UTF8.self))
            }
            feed.yield("data: [DONE]")
            feed.finish()
        }), HTTPURLResponse(200))
    }
}
