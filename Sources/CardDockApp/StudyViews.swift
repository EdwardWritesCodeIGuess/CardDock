import SwiftUI
import AVFoundation
import NaturalLanguage
import CardDockCore

/// Reads cards aloud in the language they are written in.
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synthesizer = AVSpeechSynthesizer()

    /// Speaks `text` in `language` (a code such as "es"), or in the language it seems to be written in.
    /// Set while drawing screenshots, so checking the UI doesn't talk.
    nonisolated(unsafe) static var muted = false

    func say(_ text: String, language: String? = nil, slow: Bool = false) {
        guard !Self.muted else { return }
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        if slow { utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.55 }
        if let code = language ?? Self.language(of: [text]), let voice = AVSpeechSynthesisVoice(language: code) { utterance.voice = voice }
        synthesizer.speak(utterance)
    }

    func stop() { synthesizer.stopSpeaking(at: .immediate) }

    /// The language a set of texts is written in. One short word is easy to misjudge, so modes that
    /// read a whole side of a deck aloud ask once for all of it.
    static func language(of texts: [String]) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(texts.prefix(60).joined(separator: "\n"))
        return recognizer.dominantLanguage?.rawValue
    }
}

/// Wraps a study mode with a header, and records the visit in your history when you leave.
struct StudyHost: View {
    let deck: Deck
    let mode: StudyMode
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @State private var started = Date()
    @State private var score = (correct: 0, total: 0)
    @AppStorage(TrenchcoatGuy.settingKey) private var trenchcoat = false
    @State private var cue: TrenchcoatGuy.Event?

    private var showsGuy: Bool { (trenchcoat || TrenchcoatGuy.preview != nil) && [.flashcards, .learn, .spell].contains(mode) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { app.mode = nil } label: { Label(deck.title, systemImage: "chevron.left").lineLimit(1) }
                    .buttonStyle(.plain).foregroundStyle(DockStyle.accent).keyboardShortcut(.cancelAction).help("Back to the deck (Esc)")
                Spacer()
                // Six modes don't fit with names in a narrow window, so fall back to icons.
                ViewThatFits(in: .horizontal) {
                    modeChips(named: true)
                    modeChips(named: false)
                }
            }.padding(.horizontal, 24).padding(.vertical, 14)
            Divider()
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 0) {
                    Group {
                        switch mode {
                        case .flashcards: FlashcardsView(deck: deck) { score = $0 }
                        case .learn: LearnView(deck: deck) { score = $0 }
                        case .test: TestView(deck: deck) { score = $0 }
                        case .match: MatchView(deck: deck) { score = $0 }
                        case .spell: SpellView(deck: deck) { score = $0 }
                        case .drop: DropView(deck: deck) { score = $0 }
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if showsGuy {
                        TrenchcoatGuy(event: cue)
                            .frame(width: min(200, max(110, 115 + (geo.size.width - 670) * 0.29)), height: max(0, min(geo.size.height - 16, 420)))
                            .padding(.trailing, 12).padding(.bottom, 12)
                            .transition(.move(edge: .trailing).combined(with: .opacity))
                    }
                }
            }
            .environment(\.flasher, FlasherCue { kind in cue = TrenchcoatGuy.Event(kind: kind) })
        }
        .onAppear {
            if let preview = TrenchcoatGuy.preview, let kind = preview.kind { cue = TrenchcoatGuy.Event(kind: kind) }
        }
        .onDisappear {
            Speaker.shared.stop()
            let seconds = Int(Date().timeIntervalSince(started))
            if seconds >= 10 || score.total > 0 { store.finish(deck.id, mode: mode, seconds: seconds, correct: score.correct, total: score.total) }
        }
    }
}

extension StudyHost {
    private func modeChips(named: Bool) -> some View {
        HStack(spacing: 6) {
            ForEach(StudyMode.allCases) { other in
                Chip(title: named ? other.title : "", symbol: other.symbol, selected: other == mode, tint: nil) { app.mode = other }
                    .disabled(deck.cards.count < other.minimumCards)
                    .help(other.title)
            }
        }.fixedSize()
    }
}

// MARK: Flashcards

struct FlashcardsView: View {
    let deck: Deck
    var report: ((correct: Int, total: Int)) -> Void
    @EnvironmentObject private var store: DeckStore
    @AppStorage("answerWith") private var answerWith = Side.definition.rawValue
    @State private var order: [UUID] = []
    @State private var index = 0
    @State private var flipped = false
    @State private var shuffled = false
    @State private var starredOnly = false
    @State private var sorting = true
    @State private var known: Set<UUID> = []
    @State private var learning: Set<UUID> = []
    @State private var finished = false
    @FocusState private var focused: Bool
    @Environment(\.flasher) private var flasher

    private var front: Side { (Side(rawValue: answerWith) ?? .definition).other }
    private var live: Deck { store.deck(deck.id) ?? deck }
    private var card: Card? { order.indices.contains(index) ? live.cards.first { $0.id == order[index] } : nil }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 8) {
                Toggle(isOn: $sorting) { Label("Sort into Know / Still learning", systemImage: "tray.2") }.toggleStyle(.button)
                Toggle(isOn: Binding(get: { shuffled }, set: { shuffled = $0; restart() })) { Label("Shuffle", systemImage: "shuffle") }.toggleStyle(.button)
                Toggle(isOn: Binding(get: { starredOnly }, set: { starredOnly = $0; restart() })) { Label("Starred", systemImage: "star") }.toggleStyle(.button)
                    .disabled(!live.cards.contains(where: \.starred))
                Menu("Front: \(front.title)") {
                    ForEach(Side.allCases) { side in Button(side.title) { answerWith = side.other.rawValue; flipped = false } }
                }.fixedSize()
                Spacer()
                Text(order.isEmpty ? "" : "\(min(index + 1, order.count)) / \(order.count)").font(.subheadline.monospacedDigit()).foregroundStyle(DockStyle.muted)
            }.controlSize(.small)

            if finished { summary } else if let card { cardView(card); controls } else {
                Hint("No cards to show. Turn off Starred, or add cards to this deck.")
            }
            Spacer(minLength: 0)
            if !finished { Text(sorting ? "Space flips · → know it · ← still learning · S stars" : "Space flips · ← → move · S stars").font(.caption).foregroundStyle(DockStyle.muted) }
        }
        .padding(28).frame(maxWidth: 900)
        .focusable().focused($focused).focusEffectDisabled()
        .onKeyPress(.space) { flip(); return .handled }
        .onKeyPress(.upArrow) { flip(); return .handled }
        .onKeyPress(.downArrow) { flip(); return .handled }
        .onKeyPress(.rightArrow) { sorting ? sort(true) : step(1); return .handled }
        .onKeyPress(.leftArrow) { sorting ? sort(false) : step(-1); return .handled }
        .onKeyPress(characters: CharacterSet(charactersIn: "sS")) { _ in if let card { store.toggleStar(deck.id, card.id) }; return .handled }
        .onAppear { restart(); focused = true }
    }

    private func cardView(_ card: Card) -> some View {
        ZStack {
            face(card.text(front), side: front, card: card).opacity(flipped ? 0 : 1)
            face(card.text(front.other), side: front.other, card: card).opacity(flipped ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .rotation3DEffect(.degrees(flipped ? 180 : 0), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
        .animation(.spring(response: 0.45, dampingFraction: 0.82), value: flipped)
        .onTapGesture { flip() }
        .frame(maxWidth: .infinity, minHeight: 320, maxHeight: 420)
        .id(card.id)
    }

    private func face(_ text: String, side: Side, card: Card) -> some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 22).fill(DockStyle.card)
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(DockStyle.line, lineWidth: 1))
                .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
            GeometryReader { geo in
                ScrollView {
                    Text(text).font(.system(size: text.count > 120 ? 20 : text.count > 40 ? 26 : 34, weight: side == .term ? .semibold : .regular, design: .rounded))
                        .multilineTextAlignment(.center).padding(40)
                        .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }.scrollBounceBehavior(.basedOnSize)
            }
            HStack(spacing: 4) {
                Text(side.title.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.2).foregroundStyle(DockStyle.muted)
                Spacer()
                Button { Speaker.shared.say(text) } label: { Image(systemName: "speaker.wave.2") }.buttonStyle(ResponsiveButtonStyle(radius: 6)).help("Read aloud")
                Button { store.toggleStar(deck.id, card.id) } label: { Image(systemName: card.starred ? "star.fill" : "star") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(card.starred ? DockStyle.warning : DockStyle.muted).help("Star (S)")
            }.padding(16).foregroundStyle(DockStyle.muted)
        }
    }

    @ViewBuilder private var controls: some View {
        if sorting {
            HStack(spacing: 14) {
                Button { sort(false) } label: { Label("Still learning · \(learning.count)", systemImage: "arrow.uturn.left") .frame(minWidth: 180) }
                    .buttonStyle(SecondaryButtonStyle())
                Button { sort(true) } label: { Label("Know it · \(known.count)", systemImage: "checkmark").frame(minWidth: 180) }
                    .buttonStyle(PrimaryButtonStyle())
            }
        } else {
            HStack(spacing: 14) {
                Button { step(-1) } label: { Image(systemName: "arrow.left").frame(width: 60) }.buttonStyle(SecondaryButtonStyle()).disabled(index == 0)
                Button { flip() } label: { Text("Flip").frame(width: 80) }.buttonStyle(PrimaryButtonStyle(light: true))
                Button { step(1) } label: { Image(systemName: "arrow.right").frame(width: 60) }.buttonStyle(SecondaryButtonStyle())
            }
        }
    }

    private var summary: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 14) {
                Text(sorting ? (learning.isEmpty ? "You know all \(known.count)!" : "Nice work. Keep going.") : "That's every card.").font(.system(size: 24, weight: .semibold, design: .rounded))
                if sorting {
                    HStack(spacing: 24) {
                        Stat(value: known.count, label: "Know it", color: DockStyle.good)
                        Stat(value: learning.count, label: "Still learning", color: DockStyle.color(.learning))
                    }
                }
                HStack {
                    if sorting && !learning.isEmpty {
                        Button("Study the \(learning.count) again") { order = order.filter { learning.contains($0) }; reset() }.buttonStyle(PrimaryButtonStyle())
                    }
                    Button("Start over") { restart() }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }.frame(maxWidth: 560)
    }

    private func flip() {
        guard !finished else { return }
        flipped.toggle()
        if flipped { flasher(.flash) }
    }
    private func step(_ delta: Int) {
        guard !order.isEmpty else { return }
        let next = index + delta
        if next >= order.count { finished = true; return }
        index = max(0, next); flipped = false
    }
    private func sort(_ know: Bool) {
        guard !finished, let card else { return }
        if know { known.insert(card.id); learning.remove(card.id) } else { learning.insert(card.id); known.remove(card.id) }
        store.record(deck.id, card.id, correct: know, written: false)
        flasher(know ? .right : .wrong)
        report((known.count, known.count + learning.count))
        step(1)
    }
    private func reset() { index = 0; flipped = false; finished = false; known = []; learning = [] }
    private func restart() {
        var ids = live.cards.filter { !starredOnly || $0.starred }.map(\.id)
        if shuffled { ids.shuffle() }
        order = ids; reset()
    }
}

struct Stat: View {
    var value: Int
    var label: String
    var color: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(color)
            Text(label).font(.caption).foregroundStyle(DockStyle.muted)
        }
    }
}

// MARK: Learn

struct LearnView: View {
    let deck: Deck
    var report: ((correct: Int, total: Int)) -> Void
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("answerWith") private var answerWith = Side.definition.rawValue
    @AppStorage("speakTerms") private var speakTerms = false
    @AppStorage(StudyCoach.settingKey) private var coachAI = true
    @State private var scope: Scope = .due
    @State private var session = LearnSession(cards: [])
    @State private var question: LearnQuestion?
    @State private var redeal: Redeal?
    @State private var typed = ""
    @State private var feedback: Feedback?
    @State private var asked = 0
    @State private var right = 0
    /// Multiple-choice answers ruled out, by shift-click or by a hint.
    @State private var ruledOut: Set<Int> = []
    @State private var hints: [ShownHint] = []
    @State private var hintStep = 0
    @State private var hintLoading = false
    @State private var explaining = false
    /// Changes with every question so a slow AI reply for an old one is dropped.
    @State private var turn = UUID()
    @FocusState private var typing: Bool
    @Environment(\.flasher) private var flasher

    enum Scope: String, CaseIterable, Identifiable {
        case today, due, all, starred
        var id: String { rawValue }
        var title: String {
            switch self {
            case .today: return "Today's cards"
            case .due: return "Not mastered"
            case .all: return "All cards"
            case .starred: return "Starred"
            }
        }
    }
    struct Feedback {
        var correct: Bool
        var note: String?
        var chosen: Int?
        var typed: String?
        /// A certain, built-in reason the answer was wrong.
        var why: String?
        /// Apple Intelligence's explanation, when it has one.
        var coach: String?
        var hinted = false
    }
    struct ShownHint: Equatable { var text: String; var fromAI: Bool }
    enum HintStep { case ai, text(String), ruleOut }

    private var live: Deck { store.deck(deck.id) ?? deck }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                Menu("Cards: \(scope.title)") {
                    ForEach(Scope.allCases) { option in
                        if option != .today || !cards(.today).isEmpty { Button(option.title) { scope = option; begin() }.disabled(cards(option).isEmpty) }
                    }
                }.fixedSize()
                Menu("Answer with: \(Side(rawValue: answerWith)?.title ?? "Definition")") {
                    ForEach(Side.allCases) { side in Button(side.title) { answerWith = side.rawValue; begin() } }
                }.fixedSize()
                Spacer()
                if session.total > 0 && !session.isFinished { Text("Round \(session.roundNumber)").font(.subheadline).foregroundStyle(DockStyle.muted) }
            }.controlSize(.small)
            ProgressBar(done: session.done, halfway: session.halfway, total: session.total)

            ScrollView {
                Group {
                    if session.total == 0 {
                        Hint("No cards in this selection.")
                    } else if session.isFinished && question == nil {
                        finishedView
                    } else if session.roundOver && question == nil {
                        roundSummary
                    } else if let question {
                        questionView(question)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8)
            }.scrollBounceBehavior(.basedOnSize)
        }
        .padding(28).frame(maxWidth: 820)
        .onAppear {
            if app.learnToday && !cards(.today).isEmpty { scope = .today }
            else { scope = deck.dueCards().isEmpty ? .all : .due }
            app.learnToday = false
            begin()
            if app.previewPlay { preview() }
        }
    }

    /// Sample mode only: show hints and a ruled-out answer, or a wrong answer and why.
    private func preview() {
        app.previewPlay = false
        guard let q = question, case .choice(let options) = q.format else { return }
        if app.previewVariant == "hint" {
            redeal = .missedEarlier
            takeHint(q); takeHint(q)
            if let mine = options.indices.last(where: { options[$0] != q.answer && !ruledOut.contains($0) }) { ruledOut.insert(mine) }
        } else if let wrong = options.firstIndex(where: { $0 != q.answer }) { choose(q, wrong, options) }
    }

    private func cards(_ scope: Scope) -> [Card] {
        let all = live.cards
        switch scope {
        case .today: return live.todaysCards()
        case .due: return all.filter { $0.progress.mastery < .mastered || $0.progress.isDue() }
        case .all: return all
        case .starred: return all.filter(\.starred)
        }
    }

    private func begin() {
        session = LearnSession(cards: cards(scope), answerWith: Side(rawValue: answerWith) ?? .definition)
        session.startRound()
        show(session.current())
    }

    /// Puts up the next question with a clean slate: no hints, nothing ruled out.
    private func show(_ next: LearnQuestion?) {
        feedback = nil; typed = ""; ruledOut = []; hints = []; hintStep = 0; hintLoading = false; explaining = false
        turn = UUID()
        question = next
        redeal = next.flatMap { session.redeal(for: $0.cardID) }
        if next != nil { speak() }
    }

    private func questionView(_ q: LearnQuestion) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if let redeal { RedealBanner(redeal: redeal).transition(.move(edge: .top).combined(with: .opacity)) }
            DockCard(padding: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        SectionLabel(q.isWritten ? "Type the \(session.answerWith.rawValue)" : "Choose the \(session.answerWith.rawValue)")
                        Spacer()
                        hintButton(q)
                        Button { Speaker.shared.say(q.prompt) } label: { Image(systemName: "speaker.wave.2") }.buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(DockStyle.muted)
                            .help("Read aloud")
                    }
                    Text(q.prompt).font(.system(size: q.prompt.count > 80 ? 20 : 26, weight: .semibold, design: .rounded)).textSelection(.enabled)
                    if !hints.isEmpty || hintLoading { hintList }
                }
            }
            switch q.format {
            case .choice(let options): choices(q, options)
            case .written: written(q)
            }
            if let feedback, !feedback.correct || q.isWritten || feedback.hinted { feedbackView(q, feedback) }
        }
        .animation(.easeOut(duration: 0.2), value: hints)
        .animation(.easeOut(duration: 0.2), value: redeal)
    }

    // MARK: Hints

    /// What each press of Hint gives, weakest first. Apple Intelligence's clue comes first when this
    /// Mac has it; multiple choice then rules out wrong answers until two are left.
    private func hintSteps(_ q: LearnQuestion) -> [HintStep] {
        let builtIn = Coach.builtInHints(for: q.answer)
        let ai = coachAI && StudyCoach.ready
        switch q.format {
        case .choice(let options):
            let first: [HintStep] = ai ? [.ai] : builtIn.prefix(1).map { .text($0) }
            return first + Array(repeating: .ruleOut, count: max(0, options.count - 2))
        case .written:
            return ai ? [.ai] + builtIn.dropFirst().map { .text($0) } : builtIn.map { .text($0) }
        }
    }

    private func hintButton(_ q: LearnQuestion) -> some View {
        let steps = hintSteps(q)
        let left = steps.count - hintStep
        return Button { takeHint(q) } label: {
            Label(hintStep == 0 ? "Hint" : "Another hint", systemImage: "lightbulb")
                .font(.caption.weight(.semibold)).padding(.horizontal, 8).padding(.vertical, 4)
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(DockStyle.accent)
        .disabled(feedback != nil || hintLoading || left <= 0)
        .keyboardShortcut("h", modifiers: [.command, .shift])
        .help(left <= 0 ? "No more hints for this card" : "A clue that doesn't give the answer away (⇧⌘H). \(left) left.")
    }

    private var hintList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider().padding(.vertical, 2)
            ForEach(Array(hints.enumerated()), id: \.offset) { _, hint in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: hint.fromAI ? "sparkles" : "lightbulb.fill").font(.caption).foregroundStyle(DockStyle.warning)
                    Text(hint.text).font(hint.text.contains("_") ? .system(size: 15, design: .monospaced) : .system(size: 14))
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            if hintLoading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Thinking of a hint…").font(.caption).foregroundStyle(DockStyle.muted) }
            }
        }
    }

    private func takeHint(_ q: LearnQuestion) {
        guard feedback == nil, !hintLoading, question == q else { return }
        let steps = hintSteps(q)
        guard steps.indices.contains(hintStep) else { return }
        let step = steps[hintStep]
        hintStep += 1
        switch step {
        case .text(let text): hints.append(ShownHint(text: text, fromAI: false))
        case .ruleOut:
            guard case .choice(let options) = q.format,
                  let index = Coach.ruleOutOrder(options: options, answer: q.answer).first(where: { !ruledOut.contains($0) }) else { return }
            ruledOut.insert(index)
            let shown = options[index].count > 70 ? String(options[index].prefix(69)) + "…" : options[index]
            hints.append(ShownHint(text: "It isn't “\(shown)”.", fromAI: false))
        case .ai:
            hintLoading = true
            let current = turn
            let previous = hints.map(\.text)
            Task {
                let text = await StudyCoach.hint(q, answerWith: session.answerWith, deck: live, previous: previous)
                guard current == turn else { return }
                hintLoading = false
                if let text { hints.append(ShownHint(text: text, fromAI: true)) }
                else if let fallback = Coach.builtInHints(for: q.answer).first { hints.append(ShownHint(text: fallback, fromAI: false)) }
            }
        }
    }

    // MARK: Answers

    private func choices(_ q: LearnQuestion, _ options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    choiceButton(q, options, index: index, option: option)
                }
            }
            if feedback == nil {
                Text("Shift-click an answer to rule it out. Shift-click it again to bring it back.").font(.caption).foregroundStyle(DockStyle.muted)
            }
        }
    }

    private func choiceButton(_ q: LearnQuestion, _ options: [String], index: Int, option: String) -> some View {
        let isAnswer = option == q.answer
        let out = ruledOut.contains(index)
        let state: OptionState = feedback == nil ? (out ? .dim : .idle) : isAnswer ? .right : feedback?.chosen == index ? .wrong : .dim
        return Button { choose(q, index, options) } label: {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Text("\(index + 1)").font(.caption.monospacedDigit().weight(.bold)).foregroundStyle(DockStyle.muted).opacity(out && feedback == nil ? 0 : 1)
                    if out && feedback == nil { Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(DockStyle.danger) }
                }
                .frame(width: 22, height: 22).background(DockStyle.paper, in: Circle())
                Text(option).font(.system(size: 14)).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    .strikethrough(out && feedback == nil, color: DockStyle.danger.opacity(0.8))
                if state == .right { Image(systemName: "checkmark.circle.fill").foregroundStyle(DockStyle.good) }
                if state == .wrong { Image(systemName: "xmark.circle.fill").foregroundStyle(DockStyle.danger) }
            }
            .padding(14).frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(state.color, style: StrokeStyle(lineWidth: state == .idle || state == .dim ? 1 : 2, dash: out && feedback == nil ? [5, 4] : []))
            )
            .opacity(state == .dim ? (out ? 0.45 : 0.55) : 1)
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 12)).disabled(feedback != nil)
        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
        .help(out ? "Ruled out. Shift-click to bring it back." : "Click to answer. Shift-click to rule it out.")
        .contextMenu {
            Button(out ? "Bring Back" : "Rule Out") { toggleRuledOut(index) }.disabled(feedback != nil)
        }
    }

    private func toggleRuledOut(_ index: Int) {
        guard feedback == nil else { return }
        if ruledOut.contains(index) { ruledOut.remove(index) } else { ruledOut.insert(index) }
    }

    private func written(_ q: LearnQuestion) -> some View {
        HStack(spacing: 10) {
            TextField("Type the answer", text: $typed)
                .textFieldStyle(.plain).font(.system(size: 17)).padding(12)
                .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.accent.opacity(0.6), lineWidth: 1.5))
                .focused($typing).disabled(feedback != nil)
                .onSubmit { if feedback == nil { submit(q) } }
                .onAppear { typing = true }
            if feedback == nil {
                Button("Don't know") { typed = ""; submit(q) }.buttonStyle(SecondaryButtonStyle())
                Button("Check") { submit(q) }.buttonStyle(PrimaryButtonStyle()).disabled(typed.trimmed.isEmpty)
            }
        }
    }

    private func feedbackView(_ q: LearnQuestion, _ f: Feedback) -> some View {
        DockCard(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Label(f.correct ? (f.note == nil ? "Correct" : "Correct, nearly exact") : "Not quite", systemImage: f.correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.headline).foregroundStyle(f.correct ? DockStyle.good : DockStyle.danger)
                if let note = f.note { Text(note).font(.subheadline) }
                if f.correct && f.hinted {
                    Text("You used a hint, so this counts as right here but won't move the card to Mastered yet.").font(.caption).foregroundStyle(DockStyle.muted)
                }
                if !f.correct {
                    if let typed = f.typed, !typed.isEmpty { Text("You wrote: \(typed)").font(.subheadline).foregroundStyle(DockStyle.muted) }
                    Text("Answer: \(q.answer)").font(.subheadline.weight(.semibold)).textSelection(.enabled)
                    explanation(f)
                }
                HStack {
                    if !f.correct && q.isWritten && !(f.typed ?? "").isEmpty {
                        Button("I was right") { overrule(q) }.buttonStyle(SecondaryButtonStyle()).help("Count it as correct")
                    }
                    Spacer()
                    Button("Continue") { advance() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    /// Why the answer was wrong: a certain built-in reason first, then Apple Intelligence's
    /// explanation. For "Don't know" there's nothing wrong to explain, so it's a way to remember it.
    @ViewBuilder private func explanation(_ f: Feedback) -> some View {
        let blank = (f.typed ?? "").isEmpty && f.chosen == nil
        if f.why != nil || f.coach != nil || explaining {
            VStack(alignment: .leading, spacing: 8) {
                Text(blank ? "HOW TO REMEMBER IT" : "WHY IT'S WRONG").font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(DockStyle.muted)
                if let why = f.why {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "arrow.triangle.branch").font(.caption).foregroundStyle(DockStyle.danger)
                        Text(why).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if let coach = f.coach {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "sparkles").font(.caption).foregroundStyle(DockStyle.warning)
                        Text(coach).font(.subheadline).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }
                } else if explaining {
                    HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Explaining…").font(.caption).foregroundStyle(DockStyle.muted) }
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(DockStyle.paper, in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private var roundSummary: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Round \(session.roundNumber) done").font(.system(size: 24, weight: .semibold, design: .rounded))
                Text("\(session.roundCorrect) of \(session.roundAsked) answers right. \(session.done) of \(session.total) cards learned.").foregroundStyle(DockStyle.muted)
                Button("Next round") { session.startRound(); show(session.current()) }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }.frame(maxWidth: 560)
    }

    private var finishedView: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 36)).foregroundStyle(DockStyle.good)
                Text("You learned all \(session.total) \(session.total == 1 ? "card" : "cards")").font(.system(size: 24, weight: .semibold, design: .rounded))
                Text("\(right) of \(asked) answers right this session.").foregroundStyle(DockStyle.muted)
                HStack {
                    Button("Take a test") { app.mode = .test }.buttonStyle(PrimaryButtonStyle())
                    Button("Play Match") { app.mode = .match }.buttonStyle(SecondaryButtonStyle()).disabled(deck.cards.count < 2)
                    Button("Learn again") { scope = .all; begin() }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }.frame(maxWidth: 560)
    }

    private func choose(_ q: LearnQuestion, _ index: Int, _ options: [String]) {
        guard feedback == nil, options.indices.contains(index) else { return }
        // Shift-click marks an answer as definitely wrong instead of choosing it.
        if NSEvent.modifierFlags.contains(.shift) { toggleRuledOut(index); return }
        guard !ruledOut.contains(index) else { NSSound.beep(); return }
        let correct = options[index] == q.answer
        let why = correct ? nil : Coach.whyWrong(given: options[index], question: q, answerWith: session.answerWith, cards: live.cards)
        resolve(q, correct: correct, feedback: Feedback(correct: correct, note: nil, chosen: index, typed: nil, why: why, hinted: !hints.isEmpty), written: false, given: options[index])
        if correct && hints.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { if feedback?.chosen == index && question == q { advance() } }
        }
    }

    private func submit(_ q: LearnQuestion) {
        let grade = AnswerGrader.grade(typed, expected: q.answer)
        var note: String?
        if case .close(let text) = grade { note = text }
        let given = typed.trimmed
        let why = grade.isRight ? nil : Coach.whyWrong(given: given, question: q, answerWith: session.answerWith, cards: live.cards)
        resolve(q, correct: grade.isRight, feedback: Feedback(correct: grade.isRight, note: note, chosen: nil, typed: given, why: why, hinted: !hints.isEmpty), written: true, given: given)
    }

    private func resolve(_ q: LearnQuestion, correct: Bool, feedback: Feedback, written: Bool, given: String) {
        self.feedback = feedback
        session.answer(q, correct: correct)
        // A typed answer only masters a card when it came from memory, without a hint.
        store.record(deck.id, q.cardID, correct: correct, written: written && hints.isEmpty)
        flasher(correct ? .right : .wrong)
        asked += 1; if correct { right += 1 }
        report((right, asked))
        if !correct { explain(q, given: given) }
    }

    /// Asks Apple Intelligence why the answer was wrong, without holding up Continue.
    private func explain(_ q: LearnQuestion, given: String) {
        guard coachAI && StudyCoach.ready else { return }
        explaining = true
        let current = turn
        let other = Coach.confusedCard(given: given, question: q, answerWith: session.answerWith, cards: live.cards)
        Task {
            let text = await StudyCoach.explain(q, given: given, confusedWith: other, answerWith: session.answerWith, deck: live)
            guard current == turn else { return }
            explaining = false
            feedback?.coach = text
        }
    }

    private func overrule(_ q: LearnQuestion) {
        session.overrule(q)
        store.record(deck.id, q.cardID, correct: true, written: hints.isEmpty)
        flasher(.right)
        right += 1; report((right, asked))
        advance()
    }

    private func advance() {
        show(session.roundOver ? nil : session.current())
    }

    private func speak() { if speakTerms, let question { Speaker.shared.say(question.prompt) } }
}

/// "Try this one again": says why Learn is showing a card you've already seen.
struct RedealBanner: View {
    var redeal: Redeal
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
            Text(text).font(.subheadline.weight(.medium))
            Spacer(minLength: 0)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 14).padding(.vertical, 9)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(color.opacity(0.35), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
    private var text: String {
        switch redeal {
        case .missedEarlier: return "Try this one again. You missed it a few cards ago."
        case .missedLastRound: return "Back from last round, where you missed it. Try it again."
        case .nowTyped: return "You picked this one out of a list. Now type it from memory."
        }
    }
    private var symbol: String {
        switch redeal {
        case .missedEarlier, .missedLastRound: return "arrow.counterclockwise.circle.fill"
        case .nowTyped: return "keyboard"
        }
    }
    private var color: Color {
        switch redeal {
        case .missedEarlier, .missedLastRound: return DockStyle.warning
        case .nowTyped: return DockStyle.accent
        }
    }
}

enum OptionState {
    case idle, right, wrong, dim
    var color: Color {
        switch self {
        case .right: return DockStyle.good
        case .wrong: return DockStyle.danger
        default: return DockStyle.line
        }
    }
}

struct ProgressBar: View {
    var done: Int
    var halfway: Int
    var total: Int
    var doneLabel = "learned"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(DockStyle.line)
                    Capsule().fill(DockStyle.color(.familiar).opacity(0.5)).frame(width: geo.size.width * CGFloat(done + halfway) / CGFloat(max(1, total)))
                    Capsule().fill(DockStyle.good).frame(width: geo.size.width * CGFloat(done) / CGFloat(max(1, total)))
                }
            }.frame(height: 8)
            HStack {
                Text("\(done) \(doneLabel)").foregroundStyle(DockStyle.good)
                if halfway > 0 { Text("· \(halfway) halfway").foregroundStyle(DockStyle.color(.familiar)) }
                Spacer()
                Text("\(total) cards").foregroundStyle(DockStyle.muted)
            }.font(.caption)
        }
        .animation(.easeOut(duration: 0.3), value: done)
    }
}
