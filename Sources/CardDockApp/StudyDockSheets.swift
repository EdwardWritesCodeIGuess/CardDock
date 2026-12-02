import SwiftUI
import CardDockCore

/// Shown when StudyDock's "Study Flashcards" names an item that has no deck yet.
struct StudyDockOfferView: View {
    let offer: StudyDockOffer
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss

    private var found: [Card] { offer.source.map(CardImporter.cards(inNotes:)) ?? [] }
    private var candidates: [Deck] {
        let subject = offer.item.subject
        return store.decks.sorted { a, b in
            let aMatch = ClassName.same(a.subject, subject)
            let bMatch = ClassName.same(b.subject, subject)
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

    private func suggestion() -> Date {
        ReviewTime.suggest(before: store.deck(deckID)?.testDate)
    }

    private func send(_ deck: Deck) {
        let id = UUID()
        let left = deck.cards.count - deck.count(.mastered)
        let notes = left > 0
            ? "Study “\(deck.title)” in CardDock: Learn the \(left) \(left == 1 ? "card" : "cards") not mastered yet, then take a short Test."
            : "Study “\(deck.title)” in CardDock: take a short Test to stay sharp."
        let url = StudyDockBridge.addSession(id: id, title: "Review: \(deck.title)", subject: deck.subject, due: date, minutes: minutes, notes: notes, deck: deck.id)
        if let problem = StudyDockLauncher.open(url) {
            dismiss()
            Task { try? await Task.sleep(for: .milliseconds(450)); app.studyDockProblem = problem }
        } else {
            store.addSession(deck.id, id)
            dismiss()
        }
    }
}

struct SettingsPage: View {
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("theme") private var themeID = Theme.automaticID
    @AppStorage("matchStudyDockTheme") private var matchTheme = true
    @AppStorage("answerWith") private var answerWith = Side.definition.rawValue
    @AppStorage("speakTerms") private var speakTerms = false
    @AppStorage(TrenchcoatGuy.settingKey) private var trenchcoat = false
    @AppStorage(TrenchcoatGuy.soundKey) private var trenchcoatSounds = true
    @AppStorage(StudyCoach.settingKey) private var coachAI = true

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
                        Toggle("Use Apple Intelligence for hints and explanations", isOn: $coachAI)
                        if let status = StudyCoach.modelStatus {
                            Hint("\(status) Learn uses its built-in hints and notes instead: word shapes, first letters, ruling out wrong answers, and which card a wrong answer belongs to.")
                        } else {
                            Hint("Learn's Hint button and its “why it's wrong” notes are written on this Mac, and nothing is sent anywhere. Every hint is checked so it never gives the answer away. With this off, Learn uses its built-in hints.")
                        }
                    }
                }
                DockCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("StudyDock")
                        let installed = StudyDockLauncher.isInstalled
                        let current = StudyDockLauncher.linkVersion >= StudyDockBridge.linkVersion
                        HStack(spacing: 8) {
                            Image(systemName: !installed ? "xmark.circle" : current ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(!installed ? DockStyle.muted : current ? DockStyle.good : DockStyle.warning)
                            Text(!installed ? "StudyDock isn't installed" : current ? "StudyDock \(StudyDockLauncher.version) is installed" : "StudyDock \(StudyDockLauncher.version) needs an update")
                                .font(.subheadline.weight(.medium))
                        }
                        Hint("The apps are separate and keep separate libraries. They pass links back and forth: Study Flashcards in StudyDock opens the right deck here; Link to StudyDock and Plan a Review Session here open StudyDock, where you confirm before anything is saved. All Decks asks StudyDock what's coming up to suggest which decks to make.")
                        if installed && !current {
                            Hint(StudyDockLauncher.linkVersion >= 1
                                 ? "This StudyDock links decks fine, but suggesting decks from what's coming up needs StudyDock 2.2 or later."
                                 : "This StudyDock is from before CardDock. It can open items, but linking decks and adding review sessions need StudyDock 2.1 or later, and deck suggestions need 2.2.")
                        }
                        if !installed || !current {
                            Button(installed ? "Update StudyDock" : "Get StudyDock") { NSWorkspace.shared.open(StudyDockLauncher.downloadPage) }.buttonStyle(SecondaryButtonStyle())
                        }
                    }
                }
                DockCard {
                    VStack(alignment: .leading, spacing: 10) {
                        SectionLabel("Just for fun")
                        Toggle("Trenchcoat Guy", isOn: $trenchcoat)
                        Hint("A shady cartoon guy in a trenchcoat stands next to Flashcards, Learn, and Spell. Flip a card and he flashes you… the answer. Get one wrong and a boxing glove on a spring pops out of his coat (boyoyoing). Get one right and he shows off a gold medal.")
                        Toggle("Play his sound effects", isOn: $trenchcoatSounds).disabled(!trenchcoat)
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
