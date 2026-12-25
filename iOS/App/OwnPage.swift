import SwiftUI

/// The way in we recommend: any server its owner enters, and a model on it.
struct OwnPage: View {
    /// Says what was wrong, or nothing once it is saved. Without a key, the one
    /// already kept for this address stays.
    let save: (RouterSetup, String?) -> String?
    let close: () -> Void
    var body: some View {
        FlightPage(title: "Your own model", id: "own.done", close: close) { OwnForm(former: .own, save: save, done: close) }
            .scrollDismissesKeyboard(.interactively)
    }
}
/// The same, one level inside Your AI, for a server that is there or a new one.
struct OwnEditor: View {
    var former: RouterSetup?
    let save: (RouterSetup, String?) -> String?
    /// Nil where there is nothing to remove.
    var forget: ((OwnServer) -> String?)?
    @State private var asking = false
    @State private var trouble: String?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ChoicePage(title: former == nil ? "Another server" : "Address and key") {
            OwnForm(former: former, save: save) { dismiss() }
            if let former, let forget {
                VStack(spacing: 6) {
                    if let trouble { Text(verbatim: trouble).font(.subheadline.weight(.medium)) }
                    Button("Remove this server", role: .destructive) { asking = true }.buttonStyle(FlightTextButton()).accessibilityIdentifier("own.forget")
                        .confirmationDialog(Text("Remove this address and its key?"), isPresented: $asking, titleVisibility: .visible) {
                            Button("Remove", role: .destructive) {
                                trouble = forget(former.server)
                                if trouble == nil { dismiss() }
                            }
                        }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }
}

/// Address and key first, then what the server has, then one model that works.
struct OwnForm: View {
    /// The server it begins with. Nil for a new one.
    let former: RouterSetup?
    let save: (RouterSetup, String?) -> String?
    let done: () -> Void
    @State private var address: String
    @State private var key = ""
    /// The server in the address field, if there is a saved key for it.
    @State private var kept: String?
    /// The server that the key in the field is for. It is never sent to another.
    @State private var typedFor: String?
    /// What the server has, once it was asked.
    @State private var list: ModelList?
    @State private var state = Note.none
    @State private var work: Task<Void, Never>?
    @FocusState private var field: Field?
    private enum Field { case address, key }
    private enum Note: Equatable { case none, listing, trouble(String), saved(String) }
    /// The model works. Now this iPhone has to be able to listen, too.
    @State private var speech = Speech.ready
    private enum Speech: Equatable { case ready, getting, trouble(String) }

    init(former: RouterSetup?, save: @escaping (RouterSetup, String?) -> String?, done: @escaping () -> Void) {
        self.former = former
        self.save = save
        self.done = done
        _address = State(initialValue: former?.server.base.absoluteString ?? "")
        _kept = State(initialValue: former.flatMap { OwnVault.read($0.server) == nil ? nil : $0.server.origin })
    }

    private var server: OwnServer? { try? OwnServer.read(address) }
    private var hasKey: Bool { kept != nil && kept == server?.origin }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            FlightSection(title: "Address", footer: place, inset: 18) {
                TextField("http://192.168.1.20:11434/v1", text: $address).keyboardType(.URL).textContentType(.URL)
                    .focused($field, equals: .address).submitLabel(.next).onSubmit { field = .key }
                    .modifier(Entry(name: "Address", id: "own.address"))
            }
            FlightSection(title: "Key", footer: "Kept in the Keychain of this iPhone and only sent to this address. Leave it empty if your server doesn’t want one.", inset: 18) {
                SecureField(hasKey ? L("Saved") : L("Optional"), text: $key)
                    .focused($field, equals: .key).submitLabel(.done).onSubmit { load() }
                    .modifier(Entry(name: "Key", id: "own.key"))
            }
            if case .saved(let model) = state { finished(model) } else {
                VStack(spacing: 10) {
                    switch state {
                    case .listing: waiting("Asking for the models…")
                    case .trouble(let words): said(words, FlightPalette.ink)
                    case .none, .saved: EmptyView()
                    }
                    if list == nil {
                        Button("Load the models", action: load).buttonStyle(FlightButton()).disabled(state == .listing).opacity(state == .listing ? 0.5 : 1)
                            .accessibilityIdentifier("own.load")
                        if case .trouble = state, let server {
                            Button("Type the name of a model instead") { state = .none; list = .saved(server) }.buttonStyle(FlightTextButton()).accessibilityIdentifier("own.byhand")
                        }
                    } else if let server, let now = current(server) {
                        Button("\(L("Go on with %@", now.hands.name))") { finish(now) }.buttonStyle(FlightButton()).accessibilityIdentifier("own.keep")
                    }
                }
                .frame(maxWidth: 370).frame(maxWidth: .infinity)
                if let server, let list {
                    ModelPicker(setup: current(server) ?? former?.moved(to: server, hearing: list.listeners) ?? RouterSetup(hands: .own("", at: server), server: server),
                                chosen: current(server)?.hands.id, key: try? typedKey(), list: Binding(get: { self.list ?? list }, set: { self.list = $0 })) { finish($0) }
                }
            }
        }
        .onDisappear { work?.cancel() }
        .onChange(of: address) {
            if let typedFor, let origin = server?.origin, origin != typedFor { key = "" }
            // Another server that is saved already has its own.
            if let server, server.origin != kept { kept = OwnVault.read(server) == nil ? nil : server.origin }
            changed()
        }
        .onChange(of: key) { typedFor = key.isEmpty ? nil : server?.origin; changed() }
    }
    private func said(_ words: String, _ color: Color) -> some View {
        Text(verbatim: words).font(.subheadline.weight(.medium)).foregroundStyle(color).multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("own.trouble")
    }
    private func finished(_ model: String) -> some View {
        let ears = server.flatMap(current)?.ears
        return VStack(spacing: 14) {
            FlightSection(footer: "Change either under Settings, Your AI.") {
                FlightRow(title: "Sees and taps", note: "\(model)", icon: "hand.tap.fill", hue: .sky)
                FlightRow(title: "Hears you", note: ears.map { "\(RouterSetup.title($0))" } ?? "This iPhone", icon: "ear.fill", hue: .rose)
            }
            switch speech {
            case .ready: said(L("Saved. It’s ready."), FlightPalette.sea)
            case .getting: waiting("Saved. Getting speech recognition ready…")
            case .trouble(let words): said(words, FlightPalette.ink)
            }
            Button("Done", action: done).buttonStyle(FlightButton()).accessibilityIdentifier("own.finish")
            if list != nil { Button("Pick another model") { state = .none }.buttonStyle(FlightTextButton()).accessibilityIdentifier("own.again") }
        }
        .frame(maxWidth: .infinity)
    }
    /// The model used with this address so far.
    private func current(_ server: OwnServer) -> RouterSetup? { RouterSetup.known.first { $0.server.base == server.base } }

    /// Where requests will go, exactly, or what is wrong with the address.
    private var place: LocalizedStringKey {
        if address.isEmpty { return "The base URL of any server that speaks OpenAI’s chat format, such as OpenRouter, another service or a computer on your own network." }
        do { return "\(L("Requests go to %@", try OwnServer.read(address).address("chat/completions").absoluteString))" } catch {
            return field == .address ? "It ends with the version, usually /v1." : "\((error as? OwnServer.Wrong ?? .unreadable).message)"
        }
    }
    private func waiting(_ words: LocalizedStringKey) -> some View {
        VStack(spacing: 8) { ProgressView(); Text(words).font(.subheadline.weight(.medium)).foregroundStyle(FlightPalette.detail) }
    }
    private func changed() {
        guard list != nil || state != .none else { return }
        work?.cancel()
        list = nil
        state = .none
    }

    /// The key to use now. Nil keeps the saved one.
    private func typedKey() throws -> String? {
        guard let clean = OwnServer.key(key) else { throw Trouble(words: L("That doesn’t look like a key. Copy it again.")) }
        return clean.isEmpty && hasKey ? nil : clean
    }
    private struct Trouble: Error { let words: String }

    private func load() {
        field = nil
        guard state != .listing else { return }
        do {
            let server = try OwnServer.read(address)
            if !key.isEmpty { typedFor = server.origin }
            let key = try typedKey() ?? OwnVault.read(server)
            state = .listing
            work = Task {
                do {
                    let offer = try await RouterCatalog.load(server, key: key)
                    guard !Task.isCancelled else { return }
                    var next = ModelList.saved(server)
                    next.take(offer)
                    list = next
                    state = .none
                } catch {
                    guard !Task.isCancelled else { return }
                    let fault = (error as? RouterReply.Broken).map { FlightFault.declined(by: server.host, status: $0.status, words: $0.words) } ?? .silent(server, error)
                    state = .trouble(([fault.message] + (error is RouterReply.Broken ? [] : fault.steps.prefix(server.near ? 3 : 1))).joined(separator: " "))
                }
            }
        } catch { state = .trouble((error as? Trouble)?.words ?? (error as? OwnServer.Wrong ?? .unreadable).message) }
    }
    private func finish(_ setup: RouterSetup) {
        do {
            if let trouble = save(setup, try typedKey()) { state = .trouble(trouble); return }
        } catch { state = .trouble((error as? Trouble)?.words ?? ""); return }
        if let list { ModelList.save(list, for: setup.server) }
        kept = OwnVault.read(setup.server) == nil ? nil : setup.server.origin
        state = .saved(setup.hands.name)
        speech = setup.streams ? .ready : .getting
        guard speech == .getting else { return }
        work = Task {
            do {
                try await PhoneSpeech.ready(setup.language)
                if !Task.isCancelled { speech = .ready }
            } catch {
                guard !Task.isCancelled else { return }
                let fault = error as? FlightFault ?? .deaf
                speech = .trouble(([fault.message] + fault.steps.prefix(1)).joined(separator: " "))
            }
        }
    }
}

struct Entry: ViewModifier {
    let name: LocalizedStringKey
    let id: String
    func body(content: Content) -> some View {
        content.font(.body.monospaced()).textInputAutocapitalization(.never).autocorrectionDisabled()
            .padding(.horizontal, 18).frame(minHeight: 58)
            .accessibilityLabel(name).accessibilityIdentifier(id)
    }
}
