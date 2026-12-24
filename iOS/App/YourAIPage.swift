// Changed for iOS Dive. See NOTICE.
import SwiftUI

/// Who runs the phone, and the choices that change how. Everything applies from
/// the next call.
struct YourAIPage: View {
    let brain: Brain
    let use: (Brain) -> Void
    /// Saves a model of the owner's own and says what was wrong otherwise.
    let connect: (RouterSetup, String?) -> String?
    /// Keeps the server that agents connect to.
    let pairServer: (AgentServer, Data) -> String?
    let close: () -> Void
    @State private var setup = RouterSetup.saved
    @State private var own = RouterSetup.own

    var body: some View {
        FlightPage(title: "Your AI", id: "ai.done", close: close) {
            VStack(spacing: 10) {
                Choice(title: "Your own model", note: "Recommended. Any address, also at home", chosen: brain == .own, id: "ai.own") { use(.own) }
                Choice(title: "Your own mix", note: "On OpenRouter. Experimental", chosen: brain == .mix, id: "ai.mix") { use(.mix) }
                Choice(title: "Skydive", note: "On your ChatGPT plan", chosen: brain == .skydive, id: "ai.skydive") { use(.skydive) }
                Choice(title: "Cloud agent (MCP)", note: "Agents use this iPhone through your own server", chosen: brain == .agent, id: "ai.agent") { use(.agent) }
            }
            switch brain {
            case .own:
                if let given = Binding($own) { OwnSections(setup: given, save: save) } else { OwnForm(save: save, done: close) }
            case .mix: MixSections(setup: $setup)
            case .skydive: Text("OpenAI hears you and sees your screen.").modifier(SmallPrint())
            case .agent: AgentForm(save: pairServer, done: close)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: setup) { _, next in RouterSetup.saved = next }
        .onChange(of: own) { _, next in if let next { RouterSetup.own = next } }
    }
    private func save(_ next: RouterSetup, _ key: String?) -> String? {
        let trouble = connect(next, key)
        if trouble == nil { own = RouterSetup.own }
        return trouble
    }
}
private struct OwnSections: View {
    @Binding var setup: RouterSetup
    let save: (RouterSetup, String?) -> String?
    @State private var last = RouterTally.last
    var body: some View {
        FlightSection(footer: "\(L("%@ sees your screen. This iPhone turns your voice into words itself.", setup.server?.host ?? ""))") {
            NavigationLink { OwnEditor(save: save) } label: {
                FlightRow(title: "Address and model", note: "\([setup.server?.host, setup.hands.name].compactMap { $0 }.joined(separator: " · "))", icon: "network", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.address")
            NavigationLink { AdvancedPage(setup: $setup) } label: {
                FlightRow(title: "Advanced", note: setup.changes == 0 ? nil : "\(L("%@ changed", setup.changes))",
                    icon: "slider.horizontal.3", hue: .lilac) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.advanced")
            if let last, last.model == setup.hands.name {
                FlightRow(title: "Last call", note: "\(last.words(priced: false))", icon: "clock.fill", hue: .mint)
            }
        }
    }
}
private extension RouterTally {
    /// What the choices did for their owner, in numbers only.
    func words(priced: Bool) -> String {
        [L(requests == 1 ? "%@ request" : "%@ requests", requests), each.map { L("%@ a step", ModelPrice.seconds($0)) }, priced ? ModelPrice.words(dollars * 100) : nil]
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

private struct MixSections: View {
    @Binding var setup: RouterSetup
    @State private var credit: Double?
    @State private var last = RouterTally.last

    var body: some View {
        FlightSection(footer: footer) { Tradeoff(setup: $setup).padding(18) }
        FlightSection {
            NavigationLink { HandsPage(hands: $setup.hands) } label: {
                FlightRow(title: "Sees and taps", note: "\(setup.hands.name)", icon: "hand.tap.fill", hue: .sky) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.hands")
            NavigationLink { EarsPage(ears: $setup.ears) } label: {
                FlightRow(title: "Hears you", note: "\(setup.ears.name)", icon: "ear.fill", hue: .rose) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.ears")
            NavigationLink { AdvancedPage(setup: $setup) } label: {
                FlightRow(title: "Advanced", note: setup.changes == 0 ? nil : "\(L("%@ changed", setup.changes))",
                    icon: "slider.horizontal.3", hue: .lilac) { RowArrow() }
            }
            .buttonStyle(RowButton()).accessibilityIdentifier("ai.advanced")
        }
        FlightSection(footer: "\(L("ElevenLabs hears you. %@ sees your screen.", setup.hands.maker))") {
            if let last {
                FlightRow(title: "Last call", note: "\(last.words(priced: true))", icon: "clock.fill", hue: .lilac)
            }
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
        .task { credit = await RouterCatalog.credit() }
    }
    private var footer: LocalizedStringKey? {
        if setup.hands.passed == nil { return "Not tested." }
        return setup.tuning.changes > 0 ? "Tested without your own settings." : nil
    }
}

/// The three tested places between fast and careful, and what each one means.
private struct Tradeoff: View {
    @Binding var setup: RouterSetup
    private var place: Binding<Double> {
        Binding(get: { Double((setup.preset ?? .balanced).rawValue) }, set: { value in
            guard let preset = RouterSetup.Preset(rawValue: Int(value.rounded())), preset != setup.preset else { return }
            setup.hands = preset.model
        })
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.title3.weight(.bold)).tracking(-0.4)
            VStack(spacing: 6) {
                Slider(value: place, in: 0...2, step: 1) { Text("Speed or accuracy") } minimumValueLabel: {
                    Image(systemName: "hare.fill")
                } maximumValueLabel: {
                    Image(systemName: "scope")
                }
                .tint(FlightPalette.sea).opacity(setup.preset == nil ? 0.45 : 1).accessibilityIdentifier("ai.tradeoff")
                .accessibilityValue(Text(title))
                HStack { Text("Faster"); Spacer(); Text("More accurate") }.font(.caption).foregroundStyle(FlightPalette.detail)
            }
            if setup.hands.passed != nil {
                HStack(alignment: .top, spacing: 10) {
                    Fact(value: setup.hands.pace.map(ModelPrice.seconds), label: "a step")
                    Fact(value: setup.hands.passed.map { L("%@ of %@", $0, RouterModel.trials) }, label: "tests passed")
                    Fact(value: setup.hands.each.map(ModelPrice.words), label: "a request")
                }
            }
        }
    }
    private var title: LocalizedStringKey {
        switch setup.preset {
        case .fastest: "Fastest"
        case .balanced: "Balanced"
        case .careful: "Most careful"
        case nil: "Your own pick"
        }
    }
}
private struct Fact: View {
    let value: String?
    let label: LocalizedStringKey
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value ?? "–").font(.headline).monospacedDigit().contentTransition(.numericText())
            Text(label).font(.caption).foregroundStyle(FlightPalette.detail).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}
enum ModelPrice {
    static func words(_ cents: Double) -> String {
        cents < 1 ? L("under 1¢") : cents < 100 ? L("%@¢", Int(cents.rounded())) : (cents / 100).formatted(.currency(code: "USD"))
    }
    static func seconds(_ value: Double) -> String { L("%@ s", value.formatted(.number.precision(.fractionLength(1)))) }
}
private extension RouterModel {
    var each: Double? { cents.map { $0 / 10 } }
}

private struct EarsPage: View {
    @Binding var ears: RouterSetup.Ears
    var body: some View {
        ChoicePage(title: "Hears you") {
            FlightSection(footer: "Both understand many languages.", inset: 18) {
                ForEach(RouterSetup.Ears.allCases) { option in
                    Pick(title: "\(option.name)", note: option.foresees ? "Can tell when you’re about to finish" : "Waits until you’ve finished",
                        chosen: option == ears) { ears = option }
                }
            }
        }
    }
}

private struct HandsPage: View {
    @Binding var hands: RouterModel
    @State private var others = [RouterModel]()
    @State private var failed = false
    @State private var query = ""
    private var found: [RouterModel] {
        let words = query.trimmingCharacters(in: .whitespaces)
        let known = Set(RouterModel.tested.map(\.id))
        return others.filter { !known.contains($0.id) && (words.isEmpty || $0.name.localizedStandardContains(words) || $0.maker.localizedStandardContains(words)) }
    }
    var body: some View {
        ChoicePage(title: "Sees and taps") {
            if query.isEmpty {
                FlightSection(title: "Tested by Mobile Dive in an iPhone simulator", footer: "Time a step, tests passed, cost a request.", inset: 18) {
                    ForEach(RouterModel.tested) { model in row(model) }
                }
            }
            if !RouterModel.tested.contains(where: { $0.id == hands.id }), query.isEmpty {
                FlightSection(title: "Your pick", inset: 18) { row(hands) }
            }
            FlightSection(title: "Everything else on OpenRouter", footer: "Not tested. Some will miss.", inset: 18) {
                if found.isEmpty {
                    Text(failed ? "Couldn’t load the list. Check your connection." : others.isEmpty ? "Loading…" : "No match.")
                        .font(.subheadline).foregroundStyle(FlightPalette.detail).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    ForEach(found.prefix(query.isEmpty ? 12 : 40)) { model in row(model) }
                }
            }
        }
        .searchable(text: $query, prompt: "Search models")
        .task {
            guard others.isEmpty else { return }
            do { others = try await RouterCatalog.models(); failed = others.isEmpty } catch { failed = true }
        }
    }
    private func row(_ model: RouterModel) -> some View {
        Pick(title: "\(model.name)", note: "\(facts(model))", chosen: model.id == hands.id) { hands = model }
    }
    private func facts(_ model: RouterModel) -> String {
        [model.maker, model.pace.map(ModelPrice.seconds), model.passed.map { L("%@ of %@", $0, RouterModel.trials) },
         model.each.map { model.pace == nil && $0 >= 1 ? L("about %@", ModelPrice.words($0)) : ModelPrice.words($0) }]
            .compactMap { $0 }.joined(separator: " · ")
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
