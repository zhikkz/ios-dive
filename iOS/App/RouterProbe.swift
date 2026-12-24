// Changed for iOS Dive. See NOTICE.
import Foundation
import UIKit

/// One tap on a drawn keypad, asked for the way a call does. It shows whether a
/// model sees, uses tools and counts as expected before a call depends on it.
enum RouterProbe {
    enum Outcome: Equatable {
        case hit(seconds: Double)
        /// Right, once its numbers are read the other way.
        case turned(pixels: Bool, seconds: Double)
        case missed
        /// It only said something.
        case idle
        case failed(String)
    }
    private static let target = (column: 2, row: 1), columns = 3, rows = 4

    /// Also returns the setup with what the test found out about the server.
    static func run(_ setup: RouterSetup, key given: String? = nil) async -> (outcome: Outcome, setup: RouterSetup) {
        guard let server = setup.server else {
            guard let key = RouterVault.read() else { return (.failed(L("Connect OpenRouter first.")), setup) }
            // So the time is the model's and not the first connection's.
            _ = await RouterCatalog.credit()
            return done(await ask(setup, key: key).0, setup)
        }
        // Servers disagree on a few settings, and say so one at a time.
        var setup = setup, patience = Patience()
        while true {
            let (outcome, next, busy) = await ask(setup, key: given ?? OwnVault.read(server))
            if let next { setup.server = next; continue }
            // Some answer at once that they are still loading the model.
            // Being asked too often is a reason to read, not to wait for.
            guard let busy, !Task.isCancelled, busy.status == 503 || patience.waited(at: ProcessInfo.processInfo.systemUptime) < 6, let pause = patience.pause(own: true, status: busy.status, after: busy.after, at: ProcessInfo.processInfo.systemUptime) else { return done(outcome, setup) }
            try? await Task.sleep(for: .seconds(pause))
        }
    }
    private static func done(_ outcome: Outcome, _ setup: RouterSetup) -> (Outcome, RouterSetup) {
        var setup = setup
        if case .turned(let pixels, _) = outcome {
            // What a model of one's own does is known only from here. It isn't a
            // choice of its owner, who could take that back without knowing.
            if setup.server != nil { setup.hands.pixels = pixels; setup.tuning.pixels = nil } else { setup.tuning.pixels = pixels }
        }
        return (outcome, setup)
    }
    /// With a server that would answer once a setting is left out, also that server,
    /// and what one said that may only need time.
    private static func ask(_ setup: RouterSetup, key: String?) async -> (Outcome, OwnServer?, RouterCall.Refusal?) {
        guard let image = keypad().cgImage, let photo = ScreenPatch.photo(image, tall: setup.tuning.side ?? 1024) else { return (.missed, nil, nil) }
        let hands = setup.fitted, size = (Double(photo.width), Double(photo.height))
        // Streamed like in a call, because some servers can't do that with tools.
        let body = setup.body([["role": "user", "content": [
            ["type": "text", "text": "Tap the 6." + (hands.pixels ? " The screen now, \(photo.width) by \(photo.height) pixels:" : " The screen now:")],
            ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + photo.data.base64EncodedString()]],
        ] as [[String: Any]]]], hands: hands, folds: false)
        // A computer at home may have to load the model first.
        guard let request = try? setup.ask(body, key: key, within: setup.server == nil ? 30 : 180) else { return (.missed, nil, nil) }
        let start = ContinuousClock.now, data: Data, response: URLResponse
        do { (data, response) = try await URLSession(configuration: .ephemeral).data(for: request, delegate: Straight()) } catch {
            guard let server = setup.server, (error as? URLError)?.code != .timedOut else { return (.failed(L("No answer in time.")), nil, nil) }
            let fault = FlightFault.silent(server, error)
            return (.failed(([fault.message] + fault.steps.prefix(server.near ? 3 : 1)).joined(separator: " ")), nil, nil)
        }
        let spent = (ContinuousClock.now - start) / .seconds(1)
        func turned(_ status: Int, _ words: String) -> (Outcome, OwnServer?, RouterCall.Refusal?) {
            if let server = setup.server {
                let after = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init)
                return (.failed(FlightFault.declined(by: server.host, status: status, words: words).message), server.after(status, words),
                        Patience.busy(status) ? .init(status: status, words: words, after: after) : nil)
            }
            // OpenRouter names the setting that didn't fit.
            return (.failed(words.isEmpty ? RouterCall.Refusal(status: status).fault.message : L("OpenRouter says: %@", words)), nil, nil)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { return turned(OwnServer.meant(status, data), OwnServer.reason(data)) }
        var reader = RouterReply(), name = "", arguments = ""
        do {
            for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
                for call in try reader.read(String(line))?.calls ?? [] where call.index == 0 {
                    if name.isEmpty { name = call.name ?? "" }
                    arguments += call.arguments ?? ""
                }
            }
        } catch let broken as RouterReply.Broken { return turned(broken.status, broken.words) } catch {}
        guard !name.isEmpty else { return (.idle, nil, nil) }
        func right(_ pixels: Bool) -> Bool {
            guard case .tap(let x, let y) = PhoneMove.read(name, arguments, size: pixels ? size : (1000, 1000)) else { return false }
            return spot(target.column, target.row).contains(CGPoint(x: x, y: y))
        }
        return (right(hands.pixels) ? .hit(seconds: spent) : right(!hands.pixels) ? .turned(pixels: !hands.pixels, seconds: spent) : .missed, nil, nil)
    }

    /// Where a key is, as fractions of the screen. The six is off center, so
    /// pixels and thousandths land in different places.
    private static func spot(_ column: Int, _ row: Int) -> CGRect {
        CGRect(x: 0.08 + 0.3 * Double(column), y: 0.4 + 0.12 * Double(row), width: 0.24, height: 0.1)
    }
    private static func keypad() -> UIImage {
        let size = CGSize(width: 603, height: 1311), format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for row in 0..<rows {
                for column in 0..<columns {
                    let part = spot(column, row)
                    let box = CGRect(x: part.minX * size.width, y: part.minY * size.height, width: part.width * size.width, height: part.height * size.height)
                    UIColor(white: 0.9, alpha: 1).setFill()
                    UIBezierPath(roundedRect: box, cornerRadius: 28).fill()
                    let sign = NSAttributedString(string: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"][row * columns + column],
                                                  attributes: [.font: UIFont.systemFont(ofSize: 58), .foregroundColor: UIColor.black])
                    let bounds = sign.size()
                    sign.draw(at: CGPoint(x: box.midX - bounds.width / 2, y: box.midY - bounds.height / 2))
                }
            }
        }
    }
}
