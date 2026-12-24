import SwiftUI

/// The way in we recommend: any model at an address its owner enters.
struct OwnPage: View {
    /// Says what was wrong, or nothing once it is saved. Without a key, the one
    /// already kept for this address stays.
    let save: (RouterSetup, String?) -> String?
    let close: () -> Void
    var body: some View {
        FlightPage(title: "Your own model", id: "own.done", close: close) { OwnForm(save: save, done: close) }
            .scrollDismissesKeyboard(.interactively)
    }
}
/// The same, one level inside Your AI.
struct OwnEditor: View {
    let save: (RouterSetup, String?) -> String?
    @Environment(\.dismiss) private var dismiss
    var body: some View { ChoicePage(title: "Your own model") { OwnForm(save: save) { dismiss() } }.scrollDismissesKeyboard(.interactively) }
}

struct OwnForm: View {
    let save: (RouterSetup, String?) -> String?
    let done: () -> Void
    @State private var address = RouterSetup.own?.server?.base.absoluteString ?? ""
    @State private var key = ""
    @State private var model = RouterSetup.own?.hands.id ?? ""
    @State private var kept = RouterSetup.own?.server.flatMap { OwnVault.read($0) == nil ? nil : $0.origin }
    /// The server that the key in the field is for. It is never sent to another.
    @State private var typedFor: String?
    @State private var offered: [String]?
    @State private var state = Note.none
    /// What the last test tried, for "Save anyway".
    @State private var tried: RouterSetup?
    @State private var work: Task<Void, Never>?
    @FocusState private var field: Field?
    private enum Field { case address, key, model }
    private enum Note: Equatable { case none, listing, testing, language, trouble(String), saved(String) }

    private var server: OwnServer? { try? OwnServer.read(address) }
    private var busy: Bool { [.listing, .testing, .language].contains(state) }
    private var hasKey: Bool { kept != nil && kept == server?.origin }

    var body: some View {
        FlightSection(title: "Address", footer: place, inset: 18) {
            TextField("http://192.168.1.20:11434/v1", text: $address).keyboardType(.URL).textContentType(.URL)
                .focused($field, equals: .address).submitLabel(.next).onSubmit { field = .key }
                .modifier(Entry(name: "Address", id: "own.address"))
        }
        FlightSection(title: "Key", footer: "Kept in the Keychain of this iPhone and only sent to this address. Leave it empty if your server doesn’t want one.", inset: 18) {
            SecureField(hasKey ? L("Saved") : L("Optional"), text: $key)
                .focused($field, equals: .key).submitLabel(.next).onSubmit { field = .model }
                .modifier(Entry(name: "Key", id: "own.key"))
        }
        FlightSection(title: "Model", footer: "It has to see pictures and use tools.", inset: 18) {
            HStack(spacing: 10) {
                TextField("Model name", text: $model).focused($field, equals: .model).submitLabel(.done)
                    .modifier(Entry(name: "Model name", id: "own.model"))
                if offered == nil {
                    Button("Show list", action: list).font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action)
                        .disabled(server == nil || busy).opacity(server == nil ? 0.4 : 1).frame(minHeight: 44).padding(.trailing, 18)
                        .accessibilityIdentifier("own.list")
                }
            }
            if let offered {
                if offered.isEmpty {
                    Text("This server doesn’t say which models it has. Enter the name.").font(.subheadline).foregroundStyle(FlightPalette.detail)
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(matching(offered), id: \.self) { name in
                    Pick(title: "\(name)", chosen: name == model) { model = name; field = nil }
                }
            }
        }
        VStack(spacing: 10) {
            note.font(.subheadline.weight(.medium)).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("own.note")
            if case .saved = state {
                Button("Done", action: done).buttonStyle(FlightButton()).accessibilityIdentifier("own.finish")
            } else {
                Button("Test and save", action: test).buttonStyle(FlightButton()).disabled(busy).opacity(busy ? 0.5 : 1)
                    .accessibilityIdentifier("own.test")
                if tried != nil, !busy {
                    Button("Save anyway") { if let tried { store(tried, L("Saved")) } }.buttonStyle(FlightTextButton()).accessibilityIdentifier("own.save")
                }
            }
        }
        .frame(maxWidth: 370).frame(maxWidth: .infinity)
        .onDisappear { work?.cancel(); UIApplication.shared.isIdleTimerDisabled = false }
        // Auto-Lock would end a test while a computer at home loads its model.
        .onChange(of: busy) { _, busy in UIApplication.shared.isIdleTimerDisabled = busy }
        .onChange(of: address) {
            if let typedFor, let origin = server?.origin, origin != typedFor { key = "" }
            offered = nil
            changed()
        }
        .onChange(of: key) { typedFor = key.isEmpty ? nil : server?.origin; offered = nil; changed() }
        .onChange(of: model) { changed() }
    }
    /// Where requests will go, exactly, or what is wrong with the address.
    private var place: LocalizedStringKey {
        if address.isEmpty { return "The base URL of any server that speaks OpenAI’s chat format, online or on your own network." }
        do { return "\(L("Requests go to %@", try OwnServer.read(address).address("chat/completions").absoluteString))" } catch {
            return field == .address ? "It ends with the version, usually /v1." : "\((error as? OwnServer.Wrong ?? .unreadable).message)"
        }
    }
    @ViewBuilder private var note: some View {
        switch state {
        case .none: EmptyView()
        case .listing: ProgressView()
        case .testing: waiting(server?.near == true ? "Asking for one tap… A computer at home may need a minute to load the model." : "Asking for one tap…")
        case .language: waiting("Getting speech recognition ready…")
        case .trouble(let words): Text(verbatim: words).foregroundStyle(FlightPalette.ink)
        case .saved(let words): Text(verbatim: words).foregroundStyle(FlightPalette.sea)
        }
    }
    private func waiting(_ words: LocalizedStringKey) -> some View {
        VStack(spacing: 8) { ProgressView(); Text(words).foregroundStyle(FlightPalette.detail) }
    }
    private func matching(_ names: [String]) -> [String] {
        let typed = model.trimmingCharacters(in: .whitespaces)
        let found = typed.isEmpty || names.contains(typed) ? names : names.filter { $0.localizedStandardContains(typed) }
        return Array((found.isEmpty ? names : found).prefix(30))
    }
    private func changed() {
        guard tried != nil || state != .none else { return }
        work?.cancel()
        tried = nil
        state = .none
    }

    /// The key to use now. Nil keeps the saved one.
    private func typedKey() throws -> String? {
        if !key.isEmpty { typedFor = server?.origin }
        guard let clean = OwnServer.key(key) else { throw Trouble(words: L("That doesn’t look like a key. Copy it again.")) }
        return clean.isEmpty && hasKey ? nil : clean
    }
    private struct Trouble: Error { let words: String }

    private func list() {
        field = nil
        guard let server else { return }
        do {
            let key = try typedKey() ?? OwnVault.read(server)
            state = .listing
            work = Task {
                let found: [String]
                do { found = try await RouterCatalog.names(at: server, key: key) } catch {
                    if !Task.isCancelled { state = .trouble((error as? RouterReply.Broken).map { FlightFault.declined(by: server.host, status: $0.status, words: $0.words).message } ?? L("Couldn’t reach %@.", server.host)) }
                    return
                }
                guard !Task.isCancelled else { return }
                offered = found
                state = .none
            }
        } catch { state = .trouble((error as? Trouble)?.words ?? "") }
    }
    private func test() {
        field = nil
        tried = nil
        do {
            let server = try OwnServer.read(address), key = try typedKey(), name = model.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { throw Trouble(words: L("Enter the name of a model first.")) }
            var setup = RouterSetup.own ?? RouterSetup(hands: .own(name, at: server))
            if setup.server?.base != server.base || setup.hands.id != name {
                // What was learned about another model or server doesn't count here.
                setup.server = server
                setup.hands = .own(name, at: server)
                setup.tuning.pixels = nil
            }
            state = .testing
            work = Task {
                let result = await RouterProbe.run(setup, key: key)
                guard !Task.isCancelled else { return }
                tried = result.setup
                switch result.outcome {
                case .hit(let seconds), .turned(_, let seconds): await finish(result.setup, L("Hit the target in %@. Saved.", ModelPrice.seconds(seconds)))
                case .missed: state = .trouble(L("Missed the target. It may not suit this."))
                case .idle: state = .trouble(L("It answered without taking the step. The model or its server may not support tools."))
                case .failed(let why): state = .trouble(why)
                }
            }
        } catch { state = .trouble((error as? Trouble)?.words ?? (error as? OwnServer.Wrong ?? .unreadable).message) }
    }
    /// The model works. Now this iPhone has to be able to listen.
    private func finish(_ setup: RouterSetup, _ words: String) async {
        state = .language
        do { try await PhoneSpeech.ready(setup.language) } catch {
            guard !Task.isCancelled else { return }
            let fault = error as? FlightFault ?? .deaf
            state = .trouble(([fault.message] + fault.steps.prefix(1)).joined(separator: " "))
            return
        }
        guard !Task.isCancelled else { return }
        store(setup, words)
    }
    private func store(_ setup: RouterSetup, _ words: String) {
        do {
            if let trouble = save(setup, try typedKey()) { state = .trouble(trouble) } else {
                tried = nil
                kept = setup.server.flatMap { OwnVault.read($0) == nil ? nil : $0.origin }
                state = .saved(words)
            }
        } catch { state = .trouble((error as? Trouble)?.words ?? "") }
    }
}

private struct Entry: ViewModifier {
    let name: LocalizedStringKey
    let id: String
    func body(content: Content) -> some View {
        content.font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(.horizontal, 18).frame(minHeight: 58)
            .accessibilityLabel(name).accessibilityIdentifier(id)
    }
}
