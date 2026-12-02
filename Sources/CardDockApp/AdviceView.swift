import SwiftUI
import CardDockCore

/// "Up next from StudyDock": which decks to make, link, or study, ranked by what's coming up.
/// CardDock asks StudyDock for the list (it never reads StudyDock's files) and remembers the last answer.
struct StudyDockAdvicePanel: View {
    var limit: Int
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @State private var showingAll = false

    private var advice: [DeckAdvice] { store.advice }
    private var tooOld: Bool { !store.demo && StudyDockLauncher.isInstalled && StudyDockLauncher.linkVersion < StudyDockBridge.minimumVersion(for: "upcoming") }

    var body: some View {
        DockCard(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: "sparkle.magnifyingglass").foregroundStyle(DockStyle.accent)
                    Text("Up next from StudyDock").font(.headline)
                    if let updated = store.upcomingUpdated {
                        Text("· updated \(updated.formatted(.relative(presentation: .named)))").font(.caption).foregroundStyle(DockStyle.muted)
                    }
                    Spacer()
                    if app.askingStudyDock { ProgressView().controlSize(.small) }
                    Button { app.askStudyDock() } label: { Label(store.upcomingUpdated == nil ? "Check StudyDock" : "Refresh", systemImage: "arrow.clockwise") }
                        .buttonStyle(SecondaryButtonStyle()).controlSize(.small).disabled(app.askingStudyDock || !StudyDockLauncher.isInstalled)
                        .help("Ask StudyDock what's coming up. It answers in the background.")
                }
                content
            }
        }
    }

    @ViewBuilder private var content: some View {
        if tooOld {
            Hint("Update StudyDock to 2.2 or later to see which decks to make for your upcoming quizzes and tests.")
            Button("Update StudyDock") { NSWorkspace.shared.open(StudyDockLauncher.downloadPage) }.buttonStyle(SecondaryButtonStyle())
        } else if store.upcomingUpdated == nil {
            Hint("See which decks to make or study next. CardDock asks StudyDock for your upcoming quizzes, tests, and projects, and ranks them by how soon they are, how much they count, and how much of each deck you still need to learn.")
        } else if advice.isEmpty {
            Hint("Nothing in the next 30 days needs a deck. Quizzes and tests you add in StudyDock show up here.")
        } else {
            VStack(spacing: 8) {
                ForEach(advice.prefix(showingAll ? advice.count : limit)) { row($0) }
            }
            HStack {
                if advice.count > limit {
                    Button(showingAll ? "Show fewer" : "Show all \(advice.count)") { showingAll.toggle() }.buttonStyle(.plain).foregroundStyle(DockStyle.accent).font(.caption.weight(.semibold))
                }
                Spacer()
                Text("Ranked by how soon, how much it counts (tests, then quizzes, then projects), and how much is left to learn.")
                    .font(.caption).foregroundStyle(DockStyle.muted).multilineTextAlignment(.trailing)
            }
        }
        if app.studyDockSilent {
            Label("StudyDock didn't answer. Open it once, then try Refresh again.", systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(DockStyle.warning)
        }
    }

    private func row(_ advice: DeckAdvice) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol(advice.item.kind)).font(.system(size: 15, weight: .semibold)).foregroundStyle(DockStyle.accent)
                .frame(width: 32, height: 32).background(DockStyle.soft, in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(advice.item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    if !advice.item.subject.isEmpty { SubjectPill(text: advice.item.subject) }
                }
                Text(advice.reason).font(.caption).foregroundStyle(DockStyle.muted).lineLimit(2)
            }
            Spacer(minLength: 8)
            PriorityMeter(weight: advice.weight).help(String(format: "Priority %.0f of 100", advice.weight * 100))
            action(advice).frame(minWidth: 108, alignment: .trailing)
        }
        .padding(10)
        .background(DockStyle.paper, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private func action(_ advice: DeckAdvice) -> some View {
        switch advice.action {
        case .make:
            Button { make(advice.item) } label: { Label("Make Deck", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
                .help(advice.item.notes >= 40 ? "Starts with cards found in the item's notes and files in StudyDock" : "Make a deck for this and link it")
        case .link(let deckID):
            Menu {
                Button("Link “\(store.deck(deckID)?.title ?? "deck")”") { link(deckID, advice.item) }
                Button("Make a New Deck Instead") { make(advice.item) }
            } label: { Text("Link Deck") } primaryAction: { link(deckID, advice.item) }
                .menuStyle(.borderlessButton).fixedSize()
                .padding(.horizontal, 12).padding(.vertical, 6).background(DockStyle.soft, in: Capsule()).foregroundStyle(DockStyle.accent)
        case .study(let deckID):
            Button { app.learnToday = true; app.open(deckID, mode: .learn) } label: { Label("Study", systemImage: "brain.head.profile") }
                .buttonStyle(SecondaryButtonStyle())
        }
    }

    /// With notes to work from, StudyDock sends its usual Study Flashcards link and CardDock offers
    /// the cards it finds. Otherwise the offer opens straight away.
    private func make(_ item: UpcomingItem) {
        if item.notes >= 40, StudyDockLauncher.open(StudyDockBridge.cards(task: item.id), quietly: true) == nil { return }
        app.offer = StudyDockOffer(item: item.item, source: nil)
    }

    private func link(_ deckID: UUID, _ item: UpcomingItem) {
        store.link(deckID, to: item.item)
        app.flash("Linked “\(store.deck(deckID)?.title ?? "deck")” to “\(item.title)”")
    }

    private func symbol(_ kind: String) -> String {
        switch kind {
        case "quiz": return "bolt.fill"
        case "project": return "square.stack.3d.up"
        default: return "checkmark.seal"
        }
    }
}

/// Three bars that fill with how much an item matters right now.
struct PriorityMeter: View {
    var weight: Double
    var body: some View {
        let level = weight >= 0.55 ? 3 : weight >= 0.25 ? 2 : 1
        let color = level == 3 ? DockStyle.danger : level == 2 ? DockStyle.warning : DockStyle.muted
        VStack(alignment: .trailing, spacing: 3) {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(1...3, id: \.self) { bar in
                    RoundedRectangle(cornerRadius: 1.5).fill(bar <= level ? color : DockStyle.line).frame(width: 5, height: CGFloat(4 + bar * 4))
                }
            }
            Text(level == 3 ? "High" : level == 2 ? "Medium" : "Low").font(.system(size: 9, weight: .bold)).tracking(0.6).foregroundStyle(color)
        }
        .frame(width: 44)
        .accessibilityElement().accessibilityLabel("\(level == 3 ? "High" : level == 2 ? "Medium" : "Low") priority")
    }
}
