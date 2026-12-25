import Foundation

/// A phone in the MCP mode with the real AgentCall and the real line to the real
/// server. Only the screen and the finger are made up. Tests/MCP/phone.mjs starts
/// it, plays the agent and the owner, and reads what happened here, line by line.
@main @MainActor enum AgentChecks {
    static func say(_ kind: String, _ words: String = "") {
        let line = try! JSONSerialization.data(withJSONObject: ["kind": kind, "words": words])
        FileHandle.standardOutput.write(line + Data("\n".utf8))
    }
    static func plain() {
        // RFC 4231, and one longer than a block.
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        precondition(hex(AgentProof.make(Data("Jefe".utf8), Data("what do ya want for nothing?".utf8))) == "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
        precondition(hex(AgentProof.make(Data(repeating: 0xAA, count: 131), Data("Test Using Larger Than Block-Size Key - Hash Key First".utf8))) == "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54")
        for (typed, base) in ["phone.example.com": "https://phone.example.com", "https://Phone.Example.com/mcp": "https://phone.example.com", "https://phone.example.com:443/": "https://phone.example.com",
                              "phone.example.com:8443": "https://phone.example.com:8443", " https：//phone。example。com ": "https://phone.example.com", "192.168.1.20:8443": "https://192.168.1.20:8443"] {
            precondition((try? AgentServer.address(typed))?.absoluteString == base, typed)
        }
        for (typed, fault) in ["http://phone.example.com": AgentFault.address, "http://192.168.1.20:8787": .open, "http://home.local": .open, "": .address, "ftp://x.com": .address,
                               "https://me:secret@x.com": .address, "https://localhost": .address] {
            do { _ = try AgentServer.address(typed); preconditionFailure(typed) } catch { precondition(error as? AgentFault == fault, "\(typed) \(error)") }
        }
        precondition(AgentServer.code(" 0oi1l-abcde-fghjk-mnpqr-stvwx ") == "00111ABCDEFGHJKMNPQRSTVWX")
        precondition(AgentServer.code("００１１１ABCDEFGHJKMNPQRSTVWX") == "00111ABCDEFGHJKMNPQRSTVWX")
        for wrong in ["", "00111", "00111ABCDEFGHJKMNPQRSTVWU", "00111ABCDEFGHJKMNPQRSTVWXY"] { precondition(AgentServer.code(wrong) == nil, wrong) }
        precondition(AgentStep.name("a”\n\u{202E}b") == "a b")
        precondition(AgentStep(["id": "1", "tool": "tap", "args": ["x": 1], "agent": ["id": "a", "name": "A"]])?.agent.looks == false)
        for wrong: [String: Any] in [[:], ["id": "1", "tool": "tap", "args": 3, "agent": ["id": "a"]], ["id": "1", "tool": "tap", "args": [:] as [String: Any]]] { precondition(AgentStep(wrong) == nil) }
    }

    static func main() async throws {
        plain()
        let given = CommandLine.arguments
        guard given.count == 3, let base = URL(string: given[1]) else { print("Passed proofs, addresses and codes of the MCP mode"); return }
        #if canImport(FoundationNetworking)
        let http = FoundationNetworking.URLSession(configuration: .ephemeral)
        #else
        let http = Foundation.URLSession(configuration: .ephemeral)
        #endif
        /// What the line does wrong next: it loses the answer, or changes it.
        nonisolated(unsafe) var harm = ""
        let send: AgentLink.Send = { path, headers, body in
            #if canImport(FoundationNetworking)
            var request = FoundationNetworking.URLRequest(url: URL(string: path, relativeTo: base)!)
            #else
            var request = Foundation.URLRequest(url: URL(string: path, relativeTo: base)!)
            #endif
            request.httpMethod = "POST"
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
            let (data, response) = try await http.data(for: request)
            #if canImport(FoundationNetworking)
            let answer = response as! FoundationNetworking.HTTPURLResponse
            #else
            let answer = response as! Foundation.HTTPURLResponse
            #endif
            if harm == "lose", data.count > 4 { harm = ""; throw URLError(.networkConnectionLost) }
            if harm == "later", data.count > 4 { harm = "lose" }
            if harm == "block" { harm = ""; return .init(status: 403, proof: nil, body: Data("<html>Forbidden</html>".utf8)) }
            if harm == "change" { harm = ""; return .init(status: 200, proof: answer.value(forHTTPHeaderField: "Dive-Proof"), body: Data(#"{"do":{}}"#.utf8)) }
            return .init(status: answer.statusCode, proof: answer.value(forHTTPHeaderField: "Dive-Proof"), body: data)
        }
        do { _ = try await AgentLink.pair(base, code: String(repeating: "0", count: 25), name: "iPhone", send: send); preconditionFailure() } catch { precondition(error as? AgentFault == .code) }
        var (server, key) = try await AgentLink.pair(base, code: AgentServer.code(given[2])!, name: "Test iPhone", send: send)
        do { _ = try await AgentLink.open(server, key: Data(repeating: 1, count: 32), send: send); preconditionFailure() } catch { precondition(error as? AgentFault == .stranger) }

        let capture = PhoneCapture()
        /// Rows of light and dark, with a name of its own in the title and a few new lines in the middle.
        func screen(_ page: Int, _ top: Int, _ name: Int = 0, _ lines: Int = 0) -> CGImage {
            CGImage((0..<48 * 96).map { index in
                let row = index / 48, seed = row < 8 ? top : page
                if name > 0, (2..<4).contains(row), (20..<26).contains(index % 48) { return UInt8(90 + name % 4 * 40) }
                if film > 0, (5..<14).contains(row), (4..<44).contains(index % 48) { return film % 8 < 4 ? 20 : 240 }
                if (40..<46).contains(row), lines % 2 == 1 { return 130 }
                return UInt8((row + seed * 7) % 9 < 4 ? 200 : 60 + seed % 5)
            })
        }
        var page = 1, title = 1, name = 0, lines = 0, film = 0, app: UInt64 = 0, front = true, mended = true, ask: OwnerAsk?
        func show() { capture.latestFrame = screen(page, title, name, lines) }
        show()
        let camera = Task { @MainActor in
            while !Task.isCancelled {
                if film > 0 { film += 1; show() }
                capture.lastFrameAt = LinkBox.clock
                try? await Task.sleep(for: .milliseconds(15))
            }
        }
        func dial() -> AgentCall {
            let call = AgentCall(server: server, key: key, send: send) { server = $0; say("kept", $0.allowed.values.map { "\($0.name) \($0.acts)" }.sorted().joined(separator: ", ")) }
            call.patience = (answer: 1, line: 2)
            call.valid = { front }
            call.clear = { mended }
            call.perform = { gesture in
                say("gesture", "\(gesture)")
                try? await Task.sleep(for: .milliseconds(30))
                page += 1; title = page; name = 0; lines = 0
                show()
                return true
            }
            call.changeView(app, after: 0)
            call.onConnected = { say("connected") }
            call.onAnswer = { say("said", $0) }
            call.onAsk = { ask = $0; say("ask", $0.text); return true }
            call.onAsked = { _ in ask = nil }
            return call
        }
        var call = dial(), line = Task { try await call.connect(account: GlideAccount(), capture: capture, earlier: nil) }
        // The owner, as the script plays them.
        let words = AsyncStream<String> { feed in
            Thread { while let line = readLine() { feed.yield(line) }; feed.finish() }.start()
        }
        for await word in words {
            switch word.split(separator: " ", maxSplits: 1).map(String.init).first ?? "" {
            case "yes": if let ask { call.answer(ask.id, true) }
            case "no": if let ask { call.answer(ask.id, false) }
            case "write": precondition(call.say(String(word.dropFirst(6))))
            // Another page. A new message that moves the list. Someone else's name on top of
            // the same list. A few lines more. A film that starts right under the title, or ends.
            case "page": page += 1; title = page; show()
            case "news": page += 1; show()
            case "name": name += 1; show()
            case "lines": lines += 1; show()
            case "film": film = film > 0 ? 0 : 1; show()
            case "app": app += 1; call.changeView(app, after: 0)
            case "broken": mended = false
            // Taps work again, with the same app in front.
            case "mended": app += 1; call.keepView(app, after: 0); mended = true
            case "pair":
                (server, key) = try await AgentLink.pair(base, code: AgentServer.code(String(word.dropFirst(5)))!, name: "Test iPhone", before: (server, key), send: send)
                say("paired", server.allowed.values.map(\.name).sorted().joined(separator: ", "))
            case "away": front = false
            case "back": front = true
            case "harm": harm = String(word.dropFirst(5))
            case "stop": call.close(); line.cancel()
            case "again": call = dial(); line = Task { try await call.connect(account: GlideAccount(), capture: capture, earlier: nil) }
            case "ended": do { try await line.value; say("ended") } catch { say("ended", (error as? FlightFault)?.message ?? "\(error)") }
            default: preconditionFailure(word)
            }
            say("ok", word)
        }
        camera.cancel()
    }
}
