import AppKit
import KolomCore
import SwiftUI

#if canImport(FoundationModels)
    import FoundationModels
#endif

/// Whether Apple's on-device model (macOS 26 with Apple Intelligence) can be asked.
/// AskPlanner does the asking.
enum AskInterpreter {
    /// Why asking is unavailable, or nil when the model is ready.
    static var unavailableReason: String? {
        #if canImport(FoundationModels)
            if #available(macOS 26, *) {
                switch SystemLanguageModel.default.availability {
                case .available: return nil
                case .unavailable(.deviceNotEligible): return "This Mac does not support Apple Intelligence."
                case .unavailable(.appleIntelligenceNotEnabled):
                    return "Turn on Apple Intelligence in System Settings → Apple Intelligence & Siri."
                case .unavailable(.modelNotReady):
                    return "Apple Intelligence is still preparing its model. Try again in a few minutes."
                case .unavailable: return "Apple's on-device model is unavailable right now."
                }
            }
            return "Ask Kolom needs macOS 26 with Apple Intelligence."
        #else
            return "This build of Kolom was made without Apple's on-device model; build it with the macOS 26 SDK."
        #endif
    }

    /// Load the model while the user types, so the first answer is quick.
    static func prewarm() {
        #if canImport(FoundationModels)
            if #available(macOS 26, *), case .available = SystemLanguageModel.default.availability {
                LanguageModelSession().prewarm()
            }
        #endif
    }
}

/// State of one Ask Kolom panel.
final class AskModel: ObservableObject {
    enum Phase: Equatable {
        case idle, thinking
        case working(String)
        case done(String)
        case info(String)
    }
    @Published var text = ""
    @Published var phase = Phase.idle
    let screens: [String]
    let screenNames: [String]
    let pointer: Int
    let unavailable = AskInterpreter.unavailableReason
    /// Runs a checked action and calls back with whether it worked and what
    /// happened; grids call back once their windows are verified.
    /// `opened`: an earlier step opened apps, whose windows may take a moment.
    var perform: (_ action: AskAction, _ opened: Bool, _ done: @escaping (Bool, String) -> Void) -> Void = { _, _, done in done(false, "") }
    /// Removes the panel; `ran` is true when an action completed.
    var onClose: (_ ran: Bool) -> Void = { _ in }
    let voice = VoiceInput()
    /// Spoken, understood, and waiting for a yes or Return.
    private var pending: (text: String, actions: [AskAction])?
    /// The app of the window in use before the bar opened, for questions about it.
    var windowName: String?
    /// Replaces names said with the apps meant, before anything is asked or run.
    var prepare: (AskAction) -> AskOutcome = { .run($0) }
    /// An answer to read: the bar stays open after it.
    var keep = false
    /// What an answer suggests doing next, which waits for a yes.
    var offer: [AskAction]?
    /// What is open now, as the model is told.
    var desk: () -> AskDesk = { AskDesk(windows: [], screens: [], pointer: 1) }
    /// Windows by name, for a question before closing them.
    var names: ([String]) -> String = { "\($0.count) windows" }
    /// What was asked and done, for "now make it bigger".
    var remember: (AskDesk.Earlier) -> Void = { _ in }
    /// Everything between true and false was one request, and is undone as one.
    var group: (Bool) -> Void = { _ in }
    private var spoken = false
    private var task: Task<Void, Never>?
    private var closed = false
    init(screens: [String], screenNames: [String], pointer: Int) {
        self.screens = screens
        self.screenNames = screenNames
        self.pointer = pointer
        // While a question waits, the request stays in the bar and only the answer is heard.
        voice.heard = { [weak self] words in if self?.pending == nil { self?.text = words } }
        voice.finished = { [weak self] in self?.spoke() }
    }
    /// Starts listening, unless a request is running or listening is switched off.
    func listen() {
        guard !closed, !busy, unavailable == nil, VoiceInput.wanted else { return }
        pending = nil
        if case .info = phase { phase = .idle }
        voice.start()
    }
    /// The microphone button: stops and stays off, or listens now and from then on.
    func toggleVoice() {
        if voice.active {
            VoiceInput.wanted = false
            voice.stop()
        } else {
            VoiceInput.wanted = true
            text = ""
            listen()
        }
    }
    /// The keyboard wins: words that did not come from the microphone close it.
    func textChanged() {
        if let pending {
            guard pending.text != text else { return }
            self.pending = nil
            phase = .idle
            voice.stop()
        } else if voice.active, text != voice.words {
            voice.stop()
        }
    }
    private func spoke() {
        guard let waiting = pending else { return submit(spoken: true) }
        switch spokenAnswer(voice.words) {
        case .yes:
            pending = nil
            run(waiting.actions)
        case .no:
            pending = nil
            phase = .info("Cancelled. Nothing was changed.")
        case nil:
            // Something else was said: a new request, not a yes.
            pending = nil
            text = voice.words
            submit(spoken: true)
        }
    }
    var busy: Bool {
        if case .working = phase { return true }
        return phase == .thinking
    }
    func submit(spoken: Bool = false) {
        voice.stop()
        let request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !request.isEmpty, !busy, unavailable == nil else { return }
        if !spoken, let pending, pending.text == text {
            self.pending = nil
            return run(pending.actions)
        }
        self.spoken = spoken
        phase = .thinking
        task = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                // Every step is understood before the first one runs.
                let steps = askSteps(request)
                guard steps.count <= 6 else {
                    self.phase = .info("That is more than 6 steps. Try fewer at once.")
                    return
                }
                var actions: [AskAction] = []
                var app: String?
                var guessed = false
                var desk = self.desk()
                for step in steps {
                    let step = resolvePronoun(step, app: app)
                    var outcome: AskOutcome
                    if let sure = sureRequest(step, desk: desk) {
                        outcome = .run(sure)
                    } else {
                        let plan = try await AskPlanner.plan(step, desk: desk)
                        // Escape while the model was thinking cancels the request: nothing runs.
                        guard !Task.isCancelled, !self.closed else { return }
                        let (found, problem) = resolvePlan(plan, text: step, desk: desk)
                        outcome = problem.map { .explain($0) } ?? found.first.map { .run($0) } ?? .explain("I did not understand that. Try saying it another way.")
                        guessed = true
                    }
                    if case .run(let action) = outcome { outcome = self.prepare(action) }
                    switch outcome {
                    case .explain(let message):
                        self.phase = .info(steps.count > 1 ? "“\(step)”: \(message) Nothing was done." : message)
                        return
                    case .run(let action):
                        actions.append(action)
                        app = askSubject(action) ?? app
                        // "Then put it first" is about the windows of this step.
                        if let ids = askWindows(action), !ids.isEmpty { desk.earlier = .init(request: step, result: "done", windows: ids) }
                    }
                }
                let effects = actions.compactMap { action -> String? in
                    // What closes something is asked about by name when the model worked it out.
                    if case .closeWindows(let ids) = action, spoken || guessed || ids.count > 1 { return "close \(self.names(ids))" }
                    if case .quit = action, guessed { return spokenNeedsYes(action) }
                    return spoken ? spokenNeedsYes(action, window: self.windowName) : alwaysNeedsYes(action)
                }
                if effects.isEmpty {
                    self.run(actions)
                } else {
                    self.confirm(actions, "\(self.yes) to \(spokenList(effects)).")
                }
            } catch {
                guard !self.closed else { return }
                self.phase = .info("The on-device model could not answer: \(error.localizedDescription)")
            }
        }
    }
    private var yes: String { spoken ? "Say yes or press Return" : "Press Return" }
    private func confirm(_ actions: [AskAction], _ question: String) {
        pending = (text, actions)
        phase = .info(question)
        if spoken, VoiceInput.wanted { voice.start() }
    }
    /// Runs the steps in turn; the first that fails ends it, and says what was done.
    private func run(_ actions: [AskAction]) {
        let request = text
        var results: [String] = []
        var opened = false
        keep = false
        offer = nil
        group(true)
        func next(_ index: Int) {
            guard index < actions.count else {
                group(false)
                let message = results.joined(separator: ". ")
                if let ids = actions.last(where: { askWindows($0) != nil }).flatMap(askWindows) {
                    remember(.init(request: request, result: message, windows: ids))
                }
                if let offer {
                    let effects = offer.compactMap { spokenNeedsYes($0) }
                    return confirm(offer, "\(message) \(yes) to \(spokenList(effects)).")
                }
                if keep {
                    phase = .info(message)
                    return
                }
                phase = .done(message)
                DispatchQueue.main.asyncAfter(deadline: .now() + (results.count > 1 ? 2.2 : 1.2)) { [weak self] in
                    if self?.phase == .done(message) { self?.dismiss(ran: true) }
                }
                return
            }
            phase = .working(Self.describe(actions[index]))
            perform(actions[index], opened) { [weak self] ok, message in
                // Escape between steps stops the rest.
                guard let self, !self.closed else { return }
                results.append(message)
                guard ok else {
                    self.group(false)
                    self.phase = .info(results.joined(separator: ". "))
                    return
                }
                if case .open = actions[index] { opened = true }
                next(index + 1)
            }
        }
        next(0)
    }
    func dismiss(ran: Bool = false) {
        guard !closed else { return }
        closed = true
        group(false)
        voice.stop()
        task?.cancel()
        onClose(ran)
    }
    static func describe(_ action: AskAction) -> String {
        switch action {
        case .grid(let columns, let rows, _): "Opening a \(columns)×\(rows) Terminal grid…"
        case .undoGrid: "Undoing the last grid…"
        case .open(let apps, _): "Opening \(apps.formatted(.list(type: .and)))…"
        case .new(let piece, let app, _, _, _): "Opening a \(piece.name) in \(app)…"
        case .sites(let sites, _, _, _): "Opening \(spokenList(sites.map(\.name)))…"
        case .quit(let apps): "Quitting \(apps.formatted(.list(type: .and)))…"
        case .setUp(let name): "Setting up \(name)…"
        case .check: "Measuring for a second…"
        case .focus: "Looking for that window…"
        default: "Working…"
        }
    }
}

struct AskView: View {
    @ObservedObject var ask: AskModel
    @ObservedObject var voice: VoiceInput
    @KolomPreference("kolomTheme") private var theme = "Light"
    @FocusState private var typing: Bool
    init(ask: AskModel) {
        self.ask = ask
        voice = ask.voice
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "sparkles").font(.system(size: 18)).foregroundStyle(.tint)
                TextField(voice.state == .listening ? "Say what you want, or type…" : "Ask Kolom…", text: $ask.text).textFieldStyle(.plain).font(.system(size: 20))
                    .focused($typing).onSubmit { ask.submit() }.disabled(ask.unavailable != nil || ask.busy)
                if ask.busy { ProgressView().controlSize(.small) }
                if ask.unavailable == nil {
                    Button(action: ask.toggleVoice) {
                        Image(systemName: voice.active ? "mic.fill" : VoiceInput.wanted ? "mic" : "mic.slash")
                            .font(.system(size: 16)).frame(width: 24, height: 24)
                            .foregroundStyle(voice.state == .listening ? Color.red : Color.secondary)
                    }
                    .buttonStyle(.plain).disabled(ask.busy)
                    .help(voice.active ? "Stop listening, and stay off" : "Listen now, and each time this opens")
                    .accessibilityLabel(voice.active ? "Stop listening" : "Listen")
                }
                Button("Esc") { ask.dismiss() }.buttonStyle(.plain).foregroundColor(.secondary)
            }
            .padding(20)
            Divider()
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    ForEach(Array(ask.screenNames.enumerated()), id: \.offset) { index, name in
                        Text("\(index + 1) · \(name)")
                            .font(.system(size: 11, weight: index + 1 == ask.pointer ? .semibold : .regular))
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(
                                Capsule().fill(
                                    index + 1 == ask.pointer ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.06)))
                    }
                }
                result
            }
            .padding(20)
            Spacer(minLength: 0)
            Divider()
            if ask.unavailable == nil, let note = voice.note {
                Label(note, systemImage: voice.active || VoiceInput.wanted ? "mic" : "mic.slash")
                    .font(.system(size: 11)).foregroundColor(.secondary).padding(.horizontal, 20).padding(.top, 10)
            }
            Text(
                ask.unavailable == nil
                    ? "Understood by Apple's on-device model · nothing leaves this Mac" + ShortcutStore.shared.suffix(.ask) : "Ask Kolom is unavailable"
            )
            .font(.system(size: 10)).foregroundColor(.secondary).padding(.horizontal, 20).padding(.vertical, 12)
        }
        .frame(width: 600, height: 366)
        .background(KolomSurface(theme: theme == "Wallpaper" ? "Dark" : theme)).foregroundColor(.primary)
        .preferredColorScheme(theme == "Light" ? .light : .dark)
        .onAppear { typing = true }
        .onChange(of: ask.text) { _ in ask.textChanged() }
        // The field is off while a request runs; give it the keyboard back after.
        .onChange(of: ask.busy) { busy in if !busy { DispatchQueue.main.async { typing = true } } }
        .onExitCommand { ask.dismiss() }
    }
    @ViewBuilder var result: some View {
        if let reason = ask.unavailable {
            Label(reason, systemImage: "exclamationmark.triangle").font(.system(size: 13))
        } else {
            switch ask.phase {
            case .working(let message):
                Label(message, systemImage: "hourglass").font(.system(size: 14))
            case .idle, .thinking:
                VStack(alignment: .leading, spacing: 6) {
                    Text(ask.phase == .thinking ? "Thinking on this Mac…" : "Try")
                        .font(.system(size: 11)).foregroundColor(.secondary)
                    ForEach(askExamples, id: \.self) { example in
                        Button {
                            ask.text = example
                            ask.submit()
                        } label: {
                            Text(example).font(.system(size: 13))
                        }
                        .buttonStyle(.plain).disabled(ask.busy)
                    }
                }
            case .done(let message):
                Label(message, systemImage: "checkmark.circle.fill").foregroundColor(.green).font(.system(size: 14))
            case .info(let message):
                Label(message, systemImage: "info.circle").font(.system(size: 14))
            }
        }
    }
}
