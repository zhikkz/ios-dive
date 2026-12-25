// Changed for iOS Dive. See NOTICE.
import SwiftUI

/// Who runs the phone, and the choices that change how. Everything applies from
/// the next call.
struct YourAIPage: View {
    let brain: Brain
    let use: (Brain) -> Void
    /// Saves a server of the owner's own and says what was wrong otherwise.
    let connect: (RouterSetup, String?) -> String?
    /// Forgets one with its key.
    let forget: (OwnServer) -> String?
    /// Keeps the server that agents connect to.
    let pairServer: (AgentServer, Data) -> String?
    let close: () -> Void
    @State private var own = RouterSetup.own
    /// The first server is being entered. The form stays until its owner is done
    /// with it, because it also gets speech recognition ready.
    @State private var adding = RouterSetup.own == nil

    var body: some View {
        FlightPage(title: "Your AI", id: "ai.done", close: close) {
            VStack(spacing: 10) {
                Choice(title: "Your own model", note: "Recommended. Any address: OpenRouter, another service or your own network", chosen: brain == .own, id: "ai.own") { use(.own) }
                Choice(title: "Skydive", note: "On your ChatGPT plan", chosen: brain == .skydive, id: "ai.skydive") { use(.skydive) }
                Choice(title: "Cloud agent (MCP)", note: "Agents use this iPhone through your own server", chosen: brain == .agent, id: "ai.agent") { use(.agent) }
            }
            switch brain {
            case .own:
                // Its value may still be read while the page goes away.
                if !adding, let given = own { OwnSections(setup: Binding(get: { own ?? given }, set: { own = $0 }), save: save, forget: remove) }
                else { OwnForm(former: nil, save: save) { adding = false } }
            case .skydive: Text("OpenAI hears you and sees your screen.").modifier(SmallPrint())
            case .agent: AgentForm(save: pairServer, done: close)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: own) { _, next in if let next { RouterSetup.own = next } }
        .onChange(of: brain) { adding = own == nil }
    }
    private func save(_ next: RouterSetup, _ key: String?) -> String? {
        let trouble = connect(next, key)
        if trouble == nil { own = RouterSetup.own }
        return trouble
    }
    private func remove(_ server: OwnServer) -> String? {
        let trouble = forget(server)
        if trouble == nil { own = RouterSetup.own; adding = own == nil }
        return trouble
    }
}

/// The server in use: what acts, what listens and how. Any mix of its models works.
private struct OwnSections: View {
    @Binding var setup: RouterSetup
    let save: (RouterSetup, String?) -> String?
    let forget: (OwnServer) -> String?
    @State private var last = RouterTally.last
    @State private var credit: Double?
    var body: some View {
        FlightSection(footer: "\(L(setup.ears == nil ? "%@ sees your screen. This iPhone turns your voice into words itself." : "%@ sees your screen and hears you.", setup.server.host))") {
            NavigationLink { OwnEditor(former: setup, save: save, forget: forget) } label: {
                FlightRow(title: "Address and key", note: "\(setup.server.host)", icon: "network", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.address")
            NavigationLink { Later { HandsPage(setup: $setup) } } label: {
                FlightRow(title: "Sees and taps", note: "\(setup.hands.name)", icon: "hand.tap.fill", hue: .mint) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.hands")
            NavigationLink { Later { EarsPage(setup: $setup) } } label: {
                FlightRow(title: "Hears you", note: setup.ears.map { "\(RouterSetup.title($0))" } ?? "This iPhone", icon: "ear.fill", hue: .rose) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.ears")
            NavigationLink { AdvancedPage(setup: $setup) } label: {
                FlightRow(title: "Advanced", note: setup.changes == 0 ? nil : "\(L("%@ changed", setup.changes))",
                    icon: "slider.horizontal.3", hue: .lilac) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.advanced")
        }
        if setup.server.market || last?.model == setup.hands.name {
            FlightSection {
                if let last, last.model == setup.hands.name {
                    FlightRow(title: "Last call", note: "\(last.words)", icon: "clock.fill", hue: .mint)
                }
                if setup.server.market {
                    Link(destination: URL(string: "https://openrouter.ai/activity")!) {
                        FlightRow(title: "OpenRouter credit", icon: "creditcard.fill", hue: .mint) {
                            HStack(spacing: 6) {
                                if let credit { Text(credit, format: .currency(code: "USD")).font(.subheadline.weight(.semibold)).monospacedDigit() }
                                RowArrow(leaves: true)
                            }
                        }
                    }
                    .buttonStyle(RowButton())
                }
            }
            .task(id: setup.server.base) { credit = setup.server.market ? await RouterCatalog.credit() : nil }
        }
        FlightSection(title: "Other servers", footer: others.isEmpty ? nil : "Tap one to use it. Each keeps its own key and choices.") {
            ForEach(others, id: \.server.base) { other in
                Button { setup = other } label: {
                    FlightRow(title: "\(other.server.host)", note: "\(other.hands.name)", icon: "network", hue: .sky) {
                        Text("Use").font(.subheadline.weight(.semibold)).foregroundStyle(FlightPalette.action)
                    }
                }
                .buttonStyle(RowButton()).accessibilityIdentifier("server." + other.server.host)
            }
            NavigationLink { OwnEditor(save: save) } label: {
                FlightRow(title: "Add a server", icon: "plus", hue: .lilac) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.add")
        }
    }
    /// In an order that stays when one of them is chosen.
    private var others: [RouterSetup] { RouterSetup.known.filter { $0.server.base != setup.server.base }.sorted { $0.server.base.absoluteString < $1.server.base.absoluteString } }
}
/// Made when it opens and not with the link to it, so it reads what is saved by then.
private struct Later<Page: View>: View {
    @ViewBuilder let page: () -> Page
    var body: some View { page() }
}
/// Which model on the server sees and taps.
private struct HandsPage: View {
    @Binding var setup: RouterSetup
    @State private var list: ModelList
    init(setup: Binding<RouterSetup>) {
        _setup = setup
        _list = State(initialValue: ModelList.saved(setup.wrappedValue.server))
    }
    var body: some View {
        ChoicePage(title: "Sees and taps") {
            Reload(server: setup.server, list: $list)
            ModelPicker(setup: setup, chosen: setup.hands.id, list: $list) { setup = $0 }
        }
        .onChange(of: list) { _, next in ModelList.save(next, for: setup.server) }
        .scrollDismissesKeyboard(.interactively)
    }
}
private struct EarsPage: View {
    @Binding var setup: RouterSetup
    @State private var list: ModelList
    init(setup: Binding<RouterSetup>) {
        _setup = setup
        _list = State(initialValue: ModelList.saved(setup.wrappedValue.server))
    }
    var body: some View {
        ChoicePage(title: "Hears you") {
            EarsPicker(setup: setup, list: $list) { setup.ears = $0 }
            Reload(server: setup.server, list: $list)
        }
        .onChange(of: list) { _, next in ModelList.save(next, for: setup.server) }
        .scrollDismissesKeyboard(.interactively)
    }
}
/// Asks the server again. What its owner added and the tests stay.
private struct Reload: View {
    let server: OwnServer
    @Binding var list: ModelList
    @State private var busy = false
    @State private var trouble: String?
    var body: some View {
        FlightSection(footer: trouble.map { "\($0)" }) {
            Button { Task { await load() } } label: {
                FlightRow(title: "Load the list again", note: "\(L("%@ to see and tap, %@ to listen", list.hands.count, list.ears.count))", icon: "arrow.clockwise", hue: .lilac) {
                    if busy { ProgressView() }
                }
            }
            .buttonStyle(RowButton()).disabled(busy).accessibilityIdentifier("ai.reload")
        }
        // Someone who used OpenRouter before this version has no list yet.
        .task { if !list.asked { await load() } }
    }
    private func load() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        trouble = nil
        do { list.take(try await RouterCatalog.load(server, key: OwnVault.read(server))) } catch {
            guard !Task.isCancelled else { return }
            trouble = ((error as? RouterReply.Broken).map { FlightFault.declined(by: server.host, status: $0.status, words: $0.words) } ?? .silent(server, error)).message
        }
    }
}
private extension RouterTally {
    /// What the choices did for their owner, in numbers only.
    var words: String {
        [L(requests == 1 ? "%@ request" : "%@ requests", requests), each.map { L("%@ a step", ModelPrice.seconds($0)) }, dollars > 0 ? ModelPrice.words(dollars * 100) : nil]
            .compactMap { $0 }.joined(separator: " · ")
    }
}
struct SmallPrint: ViewModifier {
    func body(content: Content) -> some View {
        content.font(.footnote).foregroundStyle(FlightPalette.detail).lineSpacing(2)
            .padding(.horizontal, 16).fixedSize(horizontal: false, vertical: true)
    }
}

private struct Choice: View {
    let title: LocalizedStringKey
    let note: LocalizedStringKey
    let chosen: Bool
    let id: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(note).font(.footnote).foregroundStyle(FlightPalette.detail)
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").font(.title3)
                    .foregroundStyle(chosen ? FlightPalette.sea : FlightPalette.detail.opacity(0.4))
            }
            .padding(.horizontal, 18).padding(.vertical, 14).contentShape(Rectangle())
            .flightCard()
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(FlightPalette.sea.opacity(chosen ? 0.6 : 0), lineWidth: 1.5))
        }
        .buttonStyle(.plain).accessibilityAddTraits(chosen ? .isSelected : []).accessibilityIdentifier(id)
    }
}

/// A second level inside the sheet, with the same sky and cards.
struct ChoicePage<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) { content }
                .frame(maxWidth: 560).frame(maxWidth: .infinity)
                .padding(.horizontal, 18).padding(.top, 10).padding(.bottom, 28)
        }
        .background { FlightSky(calm: true) }
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
    }
}
struct Pick: View {
    let title: LocalizedStringKey
    var note: LocalizedStringKey?
    let chosen: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.medium))
                    if let note { Text(note).font(.footnote).foregroundStyle(FlightPalette.detail) }
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                if chosen { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(FlightPalette.sea) }
            }
            .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(RowButton()).accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
