import SwiftUI

/// Pairs this iPhone with the owner's MCP server, which agents connect to.
struct AgentPage: View {
    /// Says what was wrong, or nothing once it is saved.
    let save: (AgentServer, Data) -> String?
    let close: () -> Void
    var body: some View {
        FlightPage(title: "Cloud agent (MCP)", id: "agent.done", close: close) { AgentForm(save: save, done: close) }
            .scrollDismissesKeyboard(.interactively)
    }
}

/// The server and who may use this iPhone through it, or the way to pair one.
struct AgentForm: View {
    let save: (AgentServer, Data) -> String?
    let done: () -> Void
    @State private var server = AgentServer.ready ? AgentServer.saved : nil
    @State private var renewing = false

    var body: some View {
        if let server, !renewing {
            FlightSection(footer: "Agents need a token from your server, and your yes on this iPhone the first time. They can only act during a session you start here.") {
                FlightRow(title: "Paired with", note: "\(server.host)", icon: "server.rack", hue: .sky)
                Button { renewing = true } label: { FlightRow(title: "Pair again or with another server", icon: "link", hue: .mint) { RowArrow() } }
                    .buttonStyle(RowButton()).accessibilityIdentifier("agent.again")
                AgentGuideRow()
            }
            FlightSection(title: "Agents you allowed", footer: server.allowed.isEmpty ? nil : "An agent you remove has to ask you again. To shut it out for good, take its token away on the server.") {
                if server.allowed.isEmpty {
                    Text("None yet. A new agent asks you here during a session.").font(.subheadline).foregroundStyle(FlightPalette.detail)
                        .padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
                ForEach(server.allowed.sorted { ($0.value.name, $0.key) < ($1.value.name, $1.key) }, id: \.key) { id, friend in
                    FlightRow(title: "\(friend.name)", note: friend.acts ? "Sees and uses this iPhone" : "Only sees the screen", icon: friend.acts ? "hand.tap.fill" : "eye.fill", hue: .lilac) {
                        Button("Remove", role: .destructive) { remove(id) }.font(.subheadline.weight(.semibold)).buttonStyle(.borderless)
                            .frame(minHeight: 44).accessibilityLabel("\(L("Remove %@", friend.name))")
                    }
                }
            }
        } else {
            PairServer(save: { next, key in
                let trouble = save(next, key)
                if trouble == nil { server = AgentServer.saved; renewing = false }
                return trouble
            })
            if server != nil { Button("Keep the current one") { renewing = false }.buttonStyle(FlightTextButton()).frame(maxWidth: .infinity) }
        }
    }
    private func remove(_ id: String) {
        // Saved anew from what is stored, in case a session added someone.
        guard var next = AgentServer.saved else { return }
        next.allowed[id] = nil
        AgentServer.saved = next
        server = next
    }
}

private struct AgentGuideRow: View {
    var body: some View {
        Link(destination: URL(string: "https://github.com/zhikkz/ios-dive/blob/HEAD/Docs/\(HomeLanguage.shown ? "zh-Hans/" : "")MCP.md")!) {
            FlightRow(title: "How to set up the server", icon: "book.fill", hue: .lilac) { RowArrow(leaves: true) }
        }
        .buttonStyle(RowButton()).accessibilityIdentifier("agent.guide")
    }
}

private struct PairServer: View {
    let save: (AgentServer, Data) -> String?
    @State private var address = AgentServer.saved?.origin ?? ""
    @State private var code = ""
    @State private var trouble: String?
    /// Paired, but not saved yet. The code can't be used again.
    @State private var made: (server: AgentServer, key: Data)?
    @State private var work: Task<Void, Never>?
    @FocusState private var field: Field?
    private enum Field { case address, code }

    var body: some View {
        FlightSection(title: "Server address", footer: place, inset: 18) {
            TextField(text: $address, prompt: Text(verbatim: "https://phone.example.com")) { Text("Server address") }.keyboardType(.URL).textContentType(.URL)
                .focused($field, equals: .address).submitLabel(.next).onSubmit { field = .code }
                .modifier(Entry(name: "Server address", id: "agent.address"))
        }
        FlightSection(title: "Pairing code", footer: "Your server shows it when you run its pair command. It works once, for ten minutes, and is never sent.", inset: 18) {
            TextField(text: $code, prompt: Text(verbatim: "XXXXX-XXXXX-XXXXX-XXXXX-XXXXX")) { Text("Pairing code") }
                .focused($field, equals: .code).submitLabel(.done).onSubmit(pair)
                .modifier(Entry(name: "Pairing code", id: "agent.code"))
        }
        FlightSection { AgentGuideRow() }
        VStack(spacing: 10) {
            if work != nil { ProgressView() } else if let trouble {
                Text(verbatim: trouble).font(.subheadline.weight(.medium)).foregroundStyle(FlightPalette.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("agent.note")
            }
            Button("Pair", action: pair).buttonStyle(FlightButton()).disabled(work != nil).opacity(work != nil ? 0.5 : 1)
                .accessibilityIdentifier("agent.pair")
        }
        .frame(maxWidth: 370).frame(maxWidth: .infinity)
        .onChange(of: address) { trouble = nil; made = nil }
        .onChange(of: code) { trouble = nil }
        .onDisappear { work?.cancel() }
    }
    /// The server's own part of the address, or what is wrong with it.
    private var place: LocalizedStringKey {
        if address.isEmpty { return "The https address of the MCP server you run." }
        do { return "\(L("This iPhone only talks to %@", try AgentServer.address(address).absoluteString))" } catch {
            return field == .address ? "It starts with https." : "\((error as? AgentFault ?? .address).message)"
        }
    }
    private func pair() {
        field = nil
        guard work == nil else { return }
        if made != nil { keep(); return }
        do {
            let base = try AgentServer.address(address)
            guard let plain = AgentServer.code(code) else { trouble = L("The code has 25 letters and digits. Copy it again."); return }
            trouble = nil
            work = Task {
                defer { work = nil }
                do {
                    let before = AgentServer.saved.flatMap { server in AgentVault.read().map { (server: server, key: $0) } }
                    made = try await AgentLink.pair(base, code: plain, name: UIDevice.current.name, before: before, send: AgentServer.line(base))
                    keep()
                } catch {
                    guard !Task.isCancelled else { return }
                    trouble = (error as? AgentFault)?.message ?? L("Couldn’t reach %@. Check that the server runs and that this address leads to it.", AgentServer(base: base, id: "").host)
                }
            }
        } catch { trouble = (error as? AgentFault ?? .address).message }
    }
    private func keep() {
        guard let made else { return }
        trouble = save(made.server, made.key)
        if trouble == nil { self.made = nil }
    }
}
