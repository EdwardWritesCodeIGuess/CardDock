import SwiftUI
import CardDockCore

// MARK: Test

struct TestView: View {
    let deck: Deck
    var report: ((correct: Int, total: Int)) -> Void
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("answerWith") private var answerWith = Side.definition.rawValue
    @State private var count = 10
    @State private var kinds: Set<TestKind> = [.trueFalse, .multipleChoice, .written, .matching]
    @State private var questions: [TestQuestion] = []
    @State private var responses: [Int: TestResponse] = [:]
    @State private var graded = false
    @State private var confirmUnanswered = false

    private var live: Deck { store.deck(deck.id) ?? deck }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if questions.isEmpty { setup } else {
                        if graded { results.id("top") } else { Text("\(live.title) · practice test").font(.system(size: 22, weight: .semibold, design: .rounded)).id("top") }
                        ForEach(questions) { q in QuestionCard(number: q.id + 1, count: questions.count, question: q, response: binding(q.id), graded: graded) }
                        if !graded {
                            HStack {
                                Spacer()
                                Button("Submit test") {
                                    if unanswered > 0 { confirmUnanswered = true } else { grade(proxy) }
                                }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.return, modifiers: .command)
                            }
                        }
                    }
                }.padding(28).frame(maxWidth: 820)
            }
            .confirmationDialog("\(unanswered) \(unanswered == 1 ? "question is" : "questions are") unanswered", isPresented: $confirmUnanswered, titleVisibility: .visible) {
                Button("Submit anyway") { grade(proxy) }
                Button("Keep working", role: .cancel) {}
            }
        }
        .onAppear { count = min(20, max(1, live.cards.count)) }
    }

    private var setup: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 16) {
                Text("Set up a practice test").font(.system(size: 22, weight: .semibold, design: .rounded))
                Stepper(value: $count, in: 1...max(1, live.cards.count)) {
                    Text("Questions: \(count) of \(live.cards.count) cards")
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Question types")
                    HStack(spacing: 8) {
                        ForEach(TestKind.allCases) { kind in
                            Chip(title: kind.title, symbol: kinds.contains(kind) ? "checkmark" : nil, selected: kinds.contains(kind), tint: nil) {
                                if kinds.contains(kind) { if kinds.count > 1 { kinds.remove(kind) } } else { kinds.insert(kind) }
                            }
                        }
                    }
                }
                HStack(spacing: 8) {
                    Text("Answer with").font(.subheadline)
                    ForEach(Side.allCases) { side in Chip(title: side.title, symbol: nil, selected: answerWith == side.rawValue, tint: nil) { answerWith = side.rawValue } }
                }
                if Set(live.cards.map(\.definition)).count < 2 { Hint("This deck needs at least two different cards for anything but written questions.") }
                Button("Create test") { build() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
            }
        }
    }

    private var results: some View {
        let score = TestBuilder.score(questions, responses)
        return DockCard {
            HStack(spacing: 24) {
                ZStack {
                    Circle().stroke(DockStyle.line, lineWidth: 10)
                    Circle().trim(from: 0, to: CGFloat(score.percent) / 100).stroke(score.percent >= 80 ? DockStyle.good : score.percent >= 60 ? DockStyle.warning : DockStyle.danger, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text("\(score.percent)%").font(.system(size: 24, weight: .bold, design: .rounded))
                }.frame(width: 96, height: 96)
                VStack(alignment: .leading, spacing: 8) {
                    Text(score.percent >= 90 ? "Excellent" : score.percent >= 70 ? "Good work" : "Keep practicing").font(.system(size: 22, weight: .semibold, design: .rounded))
                    Text("\(score.earned) of \(score.possible) correct. Wrong answers are marked below with the right one.").foregroundStyle(DockStyle.muted)
                    HStack {
                        Button("New test") { questions = []; responses = [:]; graded = false }.buttonStyle(PrimaryButtonStyle())
                        Button("Learn the misses") { app.mode = .learn }.buttonStyle(SecondaryButtonStyle()).disabled(score.earned == score.possible)
                    }
                }
            }
        }
    }

    private var unanswered: Int {
        questions.filter { q in
            let r = responses[q.id] ?? TestResponse()
            switch q.kind {
            case .trueFalse: return r.truth == nil
            case .multipleChoice: return r.choice == nil
            case .written: return r.text.trimmed.isEmpty
            case .matching: return r.matches.count < q.pairs.count
            }
        }.count
    }

    private func binding(_ id: Int) -> Binding<TestResponse> {
        Binding(get: { responses[id] ?? TestResponse() }, set: { responses[id] = $0; if graded { regrade() } })
    }

    private func build() {
        questions = TestBuilder.build(live.cards, count: count, kinds: kinds, answerWith: Side(rawValue: answerWith) ?? .definition)
        responses = [:]; graded = false
    }

    private func grade(_ proxy: ScrollViewProxy) {
        graded = true
        for q in questions {
            let r = responses[q.id] ?? TestResponse()
            if q.kind == .matching {
                for (index, pair) in q.pairs.enumerated() {
                    let right = r.matches[index].map { q.options.indices.contains($0) && q.options[$0] == pair.answer } == true
                    store.record(deck.id, pair.cardID, correct: right, written: false)
                }
            } else if let card = q.cardID {
                store.record(deck.id, card, correct: TestBuilder.earned(q, r) > 0, written: q.kind == .written)
            }
        }
        regrade()
        withAnimation { proxy.scrollTo("top", anchor: .top) }
    }

    private func regrade() {
        let score = TestBuilder.score(questions, responses)
        report((score.earned, score.possible))
    }
}

struct QuestionCard: View {
    let number: Int
    let count: Int
    let question: TestQuestion
    @Binding var response: TestResponse
    let graded: Bool

    private var right: Bool { TestBuilder.earned(question, response) == question.points }

    var body: some View {
        DockCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    SectionLabel("\(question.kind.title) · \(number) of \(count)")
                    Spacer()
                    if graded {
                        Label(right ? "Correct" : question.kind == .matching ? "\(TestBuilder.earned(question, response)) of \(question.points)" : "Incorrect",
                              systemImage: right ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.caption.weight(.semibold)).foregroundStyle(right ? DockStyle.good : DockStyle.danger)
                    }
                }
                switch question.kind {
                case .trueFalse: trueFalse
                case .multipleChoice: multipleChoice
                case .written: written
                case .matching: matching
                }
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(graded ? (right ? DockStyle.good : DockStyle.danger).opacity(0.5) : .clear, lineWidth: 1.5))
    }

    private var trueFalse: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                Text(question.prompt).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, alignment: .leading)
                Divider()
                Text(question.shown).font(.system(size: 17)).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                ForEach([true, false], id: \.self) { value in
                    option(value ? "True" : "False", selected: response.truth == value, correct: graded && value == question.shownIsTrue) { response.truth = value }
                }
            }
            if graded && !right && !question.shownIsTrue { Text("The answer is: \(question.answer)").font(.subheadline.weight(.semibold)) }
        }
    }

    private var multipleChoice: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(question.prompt).font(.system(size: 17, weight: .semibold))
            ForEach(Array(question.options.enumerated()), id: \.offset) { index, text in
                option(text, selected: response.choice == index, correct: graded && text == question.answer) { response.choice = index }
            }
        }
    }

    private var written: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(question.prompt).font(.system(size: 17, weight: .semibold))
            TextField("Your answer", text: $response.text).textFieldStyle(.roundedBorder).disabled(graded)
            if graded {
                let grade = AnswerGrader.grade(response.text, expected: question.answer)
                if case .close(let note) = grade { Text(note).font(.subheadline).foregroundStyle(DockStyle.muted) }
                if !right {
                    HStack {
                        Text("Answer: \(question.answer)").font(.subheadline.weight(.semibold))
                        Spacer()
                        if !response.text.trimmed.isEmpty { Button("I was right") { response.overruled = true }.buttonStyle(SecondaryButtonStyle()) }
                    }
                }
            }
        }
    }

    private var matching: some View {
        VStack(alignment: .leading, spacing: 10) {
            Hint("Pick the matching answer for each item.")
            ForEach(Array(question.pairs.enumerated()), id: \.offset) { index, pair in
                HStack(alignment: .top, spacing: 12) {
                    Text(pair.prompt).font(.system(size: 15, weight: .semibold)).frame(width: 220, alignment: .leading)
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("", selection: Binding(get: { response.matches[index] ?? -1 }, set: { response.matches[index] = $0 == -1 ? nil : $0 })) {
                            Text("Choose…").tag(-1)
                            ForEach(Array(question.options.enumerated()), id: \.offset) { optionIndex, text in Text(text).tag(optionIndex) }
                        }.labelsHidden().disabled(graded)
                        if graded, response.matches[index].map({ question.options[$0] }) != pair.answer {
                            Text("Answer: \(pair.answer)").font(.caption.weight(.semibold)).foregroundStyle(DockStyle.danger)
                        }
                    }
                }
            }
        }
    }

    private func option(_ text: String, selected: Bool, correct: Bool, action: @escaping () -> Void) -> some View {
        let wrongPick = graded && selected && !correct
        return Button(action: action) {
            HStack {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle").foregroundStyle(selected ? DockStyle.accent : DockStyle.muted)
                Text(text).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                if correct { Image(systemName: "checkmark").foregroundStyle(DockStyle.good) }
                if wrongPick { Image(systemName: "xmark").foregroundStyle(DockStyle.danger) }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? DockStyle.soft : DockStyle.paper, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(correct ? DockStyle.good : wrongPick ? DockStyle.danger : DockStyle.line, lineWidth: correct || wrongPick ? 2 : 1))
        }.buttonStyle(ResponsiveButtonStyle(radius: 10)).disabled(graded)
    }
}

// MARK: Match

struct MatchView: View {
    let deck: Deck
    var report: ((correct: Int, total: Int)) -> Void
    @EnvironmentObject private var store: DeckStore
    @State private var game: MatchGame?
    @State private var started: Date?
    @State private var finishedTime: Double?
    @State private var record = false
    @State private var shaking: Set<Int> = []
    @State private var missFlash: Set<Int> = []

    private var live: Deck { store.deck(deck.id) ?? deck }

    var body: some View {
        VStack(spacing: 18) {
            if let game, let started, finishedTime == nil {
                HStack {
                    TimelineView(.periodic(from: started, by: 0.1)) { context in
                        Text(String(format: "%.1f s", context.date.timeIntervalSince(started) + game.penalty))
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit())
                    }
                    if game.penalty > 0 { Text("includes +\(Int(game.penalty)) s for misses").font(.caption).foregroundStyle(DockStyle.danger) }
                    Spacer()
                    Text("\(game.tiles.filter(\.matched).count / 2) of \(game.pairCount) pairs").foregroundStyle(DockStyle.muted)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                    ForEach(game.tiles) { tile in tileView(tile, selected: game.selected == tile.id) }
                }
            } else if let finishedTime {
                DockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(record ? "New best time!" : "Done!").font(.system(size: 26, weight: .semibold, design: .rounded))
                        Text(String(format: "%.1f seconds", finishedTime)).font(.system(size: 40, weight: .bold, design: .rounded)).foregroundStyle(DockStyle.accent)
                        if let best = live.bestMatchTime { Text(String(format: "Your best: %.1f s", best)).foregroundStyle(DockStyle.muted) }
                        Button("Play again") { start() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    }
                }.frame(maxWidth: 520)
            } else {
                DockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Match").font(.system(size: 26, weight: .semibold, design: .rounded))
                        Text("Click a term, then its definition. Pairs disappear when they match. A wrong pair adds a second to your time.").foregroundStyle(DockStyle.muted)
                        if let best = live.bestMatchTime { Text(String(format: "Best time: %.1f s", best)).font(.headline) }
                        Button("Start game") { start() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    }
                }.frame(maxWidth: 520)
            }
            Spacer(minLength: 0)
        }
        .padding(28).frame(maxWidth: 980)
    }

    private func tileView(_ tile: MatchTile, selected: Bool) -> some View {
        Button { tap(tile.id) } label: {
            Text(tile.text).font(.system(size: tile.text.count > 60 ? 12 : 15, weight: tile.side == .term ? .semibold : .regular))
                .multilineTextAlignment(.center).padding(12)
                .frame(maxWidth: .infinity, minHeight: 110)
                .background(missFlash.contains(tile.id) ? DockStyle.danger.opacity(0.18) : selected ? DockStyle.soft : DockStyle.card, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(missFlash.contains(tile.id) ? DockStyle.danger : selected ? DockStyle.accent : DockStyle.line, lineWidth: selected ? 2 : 1))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 14))
        .opacity(tile.matched ? 0 : 1).scaleEffect(tile.matched ? 0.85 : 1)
        .offset(x: shaking.contains(tile.id) ? 6 : 0)
        .animation(.easeOut(duration: 0.25), value: tile.matched)
        .disabled(tile.matched)
    }

    private func start() {
        game = MatchGame(cards: live.cards)
        started = Date(); finishedTime = nil; record = false
    }

    private func tap(_ id: Int) {
        guard var current = game else { return }
        let previous = current.selected
        let outcome = current.tap(id)
        game = current
        if outcome == .missed, let previous {
            let pair: Set<Int> = [previous, id]
            missFlash = pair
            withAnimation(.default.repeatCount(3, autoreverses: true).speed(4)) { shaking = pair }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { shaking = []; missFlash = [] }
        }
        if current.isFinished, let started {
            let time = Date().timeIntervalSince(started) + current.penalty
            finishedTime = time
            record = store.matchFinished(deck.id, time: time)
            report((current.pairCount, current.pairCount + current.misses))
        }
    }
}
