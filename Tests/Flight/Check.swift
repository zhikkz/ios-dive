// Changed for iOS Dive. See NOTICE.
import XCTest

@MainActor final class UI: XCTestCase {
    func open(_ args: String...) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        // Active states intentionally hide Settings. Wait for the relevant
        // view rather than requiring a hidden control in their AX tree.
        if !args.contains("--test-preview") {
            XCTAssertTrue(app.buttons["flight.settings"].firstMatch.waitForExistence(timeout: 12))
        }
        return app
    }
    @discardableResult
    func button(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let element = app.buttons[name].firstMatch
        XCTAssertTrue(element.waitForExistence(timeout: 6), name)
        if !element.isHittable { app.swipeUp() }
        XCTAssertTrue(element.isHittable && element.isEnabled, name)
        return element
    }
    /// Replaces what a field says. A tap in the middle of its text would leave the cursor there.
    func write(_ app: XCUIApplication, _ field: XCUIElement, _ text: String) {
        for _ in 0..<3 where !field.isHittable {
            if field.frame.midY < app.frame.midY { app.swipeDown() } else { app.swipeUp() }
        }
        XCTAssertTrue(field.isHittable, field.label)
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
        let old = field.value as? String ?? ""
        let count = old == field.placeholderValue ? 0 : old.count
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count) + text)
        XCTAssertEqual(field.value as? String, text)
    }
    func visible(_ app: XCUIApplication, _ text: String, _ why: String = "") {
        // XCTest takes at most 128 characters in brackets.
        let found = text.count > 128 ? app.staticTexts.matching(NSPredicate(format: "label == %@", text)) : app.staticTexts.matching(identifier: text)
        XCTAssertTrue(found.firstMatch.waitForExistence(timeout: 8), why.isEmpty ? text : why)
    }
    func capture(_ app: XCUIApplication, _ name: String) {
        let image = XCTAttachment(data: app.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        image.name = "flight-" + name
        image.lifetime = .keepAlways
        add(image)
    }
    /// Coming back during a call is for answering. Only Stop ends it.
    func testAnsweringDuringCall() {
        let app = open("--test-paired", "--test-signed-in", "--test-preview", "asking")
        visible(app, "Allow this step?")
        XCTAssertTrue(app.staticTexts["flight.ask"].label.contains("Send “Running ten minutes late” to Sam"))
        button(app, "flight.deny")
        button(app, "flight.stop")
        capture(app, "asking")
        button(app, "flight.allow").tap()
        visible(app, "You said yes.")
        button(app, "flight.stop")
        app.terminate()

        let talk = open("--test-paired", "--test-signed-in", "--test-preview", "question")
        defer { talk.terminate() }
        visible(talk, "I’m listening")
        XCTAssertTrue(talk.staticTexts["flight.said"].label.hasSuffix("Which one should I book?"))
        let field = talk.descendants(matching: .any)["flight.reply"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 6))
        XCTAssertFalse(talk.buttons["flight.send"].isEnabled)
        capture(talk, "question")
        field.tap()
        field.typeText("The later one")
        button(talk, "flight.send").tap()
        visible(talk, "You wrote: The later one")
        button(talk, "flight.stop").tap()
        button(talk, "flight.start")
    }

    func testPairingRecovery() {
        let app=open("--test-paired","--test-signed-in","--test-repair","--test-missing")
        defer {app.terminate()}
        // The check runs by itself when setup isn't finished.
        visible(app,"Pair this iPhone again")
        button(app,"flight.repair")
        capture(app,"reconnect")
        button(app,"flight.repair").tap()
        visible(app,"Controls verified")
        button(app,"flight.finish")
        XCTAssertFalse(app.buttons["flight.start"].exists)
    }
    /// A failure names itself, says what to do and offers a private report.
    func testFaultExplainsItself() {
        let app=open("--test-paired","--test-signed-in","--test-not-found")
        defer {app.terminate()}
        button(app,"flight.settings").tap()
        button(app,"flight.guide").tap()
        button(app,"flight.verify").tap()
        visible(app,"Controls aren’t running")
        XCTAssertTrue(app.descendants(matching:.any).matching(NSPredicate(format:"label BEGINSWITH %@","Step 1. Check that Developer Mode is on")).firstMatch.waitForExistence(timeout:6))
        let details=button(app,"flight.fault.details")
        XCTAssertTrue(details.label.contains("MD-31"))
        XCTAssertGreaterThanOrEqual(details.frame.height,44)
        capture(app,"fault")
        details.tap()
        let report=app.staticTexts["flight.fault.report"].firstMatch
        XCTAssertTrue(report.waitForExistence(timeout:6))
        XCTAssertTrue(report.label.contains("greeting no-answer port 49152"))
        XCTAssertTrue(app.buttons["flight.fault.guide"].exists || app.links["flight.fault.guide"].exists)
        button(app,"flight.fault.share")
        button(app,"flight.fault.copy").tap()
        XCTAssertTrue(app.buttons["Copied"].firstMatch.waitForExistence(timeout:4))
        capture(app,"report")
        button(app,"flight.fault.done").tap()
        button(app,"flight.verify").tap()
        visible(app,"Controls verified")
        XCTAssertFalse(app.buttons["flight.fault.details"].exists)
    }
    func testGuestPairingAndAccountEntry() {
        let app = open()
        defer { app.terminate() }
        visible(app,"Your iPhone, by voice")
        XCTAssertFalse(app.buttons["flight.start"].exists)
        button(app,"flight.pair")
        capture(app,"guest")
        button(app,"flight.help").tap()
        button(app,"flight.done")
        capture(app,"help")
        button(app,"flight.done").tap()
        button(app,"flight.pair").tap()
        visible(app,"Controls verified")
        button(app,"flight.connect")
        visible(app,"Last step: enter the address of the server whose models should run your iPhone.")
        XCTAssertFalse(app.buttons["test.closeLogin"].exists)
        capture(app,"connect")
        // ChatGPT opens its own page, and leaving it changes nothing.
        button(app,"flight.connect.other").tap()
        button(app,"Skydive with ChatGPT").tap()
        button(app,"test.closeLogin").tap()
        button(app,"flight.connect")
        XCTAssertFalse(app.buttons["flight.start"].exists)
    }
    /// An address and one model that works are enough. No account, and nothing filled in for its owner.
    func testOwnModel() {
        let app = open("--test-paired")
        defer { app.terminate() }
        visible(app,"Controls verified")
        button(app,"flight.connect").tap()
        let address=app.textFields["own.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout:5))
        // Empty reads as nothing or as the example, depending on the version of iOS.
        XCTAssertTrue(["",address.placeholderValue].contains(address.value as? String),"\(address.value ?? "")")
        write(app,address,"http://example.com")
        button(app,"own.load").tap()
        visible(app,"Without https, only addresses on your own network work. Your screen and key would be readable on the way.")
        // A server that wants a key says so, and there is another way on.
        write(app,address,"api.example.com")
        button(app,"own.load").tap()
        button(app,"own.byhand")
        write(app,address,"192.168.1.20:11434")
        visible(app,"Requests go to http://192.168.1.20:11434/v1/chat/completions")
        XCTAssertFalse(app.buttons["own.byhand"].exists)
        button(app,"own.load").tap()
        // One from the list that can't do it, and one the list doesn't have.
        button(app,"model.blind").tap()
        visible(app,"It answered without taking the step. The model or its server may not support tools.")
        button(app,"own.save")
        write(app,app.textFields["own.model"].firstMatch,"seer:7b")
        button(app,"own.add").tap()
        visible(app,"Saved. It’s ready.")
        visible(app,"seer:7b")
        capture(app,"own-model")
        button(app,"own.finish").tap()
        button(app,"flight.finish")
    }
    func testKeyboardChoice() {
        let app = open("--test-paired", "--test-signed-in")
        button(app, "flight.settings").tap()
        button(app, "flight.keyboard").tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Turkish")
        button(app, "Turkish Q (PC)")
        capture(app, "keyboard-search")
        button(app, "Turkish Q (PC)").tap()
        XCTAssertTrue(button(app, "flight.keyboard").label.contains("Turkish Q (PC)"))
        button(app, "flight.keyboard").tap()
        button(app, "On-screen keyboard").tap()
        XCTAssertTrue(button(app, "flight.keyboard").label.contains("On-screen keyboard"))
    }

    /// The choice, what it means and the model behind it have to agree.
    func testChoosingYourAI() {
        let app = open("--test-paired", "--test-signed-in")
        button(app, "flight.settings").tap()
        button(app, "settings.brain").tap()
        visible(app, "192.168.1.20:11434 sees your screen. This iPhone turns your voice into words itself.")
        capture(app, "ai-own")
        button(app, "ai.skydive").tap()
        visible(app, "OpenAI hears you and sees your screen.")
        capture(app, "ai-skydive")
        button(app, "ai.own").tap()
        // Any model of the server can see and tap, and any other can listen.
        button(app, "ai.hands").tap()
        button(app, "own.testall").tap()
        visible(app, "Took no step")
        capture(app, "ai-models")
        button(app, "model.llama4:scout").tap()
        app.navigationBars["Sees and taps"].buttons.firstMatch.tap()
        visible(app, "llama4:scout")
        button(app, "ai.ears").tap()
        write(app, app.textFields["ears.model"].firstMatch, "deaf")
        button(app, "ears.add").tap()
        visible(app, "It heard nothing. It may not be a speech model.")
        button(app, "ears.whisper-1").tap()
        visible(app, "Heard “Open Maps.” in 0.6 s.")
        capture(app, "ai-ears")
        app.navigationBars["Hears you"].buttons.firstMatch.tap()
        visible(app, "192.168.1.20:11434 sees your screen and hears you.")
        // OpenRouter is one address more, and the first one stays.
        button(app, "ai.add").tap()
        write(app, app.textFields["own.address"].firstMatch, "openrouter.ai")
        button(app, "own.load").tap()
        visible(app, "Tested by Mobile Dive in an iPhone simulator")
        capture(app, "ai-openrouter")
        button(app, "model.anthropic/claude-opus-5.6").tap()
        button(app, "own.finish").tap()
        visible(app, "openrouter.ai sees your screen. This iPhone turns your voice into words itself.")
        button(app, "server.192.168.1.20:11434").tap()
        visible(app, "192.168.1.20:11434 sees your screen and hears you.")
        button(app, "server.openrouter.ai").tap()
        button(app, "ai.advanced").tap()
        capture(app, "ai-advanced")
        // Half a sentence of JSON is left out rather than sent.
        let json = app.descendants(matching: .any)["ai.json"].firstMatch
        for _ in 0..<3 where !json.isHittable { app.swipeUp() }
        json.tap()
        json.typeText("{\"top_p\":")
        visible(app, "Not valid JSON yet, so it’s left out.")
        json.typeText("0.9}")
        XCTAssertTrue(app.staticTexts["Not valid JSON yet, so it’s left out."].waitForNonExistence(timeout: 4))
        app.swipeDown()
        app.swipeUp()
        capture(app, "ai-advanced-lower")
        app.navigationBars["Advanced"].buttons.firstMatch.tap()
        visible(app, "1 changed")
        button(app, "ai.done").tap()
        visible(app, "Claude Opus 5.6 · openrouter.ai")
        capture(app, "ai-settings")
    }
    /// A server for agents is paired with an address and a code, and only over https.
    func testPairingAnAgentServer() {
        let app = open("--test-paired")
        defer { app.terminate() }
        button(app, "flight.connect.other").tap()
        button(app, "Cloud agent (MCP)").tap()
        let address = app.textFields["agent.address"].firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 5))
        write(app, address, "http://192.168.1.20:8787")
        button(app, "agent.pair").tap()
        visible(app, "Use an https address. Anything else could be read and changed on the way.")
        write(app, address, "phone.example.com")
        visible(app, "This iPhone only talks to https://phone.example.com")
        let code = app.textFields["agent.code"].firstMatch
        write(app, code, "ABCDE")
        button(app, "agent.pair").tap()
        visible(app, "The code has 25 letters and digits. Copy it again.")
        capture(app, "agent-pairing")
        write(app, code, "00000-00000-00000-00000-00000")
        button(app, "agent.pair").tap()
        visible(app, "The server didn’t accept this code. Codes work once and for a few minutes. Make a new one, and enter the address exactly as the server shows it.")
        write(app, code, "ABCDE-FGHJK-MNPQR-STVWX-YZ012")
        button(app, "agent.pair").tap()
        visible(app, "Agents you allowed")
        capture(app, "agent-paired")
        button(app, "Remove Claude").tap()
        visible(app, "None yet. A new agent asks you here during a session.")
        button(app, "agent.done").tap()
        button(app, "flight.finish").tap()
        button(app, "flight.start")
        button(app, "flight.settings").tap()
        visible(app, "Cloud agent through phone.example.com")
        capture(app, "agent-settings")
    }
    func testForegroundTouch() {
        let app = open("--test-paired")
        defer { app.terminate() }
        button(app,"flight.settings").tap()
        button(app,"flight.test")
        capture(app,"settings")
        button(app,"flight.test").tap()
        button(app,"Test one tap")
        capture(app,"tap")
        button(app,"Test one tap").tap()
        visible(app,"No verified tap","A positive transport response is not an actual tap")
        button(app,"Test one tap").tap()
        visible(app,"Testing")
        button(app,"Cancel").tap()
        visible(app,"Test stopped")
        button(app,"Test one tap").tap()
        visible(app,"Testing")
        app.images["Local touch target"].firstMatch.tap()
        visible(app,"Touch verified","Only the actual event can confirm")
        capture(app,"target")
        app.navigationBars["Test one tap"].buttons.firstMatch.tap()
        // Setup checked the controls by itself when the app opened.
        button(app,"flight.connect")
    }
    func testCheckCannotStartSharing() {
        let app = open("--test-paired","--test-signed-in")
        defer { app.terminate() }
        if app.buttons["flight.skip"].exists { button(app,"flight.skip").tap() }
        button(app,"flight.settings").tap()
        button(app,"flight.check").tap()
        visible(app,"Controls verified")
        button(app,"flight.start")
        XCTAssertFalse(app.buttons["flight.stop"].exists)
        XCTAssertFalse(app.staticTexts["Share your screen"].exists)
    }
    func testErrorRecoveryAndSharingCancel() {
        let app = open("--test-paired","--test-signed-in","--test-error")
        defer { app.terminate() }
        if app.buttons["flight.skip"].exists { button(app,"flight.skip").tap() }
        if app.buttons["flight.dismiss"].exists {button(app,"flight.dismiss").tap()}
        visible(app,"Ready when you are")
        button(app,"flight.start")
        capture(app,"ready")
        button(app,"flight.start").tap()
        visible(app,"Share your screen")
        capture(app,"sharing")
        let settings = app.buttons["flight.settings"].firstMatch
        XCTAssertTrue(!settings.exists || !settings.isHittable)
        button(app,"flight.stop").tap()
        button(app,"flight.start")
    }
}
