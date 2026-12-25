import SwiftUI

/// The models of one server, to choose the one that sees and taps. A tap tries
/// it out first, so a call never depends on one that can't do it.
struct ModelPicker: View {
    /// What the test is made with: the server and its owner's settings.
    let setup: RouterSetup
    /// The one in use, by its full name.
    let chosen: String?
    /// Typed and not saved yet. Nil takes the key kept for this server.
    var key: String?
    @Binding var list: ModelList
    /// One that works, or that its owner takes anyway.
    let use: (RouterSetup) -> Void
    @State private var query = ""
    @State private var testing = Set<String>()
    @State private var busy = false
    @State private var trouble: Trouble?
    @State private var work: Task<Void, Never>?
    @FocusState private var writing: Bool
    private struct Trouble { let name: String, words: String, setup: RouterSetup? }

    private var server: OwnServer { setup.server }
    private var typed: String { OwnServer.plain(query) }
    /// So many at first. Typing finds the rest.
    private var most: Int { query.isEmpty ? 20 : 40 }

    var body: some View {
        let all = ModelList.matching(query, in: list.all(at: server)) { server.market ? [$0.id, $0.name, $0.maker] : [$0.id] }
        let added = all.filter { list.added.contains($0.id) }, rest = all.filter { !list.added.contains($0.id) }
        let tested = server.market ? rest.filter { $0.passed != nil } : [], others = rest.filter { !server.market || $0.passed == nil }
        let shown = Array(others.prefix(most)), open = (added + tested + shown).filter { list.trials[$0.id] == nil }.prefix(10)
        VStack(alignment: .leading, spacing: 24) {
            finder(Array(open))
            if list.all(at: server).isEmpty {
                if list.asked { Text("This server doesn’t say which models it has. Type a name above and add it.").modifier(SmallPrint()) }
            } else if all.isEmpty { Text("No match.").modifier(SmallPrint()) }
            if !added.isEmpty { FlightSection(title: "Added by you", inset: 18) { ForEach(added) { row($0, mine: true) } } }
            if !tested.isEmpty {
                FlightSection(title: "Tested by Mobile Dive in an iPhone simulator", footer: "Time a step, tests passed, cost a request.", inset: 18) { ForEach(tested) { row($0) } }
            }
            if !shown.isEmpty {
                FlightSection(title: server.market ? "Everything else on OpenRouter" : "On this server",
                              footer: others.count > shown.count ? "\(L("%@ more. Type to find them.", others.count - shown.count))" : nil, inset: 18) { ForEach(shown) { row($0) } }
            }
        }
        // Auto-Lock would end a test while a computer at home loads its model.
        .onChange(of: busy) { _, busy in UIApplication.shared.isIdleTimerDisabled = busy }
        .onDisappear { stop(); UIApplication.shared.isIdleTimerDisabled = false }
    }
    private func finder(_ open: [RouterModel]) -> some View {
        FlightSection(title: "Find or add a model", footer: "It has to see pictures and use tools. Is one missing? Type its full name and add it.", inset: 18) {
            HStack(spacing: 10) {
                TextField("Name", text: $query).focused($writing).submitLabel(.done).onSubmit { writing = false }
                    .modifier(Entry(name: "Model name", id: "own.model"))
                if !typed.isEmpty, list.model(typed, at: server) == nil {
                    Button("Add", action: add).font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action).frame(minHeight: 44)
                        .disabled(busy).padding(.trailing, 18).accessibilityIdentifier("own.add")
                }
            }
            if busy {
                action(title: "Stop testing", icon: "stop.fill", id: "own.stop", stop)
            } else if open.count > 1 {
                action(title: "\(L("Test the next %@", open.count))", icon: "checkmark.seal", note: "One request each. A tap on a model also tests it.", id: "own.testall") { tryOut(open) }
            }
        }
    }
    private func action(title: LocalizedStringKey, icon: String, note: LocalizedStringKey? = nil, id: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Label(title, systemImage: icon).font(.body.weight(.medium)).foregroundStyle(FlightPalette.action)
                    if let note { Text(note).font(.footnote).foregroundStyle(FlightPalette.detail) }
                }
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(RowButton()).accessibilityIdentifier(id)
    }
    private func row(_ model: RouterModel, mine: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { pick(model) } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: model.name).font(.body.weight(.medium))
                            Text(verbatim: facts(model)).font(.footnote).foregroundStyle(FlightPalette.detail)
                        }
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                        if testing.contains(model.id) { ProgressView() }
                        else if model.id == chosen { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(FlightPalette.sea) }
                    }
                    .padding(.horizontal, 18).padding(.vertical, 13).contentShape(Rectangle())
                }
                .buttonStyle(RowButton()).accessibilityAddTraits(model.id == chosen ? .isSelected : []).accessibilityIdentifier("model." + model.id)
                if mine, model.id != chosen, !busy {
                    Button("Remove", role: .destructive) { list.remove(model.id); if trouble?.name == model.id { trouble = nil } }
                        .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 44).padding(.trailing, 18)
                        .accessibilityLabel("\(L("Remove %@", model.name))")
                }
            }
            if let trouble, trouble.name == model.id {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: trouble.words).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("own.note")
                    if let anyway = trouble.setup {
                        Button("Use anyway") { use(anyway) }.font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action).frame(minHeight: 44)
                            .buttonStyle(.borderless).accessibilityIdentifier("own.save")
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 10)
            }
        }
    }
    /// Its own test counts before what others found.
    private func facts(_ model: RouterModel) -> String {
        if testing.contains(model.id) { return server.near ? L("Asking for one tap… A computer at home may need a minute to load the model.") : L("Asking for one tap…") }
        let trial: String? = switch list.trials[model.id]?.end {
        case .hit: L("Hit the target in %@", ModelPrice.seconds(list.trials[model.id]?.seconds ?? 0))
        case .missed: L("Missed the target")
        case .idle: L("Took no step")
        case nil: nil
        }
        guard server.market else { return trial ?? L("Not tested yet") }
        return [trial, model.maker, trial == nil ? model.pace.map(ModelPrice.seconds) : nil, model.passed.map { L("%@ of %@", $0, RouterModel.trials) },
                model.cents.map { model.pace == nil && $0 >= 10 ? L("about %@", ModelPrice.words($0 / 10)) : ModelPrice.words($0 / 10) }]
            .compactMap { $0 }.joined(separator: " · ")
    }

    private func add() {
        writing = false
        guard let name = list.add(query, at: server) else { return }
        query = ""
        if let model = list.model(name, at: server) { pick(model) }
    }
    private func pick(_ model: RouterModel) {
        writing = false
        if list.trials[model.id]?.end == .hit { trouble = nil; use(setup.with(model)); return }
        guard !busy else { return }
        trouble = nil
        start { if let works = await test(model, alone: true) { use(works) } }
    }
    /// A computer at home has room for one model at a time.
    private func tryOut(_ models: [RouterModel]) {
        writing = false
        trouble = nil
        let lanes = server.near ? 1 : 3
        start {
            await withTaskGroup(of: Void.self) { group in
                for (index, model) in models.enumerated() {
                    if index >= lanes { await group.next() }
                    // A wrong key or no connection is the same for every one of them.
                    guard !Task.isCancelled, trouble == nil else { break }
                    group.addTask { @MainActor in _ = await test(model, alone: false) }
                }
            }
        }
    }
    private func start(_ run: @escaping @MainActor () async -> Void) {
        busy = true
        work = Task { @MainActor in
            await run()
            if !Task.isCancelled { busy = false }
        }
    }
    private func stop() {
        work?.cancel()
        testing = []
        busy = false
    }
    /// The setup with this model, if it hit the target.
    private func test(_ model: RouterModel, alone: Bool) async -> RouterSetup? {
        testing.insert(model.id)
        let result = await RouterProbe.run(setup.with(model), key: key)
        guard !Task.isCancelled else { return nil }
        testing.remove(model.id)
        func failed(_ end: ModelList.Trial.End, _ words: String) {
            list.note(.init(end: end), for: model.id)
            if alone { trouble = Trouble(name: model.id, words: words, setup: result.setup) }
        }
        switch result.outcome {
        case .hit(let seconds), .turned(_, let seconds):
            list.note(.init(end: .hit, seconds: seconds, pixels: result.setup.fitted.pixels), for: model.id)
            return result.setup
        case .missed: failed(.missed, L("Missed the target. It may not suit this."))
        case .idle: failed(.idle, L("It answered without taking the step. The model or its server may not support tools."))
        // Something about this model, such as no support for pictures. The others may do.
        case .refused(let why): failed(.idle, why)
        case .failed(let why): trouble = Trouble(name: model.id, words: why, setup: alone ? result.setup : nil)
        }
        return nil
    }
}

/// Who turns the owner's voice into words: this iPhone, or a model on the server.
struct EarsPicker: View {
    let setup: RouterSetup
    @Binding var list: ModelList
    let use: (String?) -> Void
    @State private var query = ""
    @State private var testing: String?
    @State private var said: (name: String?, words: String, anyway: Bool)?
    @State private var work: Task<Void, Never>?
    @FocusState private var writing: Bool
    private var server: OwnServer { setup.server }
    private var typed: String { OwnServer.plain(query) }

    var body: some View {
        FlightSection(footer: "The sound of your voice never leaves this iPhone, only the words do.", inset: 18) {
            Pick(title: "This iPhone", note: "Recommended. The fastest", chosen: setup.ears == nil) { choosePhone() }.accessibilityIdentifier("ears.phone")
            if let said, said.name == nil { result(said) }
        }
        FlightSection(title: "Models on this server", footer: note, inset: 18) {
            HStack(spacing: 10) {
                TextField("Find or add a speech model", text: $query).focused($writing).submitLabel(.done).onSubmit { writing = false }
                    .modifier(Entry(name: "Speech model", id: "ears.model"))
                if !typed.isEmpty, !list.listeners.contains(typed) {
                    Button("Add", action: add).font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action).frame(minHeight: 44)
                        .disabled(testing != nil).padding(.trailing, 18).accessibilityIdentifier("ears.add")
                }
            }
            ForEach(ModelList.matching(query, in: list.listeners) { [$0, RouterSetup.title($0)] }, id: \.self) { name in row(name) }
        }
        .onDisappear { work?.cancel(); testing = nil }
    }
    private var note: LocalizedStringKey? {
        guard !list.listeners.isEmpty else { return list.asked ? "This server names no speech model. If it has one, add it by its full name." : nil }
        return "\(L("The sound of your voice then goes to %@. A tap tests a model with a sentence in the voice of iOS.", server.host))"
    }
    private func row(_ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Pick(title: "\(RouterSetup.title(name))", note: testing == name ? "Listening to a sentence…" : about(name), chosen: setup.ears == name) { choose(name) }
                    .accessibilityIdentifier("ears." + name)
                if testing == name { ProgressView().padding(.trailing, 18) } else if list.addedEars.contains(name), setup.ears != name, testing == nil {
                    Button("Remove", role: .destructive) { list.remove(name, listens: true) }
                        .font(.subheadline.weight(.semibold)).buttonStyle(.borderless).frame(minHeight: 44).padding(.trailing, 18)
                        .accessibilityLabel("\(L("Remove %@", name))")
                }
            }
            if let said, said.name == name { result(said) }
        }
    }
    private func about(_ name: String) -> LocalizedStringKey {
        guard server.market, let place = RouterSetup.live.firstIndex(of: name) else { return "Writes down each sentence once you’ve finished it" }
        return place == 0 ? "Listens live. Can tell when you’re about to finish" : "Listens live. Waits until you’ve finished"
    }
    private func result(_ said: (name: String?, words: String, anyway: Bool)) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: said.words).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("ears.note")
            if said.anyway {
                Button("Use anyway") { use(said.name); self.said = nil }.font(.body.weight(.semibold)).foregroundStyle(FlightPalette.action).frame(minHeight: 44)
                    .buttonStyle(.borderless).accessibilityIdentifier("ears.anyway")
            }
        }
        .padding(.horizontal, 18).padding(.bottom, 10).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func add() {
        writing = false
        guard let name = list.add(query, at: server, listens: true) else { return }
        query = ""
        choose(name)
    }
    private func choosePhone() {
        work?.cancel()
        testing = nil; said = nil
        use(nil)
        work = Task {
            do { try await PhoneSpeech.ready(setup.language) } catch {
                if !Task.isCancelled { said = (nil, (error as? FlightFault ?? .deaf).message, false) }
            }
        }
    }
    private func choose(_ name: String) {
        guard testing == nil else { return }
        writing = false
        said = nil
        testing = name
        work = Task {
            var next = setup
            next.ears = name
            let outcome = await EarsProbe.run(next)
            guard !Task.isCancelled else { return }
            testing = nil
            switch outcome {
            case .heard(let words, let seconds): use(name); said = (name, L("Heard “%@” in %@.", words, ModelPrice.seconds(seconds)), false)
            case .nothing: said = (name, L("It heard nothing. It may not be a speech model."), true)
            case .failed(let why): said = (name, why, true)
            }
        }
    }
}

enum ModelPrice {
    static func words(_ cents: Double) -> String {
        cents < 1 ? L("under 1¢") : cents < 100 ? L("%@¢", Int(cents.rounded())) : (cents / 100).formatted(.currency(code: "USD"))
    }
    static func seconds(_ value: Double) -> String { L("%@ s", value.formatted(.number.precision(.fractionLength(1)))) }
}
