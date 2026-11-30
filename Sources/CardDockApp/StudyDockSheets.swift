import SwiftUI
import CardDockCore

/// Shown when StudyDock's "Study Flashcards" names an item that has no deck yet.
struct StudyDockOfferView: View {
    let offer: StudyDockOffer
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    private var found: [Card] { offer.source.map { CardImporter.parse($0).cards } ?? [] }
    private var candidates: [Deck] {
        let subject = offer.item.subject
        return store.decks.sorted { a, b in
            let aMatch = !subject.isEmpty && a.subject.caseInsensitiveCompare(subject) == .orderedSame
            let bMatch = !subject.isEmpty && b.subject.caseInsensitiveCompare(subject) == .orderedSame
            return aMatch != bMatch ? aMatch : a.updatedAt > b.updatedAt
        }
    }

    var body: some View {
        let found = found
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "graduationcap.fill").foregroundStyle(DockStyle.accent)
                    Text("From StudyDock").font(.caption.weight(.semibold)).foregroundStyle(DockStyle.muted)
                }
                Text("Flashcards for “\(offer.item.title)”").font(.system(size: 22, weight: .semibold, design: .rounded))
                Text([offer.item.kind.capitalized, offer.item.subject, offer.item.due.map { DueText.string($0) }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(DockStyle.muted)
            }.padding(22)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Button { makeDeck(with: found) } label: {
                        DockCard(padding: 16) {
                            HStack(spacing: 14) {
                                Image(systemName: "plus.rectangle.on.rectangle").font(.title2).foregroundStyle(DockStyle.accent).frame(width: 30)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Make a new deck").font(.headline)
                                    if found.isEmpty { Hint("Starts empty, named after this item. Add cards by typing or pasting a list.") }
                                    else { Hint("Starts with \(found.count) \(found.count == 1 ? "card" : "cards") found in the item's notes and files, like “\(found[0].term)”. You can check them before saving.") }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(DockStyle.muted)
                            }
                        }
                    }.buttonStyle(ResponsiveButtonStyle(radius: 16))
                    if !candidates.isEmpty {
                        SectionLabel("Or use a deck you already have")
                        ForEach(candidates.prefix(12)) { deck in
                            Button { use(deck) } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(deck.title).font(.subheadline.weight(.medium))
                                        Text([deck.subject, "\(deck.cards.count) cards", deck.studyDock.map { "linked to \($0.title)" }].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(DockStyle.muted)
                                    }
                                    Spacer()
                                    Text("Use").font(.caption.weight(.semibold)).foregroundStyle(DockStyle.accent)
                                }
                                .padding(12).background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 0.8))
                            }.buttonStyle(ResponsiveButtonStyle(radius: 12))
                        }
                    }
                }.padding(.horizontal, 22).padding(.bottom, 16)
            }
            Divider()
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle()) }
                .padding(.horizontal, 22).padding(.vertical, 14)
        }
        .dockSheet(width: 600, height: 600)
    }

    private func makeDeck(with cards: [Card]) {
        var deck = Deck(title: offer.item.title, subject: offer.item.subject, cards: cards.isEmpty ? [Card(term: "", definition: ""), Card(term: "", definition: "")] : cards)
        deck.studyDock = offer.item.link
        dismiss()
        DispatchQueue.main.async { app.editing = EditRequest(deck: deck, isNew: true) }
    }

    private func use(_ deck: Deck) {
        store.link(deck.id, to: offer.item)
        app.open(deck.id)
        app.flash("Linked to “\(offer.item.title)”")
        dismiss()
    }
}

/// Adds a review session for a linked deck to StudyDock, which sends it on to Calendar or Reminders.
struct ScheduleSessionView: View {
    let deckID: UUID
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var minutes = 20

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let deck = store.deck(deckID) {
                Text("Plan a review session").font(.system(size: 22, weight: .semibold, design: .rounded))
                Hint("StudyDock adds it to your schoolwork and to Reminders, like any homework. Choosing Study Flashcards on it brings you back to this deck.")
                DockCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Review: \(deck.title)").font(.headline)
                        DatePicker("When", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        HStack(spacing: 6) {
                            Text("How long").frame(width: 70, alignment: .leading)
                            ForEach([10, 15, 20, 30, 45], id: \.self) { value in
                                Chip(title: "\(value) min", symbol: nil, selected: minutes == value, tint: nil) { minutes = value }
                            }
                        }
                        if let due = deck.testDate, date > due {
                            Label("That's after the \(deck.studyDock?.kindTitle.lowercased() ?? "test") on \(DueText.string(due)).", systemImage: "exclamationmark.triangle")
                                .font(.caption).foregroundStyle(DockStyle.warning)
                        }
                    }
                }
                Spacer()
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                    Button("Continue in StudyDock") { send(deck) }.keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle())
                }
            }
        }
        .padding(22)
        .dockSheet(width: 520, height: 400)
        .onAppear { date = suggestion() }
    }

    /// Tomorrow at 4 PM, or the evening before the test when that comes first.
    private func suggestion() -> Date {
        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        var pick = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        if let due = store.deck(deckID)?.testDate, let eve = calendar.date(byAdding: .day, value: -1, to: due),
           let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eve), evening > Date(), evening < pick { pick = evening }
        return pick
    }

    private func send(_ deck: Deck) {
        let id = UUID()
        let left = deck.cards.count - deck.count(.mastered)
        let notes = left > 0
            ? "Study “\(deck.title)” in CardDock: Learn the \(left) \(left == 1 ? "card" : "cards") not mastered yet, then take a short Test."
            : "Study “\(deck.title)” in CardDock: take a short Test to stay sharp."
        let url = StudyDockBridge.addSession(id: id, title: "Review: \(deck.title)", subject: deck.subject, due: date, minutes: minutes, notes: notes, deck: deck.id)
        if StudyDockLauncher.open(url) {
            store.addSession(deck.id, id)
            dismiss()
        } else { app.studyDockMissing = true }
    }
}

struct SettingsPage: View {
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("theme") private var themeID = Theme.automaticID
    @AppStorage("matchStudyDockTheme") private var matchTheme = true
    @AppStorage("answerWith") private var answerWith = Side.definition.rawValue
    @AppStorage("speakTerms") private var speakTerms = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Settings").font(.system(size: 28, weight: .semibold, design: .rounded))
                DockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Theme")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], alignment: .leading, spacing: 8) {
                            Chip(title: "Automatic", symbol: "circle.lefthalf.filled", selected: themeID == Theme.automaticID, tint: nil) { themeID = Theme.automaticID }
                            ForEach(Theme.all) { theme in Chip(title: theme.name, symbol: nil, selected: themeID == theme.id, tint: theme.accent) { themeID = theme.id } }
                        }
                        Toggle("Match StudyDock's theme when it opens CardDock", isOn: $matchTheme)
                        Hint("The themes are the same in both apps. With this on, opening a deck from StudyDock switches CardDock to StudyDock's theme.")
                    }
                }
                DockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel("Studying")
                        HStack(spacing: 8) {
                            Text("Answer with").frame(width: 110, alignment: .leading)
                            ForEach(Side.allCases) { side in Chip(title: side.title, symbol: nil, selected: answerWith == side.rawValue, tint: nil) { answerWith = side.rawValue } }
                        }
                        Hint("Learn, Test, and Flashcards show the other side and ask for this one. You can switch it while studying too.")
                        Toggle("Read each new question aloud", isOn: $speakTerms)
                    }
                }
                DockCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("StudyDock")
                        HStack(spacing: 8) {
                            Image(systemName: StudyDockLauncher.isInstalled ? "checkmark.circle.fill" : "xmark.circle").foregroundStyle(StudyDockLauncher.isInstalled ? DockStyle.good : DockStyle.muted)
                            Text(StudyDockLauncher.isInstalled ? "StudyDock is installed" : "StudyDock isn't installed").font(.subheadline.weight(.medium))
                        }
                        Hint("The apps are separate and keep separate libraries. They pass links back and forth: Study Flashcards in StudyDock opens the right deck here; Link to StudyDock and Plan a Review Session here open StudyDock, where you confirm before anything is saved.")
                        if !StudyDockLauncher.isInstalled {
                            Button("Get StudyDock") { NSWorkspace.shared.open(StudyDockLauncher.downloadPage) }.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
                DockCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Your library")
                        Hint("Decks are saved on this Mac only and never sent anywhere.")
                        Button("Show My Library in Finder") { NSWorkspace.shared.open(store.directory) }.buttonStyle(SecondaryButtonStyle()).disabled(store.demo)
                    }
                }
            }.padding(28).frame(maxWidth: 760, alignment: .leading)
        }
    }
}
