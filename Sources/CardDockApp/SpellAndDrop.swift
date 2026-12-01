import SwiftUI
import CardDockCore

// MARK: Spell

/// Hear the answer, type it letter for letter. A miss shows where the spelling went wrong, asks you
/// to type it correctly once, and brings the card back at the end.
struct SpellView: View {
    let deck: Deck
    var report: ((correct: Int, total: Int)) -> Void
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("spellSide") private var spellSide = Side.term.rawValue
    @State private var session = SpellSession(cards: [])
    @State private var typed = ""
    @State private var result: SpellSession.Result?
    @State private var shown: Card?
    @State private var retype = ""
    @State private var shake = false
    @State private var language: String?
    @State private var right = 0
    @FocusState private var focused: Bool
    @Environment(\.flasher) private var flasher

    private var live: Deck { store.deck(deck.id) ?? deck }
    private var side: Side { Side(rawValue: spellSide) ?? .term }

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                Menu("Spell the \(side.rawValue)") {
                    ForEach(Side.allCases) { option in Button(option.title) { spellSide = option.rawValue; begin() } }
                }.fixedSize()
                Spacer()
                if session.total > 0 { Text("\(session.spelled.count) of \(session.total) spelled").font(.subheadline.monospacedDigit()).foregroundStyle(DockStyle.muted) }
            }.controlSize(.small)
            ProgressBar(done: session.spelled.count, halfway: 0, total: session.total, doneLabel: "spelled")

            if session.total == 0 {
                Hint("No cards to spell. Add cards with both a term and a definition.")
            } else if session.isFinished && result == nil {
                finished
            } else if let card = shown ?? session.current {
                prompt(card)
            }
            Spacer(minLength: 0)
        }
        .padding(28).frame(maxWidth: 820)
        .onAppear {
            begin()
            if app.previewPlay, let target = session.target {
                app.previewPlay = false
                typed = String(target.dropLast(2)) + "s"; check()
            }
        }
    }

    private func prompt(_ card: Card) -> some View {
        let target = Spelling.target(card.text(side))
        return VStack(alignment: .leading, spacing: 16) {
            DockCard(padding: 24) {
                HStack(alignment: .center, spacing: 18) {
                    Button { say(target) } label: {
                        Image(systemName: "speaker.wave.2.fill").font(.system(size: 26)).foregroundStyle(DockStyle.onAccent)
                            .frame(width: 64, height: 64).background(DockStyle.accent, in: Circle())
                    }.buttonStyle(ResponsiveButtonStyle(radius: 32)).help("Hear it again (⌘L)").keyboardShortcut("l", modifiers: .command)
                    VStack(alignment: .leading, spacing: 6) {
                        SectionLabel("Type what you hear")
                        Text(card.text(side.other)).font(.system(size: 20, weight: .medium, design: .rounded)).foregroundStyle(DockStyle.ink)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        Button { say(target, slow: true) } label: { Label("Slower", systemImage: "tortoise") }
                            .buttonStyle(.plain).font(.caption).foregroundStyle(DockStyle.accent)
                    }
                    Spacer(minLength: 0)
                }
            }
            switch result {
            case nil:
                HStack(spacing: 10) {
                    field("Type the \(side.rawValue)", text: $typed) { check() }
                    Button("Don't know") { typed = ""; check(giveUp: true) }.buttonStyle(SecondaryButtonStyle())
                    Button("Check") { check() }.buttonStyle(PrimaryButtonStyle()).disabled(typed.trimmed.isEmpty)
                }
            case .correct?:
                Label("Spelled right", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(DockStyle.good)
            case .misspelled(let marks)?:
                DockCard(padding: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(typed.trimmed.isEmpty ? "Here's how it's spelled" : "Not quite", systemImage: "xmark.circle.fill").font(.headline).foregroundStyle(DockStyle.danger)
                        spelledOut(marks)
                        if !typed.trimmed.isEmpty { Text("You wrote: \(typed.trimmed)").font(.subheadline).foregroundStyle(DockStyle.muted) }
                        HStack(spacing: 10) {
                            field("Type it correctly to continue", text: $retype) { confirm(target) }
                                .offset(x: shake ? 8 : 0)
                            Button("Skip") { advance() }.buttonStyle(SecondaryButtonStyle()).help("It comes back at the end either way")
                        }
                        Text("It comes back at the end of the list.").font(.caption).foregroundStyle(DockStyle.muted)
                    }
                }
            }
        }
    }

    private func field(_ title: String, text: Binding<String>, submit: @escaping () -> Void) -> some View {
        TextField(title, text: text)
            .textFieldStyle(.plain).font(.system(size: 20, design: .rounded)).padding(12)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.accent.opacity(0.6), lineWidth: 1.5))
            .autocorrectionDisabled()
            .focused($focused).onSubmit(submit)
            .onAppear { focused = true }
    }

    /// The answer, letter by letter: letters you got in the theme's green, ones you missed in red and
    /// underlined, and extra letters you typed struck through.
    private func spelledOut(_ marks: [Spelling.Mark]) -> some View {
        marks.reduce(Text("")) { text, mark in
            switch mark {
            case .right(let c): return text + Text(String(c)).foregroundColor(DockStyle.good)
            case .missed(let c): return text + Text(String(c)).foregroundColor(DockStyle.danger).underline()
            case .extra(let c): return text + Text(String(c)).foregroundColor(DockStyle.muted).strikethrough()
            }
        }
        .font(.system(size: 30, weight: .semibold, design: .rounded)).textSelection(.enabled)
    }

    private var finished: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "checkmark.seal.fill").font(.system(size: 36)).foregroundStyle(DockStyle.good)
                Text("You spelled all \(session.total) \(session.total == 1 ? "card" : "cards")").font(.system(size: 24, weight: .semibold, design: .rounded))
                Text("\(session.firstTry) right on the first try.").foregroundStyle(DockStyle.muted)
                if !session.missed.isEmpty {
                    SectionLabel("Worth another look")
                    ForEach(session.missed.compactMap { id in live.cards.first { $0.id == id } }) { card in
                        HStack(alignment: .firstTextBaseline) {
                            Text(Spelling.target(card.text(side))).font(.subheadline.weight(.semibold))
                            Text(card.text(side.other)).font(.subheadline).foregroundStyle(DockStyle.muted).lineLimit(1)
                        }
                    }
                }
                HStack {
                    if !session.missed.isEmpty {
                        Button("Spell the \(session.missed.count) again") { begin(only: Set(session.missed)) }.buttonStyle(PrimaryButtonStyle())
                    }
                    Button("Spell everything again") { begin() }.buttonStyle(SecondaryButtonStyle())
                    Button("Learn") { app.mode = .learn }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }.frame(maxWidth: 560)
    }

    private func begin() { begin(only: nil) }

    private func begin(only: Set<UUID>?) {
        let cards = live.cards.filter { only?.contains($0.id) ?? true }
        session = SpellSession(cards: cards, spell: side)
        language = Speaker.language(of: cards.map { $0.text(side) })
        result = nil; shown = nil; typed = ""; retype = ""
        if let target = session.target { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { say(target) } }
    }

    private func check(giveUp: Bool = false) {
        guard result == nil, let card = session.current else { return }
        if !giveUp && typed.trimmed.isEmpty { return }
        shown = card
        let outcome = session.answer(giveUp ? "" : typed)
        result = outcome
        store.record(deck.id, card.id, correct: outcome == .correct, written: true)
        flasher(outcome == .correct ? .right : .wrong)
        if outcome == .correct { right += 1 }
        report((right, session.asked))
        if outcome == .correct {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if result == .correct && shown?.id == card.id { advance() } }
        }
    }

    private func confirm(_ target: String) {
        if Spelling.isExact(retype, answer: target) { advance() }
        else {
            withAnimation(.default.repeatCount(3, autoreverses: true).speed(4)) { shake = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { shake = false }
        }
    }

    private func advance() {
        result = nil; shown = nil; typed = ""; retype = ""
        focused = true
        if let target = session.target { say(target) }
    }

    private func say(_ text: String, slow: Bool = false) { Speaker.shared.say(text, language: language, slow: slow) }
}

// MARK: Drop

/// Cards fall; type each answer before it lands. Typing an exact answer clears the card at once;
/// Return accepts small typos too. Three landings end the game.
struct DropView: View {
    let deck: Deck
    var report: ((correct: Int, total: Int)) -> Void
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("dropAnswer") private var dropAnswer = Side.term.rawValue
    @State private var game: DropGame?
    @State private var phase: Phase = .ready
    @State private var typed = ""
    @State private var last = Date()
    @State private var bursts: [Burst] = []
    @State private var landed: DropGame.Drop?
    @State private var groundFlash = false
    @State private var shake = false
    @State private var levelBanner: Int?
    @State private var record = false
    @FocusState private var focused: Bool
    private let clock = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    enum Phase { case ready, playing, paused, over }
    struct Burst: Identifiable { let id = UUID(); var x: Double; var y: Double; var points: Int; var gone = false }

    private var live: Deck { store.deck(deck.id) ?? deck }
    private var side: Side { Side(rawValue: dropAnswer) ?? .term }

    var body: some View {
        VStack(spacing: 14) {
            switch phase {
            case .ready: intro
            case .over: summary
            case .playing, .paused: play
            }
        }
        .padding(28).frame(maxWidth: 980)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in if phase == .playing && !store.demo { phase = .paused } }
        .onAppear {
            guard app.previewPlay else { return }
            app.previewPlay = false
            start()
            if var current = game {
                for second in 0..<36 { _ = current.tick(0.25); if second == 20, let first = current.drops.first { _ = current.submit(first.answer) } }
                game = current
            }
        }
    }

    private var intro: some View {
        VStack(spacing: 18) {
            DockCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Image(systemName: StudyMode.drop.symbol).font(.title).foregroundStyle(DockStyle.accent)
                        Text("Drop").font(.system(size: 26, weight: .semibold, design: .rounded))
                    }
                    Text("Cards fall from the top. Type the \(side.rawValue) of each one before it lands. An exact answer clears it right away; press Return to accept a small typo. Every \(DropGame.perLevel) cards the level goes up and they fall faster. Three landings and it's over.")
                        .foregroundStyle(DockStyle.muted)
                    HStack(spacing: 8) {
                        Text("Type the").foregroundStyle(DockStyle.muted)
                        ForEach(Side.allCases) { option in Chip(title: option.title, symbol: nil, selected: side == option, tint: nil) { dropAnswer = option.rawValue } }
                    }
                    if let best = live.bestDropScore { Text("Best score: \(best)").font(.headline) }
                    Button("Start game") { start() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                }
            }.frame(maxWidth: 560)
            Spacer(minLength: 0)
        }
    }

    private var play: some View {
        VStack(spacing: 12) {
            HStack(spacing: 18) {
                Text("\(game?.score ?? 0)").font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit()).contentTransition(.numericText())
                Text("Level \(game?.level ?? 1)").font(.headline).foregroundStyle(DockStyle.muted)
                HStack(spacing: 4) {
                    ForEach(0..<DropGame.lives, id: \.self) { index in
                        Image(systemName: index < (game?.lives ?? 0) ? "heart.fill" : "heart").foregroundStyle(index < (game?.lives ?? 0) ? DockStyle.danger : DockStyle.line)
                    }
                }.help("Lives")
                Spacer()
                Button { phase == .paused ? resume() : (phase = .paused) } label: { Label(phase == .paused ? "Resume" : "Pause", systemImage: phase == .paused ? "play.fill" : "pause.fill") }
                    .buttonStyle(SecondaryButtonStyle()).keyboardShortcut("p", modifiers: .command)
            }
            GeometryReader { geo in field(geo.size) }
                .frame(minHeight: 340)
                .onReceive(clock) { now in step(now) }   // The game clock only runs while the play area is showing.
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(DockStyle.line, lineWidth: 1))
            ZStack {
                if let landed {
                    Label("“\(landed.prompt)” is \(landed.answer)", systemImage: "arrow.down.to.line").font(.subheadline.weight(.medium))
                        .foregroundStyle(DockStyle.danger).lineLimit(1).transition(.opacity)
                }
            }.frame(height: 18).animation(.easeOut(duration: 0.2), value: landed?.id)
            TextField("Type the \(side.rawValue) and press Return", text: $typed)
                .textFieldStyle(.plain).font(.system(size: 20, design: .rounded)).padding(12)
                .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(shake ? DockStyle.danger : DockStyle.accent.opacity(0.6), lineWidth: 1.5))
                .offset(x: shake ? 8 : 0)
                .autocorrectionDisabled()
                .focused($focused).disabled(phase != .playing)
                .onSubmit(submit)
                .onChange(of: typed) { _, text in
                    if game?.exactMatch(text) != nil { submit() }
                }
        }
    }

    private func field(_ size: CGSize) -> some View {
        let tileWidth = min(280, size.width * 0.34)
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [DockStyle.card, DockStyle.soft.opacity(0.55)], startPoint: .top, endPoint: .bottom)
            Rectangle().fill(groundFlash ? DockStyle.danger : DockStyle.danger.opacity(0.35)).frame(height: groundFlash ? 6 : 3)
                .frame(maxHeight: .infinity, alignment: .bottom).animation(.easeOut(duration: 0.25), value: groundFlash)
            ForEach(game?.drops ?? []) { drop in
                tile(drop, width: tileWidth)
                    .position(x: drop.x * size.width, y: 34 + drop.y * (size.height - 68))
            }
            ForEach(bursts) { burst in
                Text("+\(burst.points)").font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(DockStyle.good)
                    .opacity(burst.gone ? 0 : 1).scaleEffect(burst.gone ? 1.4 : 1)
                    .position(x: burst.x * size.width, y: 34 + burst.y * (size.height - 68) - (burst.gone ? 40 : 0))
            }
            if let levelBanner {
                Text("Level \(levelBanner)").font(.system(size: 34, weight: .heavy, design: .rounded)).foregroundStyle(DockStyle.accent)
                    .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.scale.combined(with: .opacity))
            }
            if phase == .paused {
                VStack(spacing: 12) {
                    Text("Paused").font(.system(size: 28, weight: .semibold, design: .rounded))
                    Button("Resume") { resume() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(.ultraThinMaterial)
            }
        }
    }

    private func tile(_ drop: DropGame.Drop, width: CGFloat) -> some View {
        let danger = max(0, (drop.y - 0.6) / 0.4)
        return Text(drop.prompt)
            .font(.system(size: drop.prompt.count > 60 ? 12 : 15, weight: .semibold, design: .rounded)).foregroundStyle(DockStyle.ink)
            .multilineTextAlignment(.center).lineLimit(3)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(width: width)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(danger > 0 ? DockStyle.danger.opacity(0.4 + 0.6 * danger) : DockStyle.accent.opacity(0.7), lineWidth: 1.5 + danger))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 4)
    }

    private var summary: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(record ? "New best score!" : "Game over").font(.system(size: 26, weight: .semibold, design: .rounded))
                Text("\(game?.score ?? 0)").font(.system(size: 44, weight: .bold, design: .rounded)).foregroundStyle(DockStyle.accent)
                Text("Level \(game?.level ?? 1) · \(game?.cleared ?? 0) cleared").foregroundStyle(DockStyle.muted)
                if let best = live.bestDropScore, !record { Text("Your best: \(best)").foregroundStyle(DockStyle.muted) }
                let missed = (game?.missed ?? []).compactMap { id in live.cards.first { $0.id == id } }
                if !missed.isEmpty {
                    SectionLabel("Landed")
                    ForEach(missed) { card in
                        HStack(alignment: .firstTextBaseline) {
                            Text(card.text(side.other)).font(.subheadline).foregroundStyle(DockStyle.muted).lineLimit(1)
                            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(DockStyle.muted)
                            Text(card.text(side)).font(.subheadline.weight(.semibold))
                        }
                    }
                }
                HStack {
                    Button("Play again") { start() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    Button("Learn") { app.mode = .learn }.buttonStyle(SecondaryButtonStyle())
                }
            }
        }.frame(maxWidth: 560)
    }

    private func start() {
        game = DropGame(cards: live.cards, answerWith: side)
        typed = ""; bursts = []; landed = nil; record = false; levelBanner = nil
        last = Date(); phase = .playing
        DispatchQueue.main.async { focused = true }
    }

    private func resume() { last = Date(); phase = .playing; focused = true }

    private func step(_ now: Date) {
        guard phase == .playing, var current = game else { return }   // Idle: no redraws until you start.
        let events = current.tick(now.timeIntervalSince(last))
        last = now
        game = current
        handle(events)
    }

    private func submit() {
        guard phase == .playing, var current = game, !typed.trimmed.isEmpty else { return }
        let events = current.submit(typed)
        game = current
        if events.isEmpty {
            withAnimation(.default.repeatCount(3, autoreverses: true).speed(4)) { shake = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { shake = false }
        } else { typed = "" }
        handle(events)
    }

    private func handle(_ events: [DropGame.Event]) {
        for event in events {
            switch event {
            case .cleared(let drop, let points):
                store.record(deck.id, drop.cardID, correct: true, written: true)
                let burst = Burst(x: drop.x, y: drop.y, points: points)
                bursts.append(burst)
                withAnimation(.easeOut(duration: 0.7)) { if let i = bursts.firstIndex(where: { $0.id == burst.id }) { bursts[i].gone = true } }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { bursts.removeAll { $0.id == burst.id } }
            case .landed(let drop):
                store.record(deck.id, drop.cardID, correct: false, written: true)
                landed = drop
                groundFlash = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { groundFlash = false }
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { if landed?.id == drop.id { landed = nil } }
            case .levelUp(let level):
                withAnimation(.spring(response: 0.35)) { levelBanner = level }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) { withAnimation { if levelBanner == level { levelBanner = nil } } }
            case .over:
                guard let game else { break }
                phase = .over
                record = store.dropFinished(deck.id, score: game.score)
                report((game.cleared, game.cleared + game.missed.count))
            }
        }
    }
}
