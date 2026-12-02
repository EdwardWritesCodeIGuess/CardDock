import SwiftUI
import UniformTypeIdentifiers
import CardDockCore

struct DeckPage: View {
    var deckID: UUID
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @State private var filter: Mastery?
    @State private var starredOnly = false
    @State private var deleting = false
    @State private var resetting = false
    @State private var exporting: TextFile?

    var body: some View {
        if let deck = store.deck(deckID) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(deck)
                    StudyDockCard(deck: deck)
                    modes(deck)
                    progress(deck)
                    cards(deck)
                }.padding(28).frame(maxWidth: 1000, alignment: .leading)
            }
            .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }), document: exporting,
                          contentType: exporting?.type ?? .plainText, defaultFilename: exporting?.name) { result in
                if case .failure(let error) = result { store.message = "Could not export: \(error.localizedDescription)" }
            }
            .confirmationDialog("Delete “\(deck.title)”?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete Deck", role: .destructive) { store.delete(deck.id); app.deckID = nil; app.flash("Deleted") }
            } message: { Text("Its \(deck.cards.count) cards and study history are removed. This can’t be undone.") }
            .confirmationDialog("Start “\(deck.title)” over?", isPresented: $resetting, titleVisibility: .visible) {
                Button("Reset Progress", role: .destructive) { store.resetProgress(deck.id); app.flash("Progress reset") }
            } message: { Text("Every card goes back to Not studied. Your cards stay as they are.") }
        } else {
            Text("This deck is no longer in your library.").padding(40)
        }
    }

    private func header(_ deck: Deck) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { app.deckID = nil } label: { Label(app.section.title, systemImage: "chevron.left").font(.subheadline) }
                .buttonStyle(.plain).foregroundStyle(DockStyle.accent).keyboardShortcut(.cancelAction)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        if !deck.subject.isEmpty { SubjectPill(text: deck.subject) }
                        Text("\(deck.cards.count) \(deck.cards.count == 1 ? "card" : "cards")").font(.caption).foregroundStyle(DockStyle.muted)
                        if deck.studySeconds >= 60 { Text("· \(deck.studySeconds / 60) min studied").font(.caption).foregroundStyle(DockStyle.muted) }
                    }
                    Text(deck.title).font(.system(size: 30, weight: .semibold, design: .rounded)).textSelection(.enabled)
                    if !deck.summary.isEmpty { Text(deck.summary).foregroundStyle(DockStyle.muted).textSelection(.enabled) }
                }
                Spacer()
                Button { app.editing = EditRequest(deck: deck, isNew: false) } label: { Label("Edit", systemImage: "pencil") }.buttonStyle(SecondaryButtonStyle())
                Menu {
                    Button { app.editing = EditRequest(deck: deck, isNew: false, startWithImport: true) } label: { Label("Add Cards from Text…", systemImage: "doc.on.clipboard") }
                    Button { app.editing = EditRequest(deck: deck, isNew: false, startWithLink: "") } label: { Label("Add Cards from a Link…", systemImage: "link") }
                    Button { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(CardImporter.export(deck.cards), forType: .string); app.flash("Copied \(deck.cards.count) cards") } label: { Label("Copy as Text", systemImage: "doc.on.doc") }
                    Button { exporting = TextFile(text: CardImporter.export(deck.cards), name: deck.title, type: .plainText) } label: { Label("Export as Text…", systemImage: "square.and.arrow.up") }
                    Button { exporting = TextFile(text: CardImporter.csv(deck.cards), name: deck.title, type: .commaSeparatedText) } label: { Label("Export as CSV…", systemImage: "tablecells") }
                    Divider()
                    Button { if let copy = store.duplicate(deck.id) { app.open(copy.id); app.flash("Made a copy") } } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Button { resetting = true } label: { Label("Reset Progress…", systemImage: "arrow.counterclockwise") }.disabled(deck.cards.allSatisfy { $0.progress.mastery == .new })
                    Divider()
                    Button(role: .destructive) { deleting = true } label: { Label("Delete Deck…", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(DockStyle.muted) }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("More actions")
            }
        }
    }

    private func modes(_ deck: Deck) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
            ForEach(Array(StudyMode.allCases.enumerated()), id: \.element) { index, mode in
                let ready = deck.cards.count >= mode.minimumCards
                Button { app.mode = mode } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: mode.symbol).font(.title2).foregroundStyle(DockStyle.accent)
                            Spacer()
                            Text("⌥⌘\(index + 1)").font(.caption2.monospaced()).foregroundStyle(DockStyle.muted)
                        }
                        Text(mode.title).font(.system(size: 16, weight: .semibold, design: .rounded))
                        Text(detail(mode, deck)).font(.caption).foregroundStyle(DockStyle.muted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(16).frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                    .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(DockStyle.line, lineWidth: 0.8))
                }
                .buttonStyle(ResponsiveButtonStyle(radius: 16)).disabled(!ready)
                .help(ready ? mode.blurb : "Add \(mode.minimumCards == 2 ? "at least two cards" : "a card") first")
            }
        }
    }

    private func detail(_ mode: StudyMode, _ deck: Deck) -> String {
        switch mode {
        case .match: return deck.bestMatchTime.map { "\(mode.blurb) Best: \(String(format: "%.1f", $0)) s" } ?? mode.blurb
        case .drop: return deck.bestDropScore.map { "\(mode.blurb) Best: \($0)" } ?? mode.blurb
        case .learn:
            let due = deck.dueCards().count
            return due == 0 ? "Everything is mastered. Learn again to keep it fresh." : "\(due) \(due == 1 ? "card" : "cards") to learn or review. \(mode.blurb)"
        default: return mode.blurb
        }
    }

    private func progress(_ deck: Deck) -> some View {
        DockCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SectionLabel("Your progress")
                    Spacer()
                    if let last = deck.lastStudied { Text("Last studied \(last.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(DockStyle.muted) }
                }
                MasteryBar(deck: deck).frame(height: 10)
                HStack(spacing: 8) {
                    ForEach(Mastery.allCases.reversed(), id: \.self) { level in
                        Chip(title: "\(level.title) \(deck.count(level))", symbol: nil, selected: filter == level, tint: DockStyle.color(level)) {
                            filter = filter == level ? nil : level
                        }
                    }
                }
            }
        }
    }

    private func cards(_ deck: Deck) -> some View {
        let shown = deck.cards.filter { (filter == nil || $0.progress.mastery == filter) && (!starredOnly || $0.starred) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(filter.map { "\($0.title) · \(shown.count)" } ?? "Cards · \(shown.count)")
                Spacer()
                Toggle(isOn: $starredOnly) { Label("Starred only", systemImage: "star") }.toggleStyle(.button).controlSize(.small)
            }
            if shown.isEmpty {
                Hint(deck.cards.isEmpty ? "This deck has no cards yet. Click Edit to add some." : "No cards match this filter.")
            }
            LazyVStack(spacing: 8) {
                ForEach(shown) { card in CardRow(deckID: deck.id, card: card) }
            }
        }
    }
}

struct CardRow: View {
    var deckID: UUID
    var card: Card
    @EnvironmentObject private var store: DeckStore

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Circle().fill(DockStyle.color(card.progress.mastery)).frame(width: 8, height: 8).padding(.top, 6).help(card.progress.mastery.title)
            Text(card.term).font(.system(size: 14, weight: .semibold)).frame(maxWidth: 260, alignment: .leading).textSelection(.enabled)
            Divider()
            Text(card.definition).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            Button { Speaker.shared.say(card.term) } label: { Image(systemName: "speaker.wave.2") }
                .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(DockStyle.muted).help("Read the term aloud")
            Button { store.toggleStar(deckID, card.id) } label: { Image(systemName: card.starred ? "star.fill" : "star") }
                .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(card.starred ? DockStyle.warning : DockStyle.muted)
                .help(card.starred ? "Unstar" : "Star to study it on its own")
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 0.8))
    }
}

/// Shows the StudyDock quiz or test a deck is for, or offers to link one.
struct StudyDockCard: View {
    var deck: Deck
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        DockCard(padding: 16) {
            if let link = deck.studyDock {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: "graduationcap.fill").font(.title2).foregroundStyle(DockStyle.accent).frame(width: 28)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("For \(link.title)").font(.headline)
                            Text([link.kindTitle, link.subject, link.due.map { DueText.string($0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(DockStyle.muted)
                            Text(plan(link)).font(.subheadline).padding(.top, 4)
                            let today = deck.todaysCards()
                            if !today.isEmpty {
                                let reviews = today.filter { $0.progress.mastery == .mastered }.count
                                let learn = today.count - reviews
                                Button { app.learnToday = true; app.open(deck.id, mode: .learn) } label: {
                                    Label(reviews == 0 ? "Study today's \(learn) \(learn == 1 ? "card" : "cards")"
                                          : learn == 0 ? "Review today's \(reviews) \(reviews == 1 ? "card" : "cards")"
                                          : "Today: \(learn) to learn, \(reviews) to review", systemImage: "sun.max")
                                }.buttonStyle(PrimaryButtonStyle()).padding(.top, 4)
                                .help("Learn just today's share: the weakest cards, plus mastered cards due for a review before the test")
                            }
                        }
                        Spacer()
                        if let due = link.due, due > Date() { Countdown(date: due) }
                    }
                    HStack(spacing: 8) {
                        Button { open(StudyDockBridge.task(link.taskID)) } label: { Label("Open in StudyDock", systemImage: "arrow.up.forward.app") }
                        Button { if let problem = StudyDockLauncher.problem(for: "add") { app.studyDockProblem = problem } else { app.scheduling = deck.id } } label: { Label("Plan a Review Session…", systemImage: "calendar.badge.plus") }
                        Menu {
                            Button("Link to Something Else in StudyDock…") { open(StudyDockBridge.pick(deck: deck.id, name: deck.title, subject: deck.subject)) }
                            Button("Unlink", role: .destructive) { store.unlink(deck.id); app.flash("Unlinked") }
                        } label: { Text("Change") }.menuStyle(.borderlessButton).fixedSize()
                    }.buttonStyle(SecondaryButtonStyle())
                }
            } else {
                HStack(spacing: 12) {
                    Image(systemName: "graduationcap").font(.title2).foregroundStyle(DockStyle.muted).frame(width: 28)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Studying for a quiz or test?").font(.subheadline.weight(.semibold))
                        Hint("Link this deck to it in StudyDock for a countdown, a daily goal, and review sessions on your calendar.")
                    }
                    Spacer()
                    Button { open(StudyDockBridge.pick(deck: deck.id, name: deck.title, subject: deck.subject)) } label: { Label("Link to StudyDock…", systemImage: "link") }
                        .buttonStyle(SecondaryButtonStyle())
                }
            }
        }
    }

    private func open(_ url: URL) { app.openInStudyDock(url) }

    private func plan(_ link: StudyDockLink) -> String {
        let left = deck.cards.count - deck.count(.mastered)
        guard let due = link.due else { return left == 0 ? "Every card is mastered." : "\(left) cards to master." }
        if due < Date() { return "This was due \(DueText.string(due)). Mark it done in StudyDock, or link the next one." }
        if left == 0 { return "Every card is mastered. Run a quick Test before the day to stay sharp." }
        let goal = deck.dailyGoal() ?? left
        return "Study about \(goal) \(goal == 1 ? "card" : "cards") a day to master all \(deck.cards.count) in time."
    }
}

struct Countdown: View {
    var date: Date
    var body: some View {
        let days = Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: Calendar.current.startOfDay(for: date)).day ?? 0
        VStack(spacing: 0) {
            Text(days <= 0 ? "Today" : "\(days)").font(.system(size: days <= 0 ? 18 : 28, weight: .bold, design: .rounded)).foregroundStyle(DockStyle.accent)
            if days > 0 { Text(days == 1 ? "day left" : "days left").font(.caption2).foregroundStyle(DockStyle.muted) }
        }
        .frame(minWidth: 64).padding(.vertical, 8).padding(.horizontal, 6)
        .background(DockStyle.soft, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct TextFile: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText, .commaSeparatedText] }
    var text: String
    var name: String
    var type: UTType
    init(text: String, name: String, type: UTType) { self.text = text; self.name = name; self.type = type }
    init(configuration: ReadConfiguration) throws {
        text = configuration.file.regularFileContents.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        name = "Cards"; type = configuration.contentType
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}
