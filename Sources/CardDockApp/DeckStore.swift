import Foundation
import AppKit
import SwiftUI
import CardDockCore

@MainActor
final class DeckStore: ObservableObject {
    @Published private(set) var snapshot = LibrarySnapshot()
    @Published var message: String?
    @Published private(set) var readOnly = false
    /// What StudyDock last said is coming up, and when. Kept in upcoming.json, apart from the library.
    @Published private(set) var upcoming: [UpcomingItem] = []
    @Published private(set) var upcomingUpdated: Date?
    let directory: URL
    let demo: Bool
    private let file: URL

    var decks: [Deck] { snapshot.decks }
    var history: [StudyRecord] { snapshot.history }
    /// Decks studied for something in StudyDock, soonest first.
    var linked: [Deck] { decks.filter { $0.studyDock != nil }.sorted { ($0.testDate ?? .distantFuture) < ($1.testDate ?? .distantFuture) } }
    var subjects: [String] {
        var seen = Set<String>()
        return decks.map { $0.subject.trimmed }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.sorted()
    }
    var streak: Int { Streak.days(history) }
    var minutesToday: Int { history.filter { Calendar.current.isDateInToday($0.finishedAt) }.reduce(0) { $0 + $1.seconds } / 60 }
    var cardsDue: Int { decks.reduce(0) { $0 + $1.dueCards().count } }
    /// Which decks to make or study next, from what's coming up in StudyDock.
    var advice: [DeckAdvice] { Advisor.advise(upcoming, decks: decks) }
    var referencesDirectory: URL { directory.appendingPathComponent("References", isDirectory: true) }
    private var upcomingFile: URL { directory.appendingPathComponent("upcoming.json") }

    init(demo: Bool = false) {
        self.demo = demo
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(demo ? "CardDock-Preview" : "CardDock", isDirectory: true)
        file = directory.appendingPathComponent("library.json")
        if demo {
            snapshot.decks = Self.samples(); snapshot.history = Self.sampleHistory(snapshot.decks)
            upcoming = Self.sampleUpcoming(snapshot.decks); upcomingUpdated = Date().addingTimeInterval(-240)
        } else {
            do { snapshot = try LibraryFile.read(from: file) }
            catch {
                readOnly = true
                message = "Your saved decks could not be read, so nothing will be changed. They are preserved at \(file.path). Restore a valid copy, then reopen CardDock. \(error.localizedDescription)"
            }
            if let data = try? Data(contentsOf: upcomingFile), let cache = try? JSONDecoder().decode(UpcomingCache.self, from: data) {
                upcoming = cache.items; upcomingUpdated = cache.updated
            }
        }
    }

    private struct UpcomingCache: Codable { var updated: Date; var items: [UpcomingItem] }

    func deck(_ id: UUID?) -> Deck? { id.flatMap { id in decks.first { $0.id == id } } }
    func deck(forTask id: UUID) -> Deck? { decks.first { $0.studyDock?.matches(id) == true } }

    @discardableResult
    private func commit(_ change: (inout LibrarySnapshot) -> Void) -> Bool {
        guard !readOnly else { message = "CardDock is read-only until your saved decks can be read."; return false }
        var updated = snapshot
        change(&updated)
        do {
            if !demo { try LibraryFile.write(updated, to: file) }
            snapshot = updated
            return true
        } catch { message = "Could not save your change: \(error.localizedDescription)"; return false }
    }

    private func update(_ id: UUID, _ change: (inout Deck) -> Void) {
        commit { state in
            guard let index = state.decks.firstIndex(where: { $0.id == id }) else { return }
            change(&state.decks[index])
        }
    }

    /// Saves a deck from the editor. Blank rows are dropped; progress on unchanged cards is kept.
    @discardableResult
    func save(_ deck: Deck) -> Bool {
        var clean = deck
        clean.title = deck.title.trimmed
        clean.subject = deck.subject.trimmed
        clean.cards = deck.cards.filter { !$0.isBlank }.map { card in
            var card = card
            card.term = card.term.trimmed; card.definition = card.definition.trimmed
            if let old = self.deck(deck.id)?.cards.first(where: { $0.id == card.id }), old.term != card.term || old.definition != card.definition {
                card.progress = CardProgress()   // A rewritten card is a new thing to learn.
            }
            return card
        }
        guard !clean.title.isEmpty else { message = "Give the deck a title first."; return false }
        clean.updatedAt = Date()
        return commit { state in
            if let i = state.decks.firstIndex(where: { $0.id == clean.id }) { state.decks[i] = clean }
            else { state.decks.append(clean) }
        }
    }

    func delete(_ id: UUID) {
        let pictures = deck(id)?.references ?? []
        let deleted = commit { state in
            state.decks.removeAll { $0.id == id }
            state.history.removeAll { $0.deckID == id }
        }
        if deleted { discardReferences(pictures) }
    }

    func duplicate(_ id: UUID) -> Deck? {
        guard let original = deck(id) else { return nil }
        var copy = Deck(title: "\(original.title) copy", subject: original.subject, summary: original.summary,
                        cards: original.cards.map { Card(term: $0.term, definition: $0.definition, starred: $0.starred) })
        copy.studyDock = nil
        return commit { $0.decks.append(copy) } ? copy : nil
    }

    func toggleStar(_ deckID: UUID, _ cardID: UUID) {
        update(deckID) { deck in
            if let i = deck.cards.firstIndex(where: { $0.id == cardID }) { deck.cards[i].starred.toggle() }
        }
    }

    /// Remembers how an answer went so later sessions start with the weakest cards.
    func record(_ deckID: UUID, _ cardID: UUID, correct: Bool, written: Bool) {
        update(deckID) { deck in
            let testDate = deck.testDate
            if let i = deck.cards.firstIndex(where: { $0.id == cardID }) {
                deck.cards[i].progress.record(correct: correct, written: written, testDate: testDate)
            }
        }
    }

    func resetProgress(_ deckID: UUID) {
        update(deckID) { deck in for i in deck.cards.indices { deck.cards[i].progress = CardProgress() } }
    }

    func finish(_ deckID: UUID, mode: StudyMode, seconds: Int, correct: Int = 0, total: Int = 0) {
        guard seconds > 0 || total > 0 else { return }
        commit { state in
            state.history.append(StudyRecord(deckID: deckID, mode: mode, seconds: seconds, correct: correct, total: total))
            if let i = state.decks.firstIndex(where: { $0.id == deckID }) {
                state.decks[i].studySeconds += seconds
                state.decks[i].lastStudied = Date()
            }
        }
    }

    /// Adds a finished game to the deck's leaderboard. Returns its place (1 is fastest, nil when it
    /// missed the top ten) and whether it beat your old best.
    @discardableResult
    func matchFinished(_ deckID: UUID, run: MatchRun) -> (place: Int?, record: Bool) {
        guard let deck = deck(deckID) else { return (nil, false) }
        let record = deck.bestMatchTime.map { run.time < $0 } ?? true
        var place: Int?
        update(deckID) { place = $0.addMatchRun(run) }
        return (place, record)
    }

    func clearLeaderboard(_ deckID: UUID) { update(deckID) { $0.matchRuns = []; $0.bestMatchTime = nil } }

    /// Returns true when the score beats the deck's best.
    @discardableResult
    func dropFinished(_ deckID: UUID, score: Int) -> Bool {
        guard let deck = deck(deckID), score > 0 else { return false }
        let record = deck.bestDropScore.map { score > $0 } ?? true
        if record { update(deckID) { $0.bestDropScore = score } }
        return record
    }

    // MARK: Reference pictures

    func referenceURL(_ image: ReferenceImage) -> URL { referencesDirectory.appendingPathComponent(image.file) }

    /// Largest picture kept, so one dropped by mistake can't fill the disk.
    static let referenceLimit = 50 * 1024 * 1024

    /// Copies a picture file into CardDock's References folder. Nil when it isn't a picture.
    func importReference(from url: URL) -> ReferenceImage? {
        guard !readOnly else { message = "CardDock is read-only until your saved decks can be read."; return nil }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= Self.referenceLimit, NSImage(contentsOf: url)?.isValid == true else { return nil }
        let ext = url.pathExtension.isEmpty ? "png" : url.pathExtension.lowercased()
        let stored = "\(UUID().uuidString).\(ext)"
        do {
            try FileManager.default.createDirectory(at: referencesDirectory, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: referencesDirectory.appendingPathComponent(stored))
        } catch { message = "Could not keep that picture: \(error.localizedDescription)"; return nil }
        return ReferenceImage(name: url.deletingPathExtension().lastPathComponent, file: stored)
    }

    /// Saves picture data dragged from a browser or another app, as PNG.
    func importReference(data: Data, name: String) -> ReferenceImage? {
        guard !readOnly else { message = "CardDock is read-only until your saved decks can be read."; return nil }
        guard data.count <= Self.referenceLimit, let image = NSImage(data: data), image.isValid,
              let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return nil }
        let stored = "\(UUID().uuidString).png"
        do {
            try FileManager.default.createDirectory(at: referencesDirectory, withIntermediateDirectories: true)
            try png.write(to: referencesDirectory.appendingPathComponent(stored), options: .atomic)
        } catch { message = "Could not keep that picture: \(error.localizedDescription)"; return nil }
        return ReferenceImage(name: name, file: stored)
    }

    /// Deletes stored pictures that no saved deck uses.
    func discardReferences(_ images: [ReferenceImage]) {
        let inUse = Set(decks.flatMap { $0.references ?? [] }.map(\.file))
        for image in images where !inUse.contains(image.file) { try? FileManager.default.removeItem(at: referenceURL(image)) }
    }

    // MARK: StudyDock

    func link(_ deckID: UUID, to item: StudyDockItem) {
        commit { state in
            // One deck per StudyDock item: move the link if another deck had it.
            for i in state.decks.indices where state.decks[i].id != deckID && state.decks[i].studyDock?.taskID == item.id {
                state.decks[i].studyDock = nil
            }
            guard let i = state.decks.firstIndex(where: { $0.id == deckID }) else { return }
            var link = item.link
            if state.decks[i].studyDock?.taskID == item.id { link.sessionIDs = state.decks[i].studyDock?.sessionIDs ?? [] }
            state.decks[i].studyDock = link
        }
    }

    func unlink(_ deckID: UUID) { update(deckID) { $0.studyDock = nil } }

    func addSession(_ deckID: UUID, _ sessionID: UUID) {
        update(deckID) { deck in
            if deck.studyDock?.sessionIDs.contains(sessionID) == false { deck.studyDock?.sessionIDs.append(sessionID) }
        }
    }

    /// Keeps StudyDock's list of what's coming up, and brings linked decks' titles and dates up to date.
    func receiveUpcoming(_ items: [UpcomingItem]) {
        upcoming = items; upcomingUpdated = Date()
        for item in items { refresh(from: item.item) }
        guard !demo else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(UpcomingCache(updated: Date(), items: items)) { try? data.write(to: upcomingFile, options: .atomic) }
    }

    /// StudyDock sends the item's current title and date with every link, so keep ours fresh.
    func refresh(from item: StudyDockItem) {
        guard let deck = decks.first(where: { $0.studyDock?.taskID == item.id }) else { return }
        let current = deck.studyDock
        guard current?.title != item.title || current?.due != item.due || current?.subject != item.subject || current?.kind != item.kind else { return }
        update(deck.id) { deck in
            deck.studyDock?.title = item.title; deck.studyDock?.due = item.due
            deck.studyDock?.subject = item.subject; deck.studyDock?.kind = item.kind
        }
    }

    // MARK: Samples

    static func samples() -> [Deck] {
        let now = Date()
        func deck(_ title: String, _ subject: String, _ summary: String, _ pairs: [(String, String)]) -> Deck {
            Deck(title: title, subject: subject, summary: summary, cards: pairs.map { Card(term: $0.0, definition: $0.1) })
        }
        var cells = deck("Cell organelles", "Biology", "Structures inside plant and animal cells and what they do.", [
            ("Nucleus", "Holds the cell's DNA and controls its activities"),
            ("Mitochondria", "Releases energy from food through cellular respiration"),
            ("Ribosome", "Builds proteins from amino acids"),
            ("Cell membrane", "Controls what enters and leaves the cell"),
            ("Chloroplast", "Uses sunlight to make food by photosynthesis (plant cells only)"),
            ("Cell wall", "Rigid outer layer that supports plant cells"),
            ("Vacuole", "Stores water, food, and waste"),
            ("Golgi apparatus", "Packages and ships proteins"),
            ("Endoplasmic reticulum", "Network of membranes that transports materials"),
            ("Lysosome", "Breaks down waste and worn-out cell parts")
        ])
        cells.studyDock = StudyDockLink(taskID: UUID(), title: "Cell biology quiz", subject: "Biology", kind: "quiz", due: now.addingTimeInterval(86400 * 2))
        let levels: [Mastery] = [.mastered, .mastered, .mastered, .familiar, .familiar, .learning, .learning, .learning, .new, .new]
        for (i, level) in levels.enumerated() {
            cells.cards[i].progress.mastery = level; cells.cards[i].progress.lastStudied = now
            if level == .mastered { cells.cards[i].progress.nextReview = now.addingTimeInterval(86400) }
        }
        cells.cards[1].starred = true; cells.cards[4].starred = true
        cells.bestDropScore = 340; cells.lastStudied = now
        for (days, time, misses) in [(1.0, 14.2, 0), (3.0, 15.8, 1), (2.0, 17.4, 2), (6.0, 19.9, 1), (5.0, 23.1, 3)] {
            cells.addMatchRun(MatchRun(time: time, misses: misses, pairs: 6, date: now.addingTimeInterval(-86400 * days)))
        }

        var spanish = deck("Unit 3 vocabulary", "Spanish", "La casa y la familia.", [
            ("la cocina", "the kitchen"), ("el dormitorio", "the bedroom"), ("el baño", "the bathroom"),
            ("la sala", "the living room"), ("el jardín", "the garden"), ("la abuela", "the grandmother"),
            ("el hermano", "the brother"), ("los padres", "the parents"), ("limpiar", "to clean"), ("compartir", "to share"),
            ("la escalera", "the stairs"), ("el sótano", "the basement")
        ])
        spanish.studyDock = StudyDockLink(taskID: UUID(), title: "Unit 3 vocabulary", subject: "Spanish", kind: "test", due: now.addingTimeInterval(86400 * 9))
        for i in 0..<4 { spanish.cards[i].progress.mastery = .learning }

        let gatsby = deck("The Great Gatsby characters", "English", "", [
            ("Nick Carraway", "Narrator; Gatsby's neighbor from the Midwest"),
            ("Jay Gatsby", "Mysterious millionaire who throws lavish parties"),
            ("Daisy Buchanan", "Nick's cousin and Gatsby's lost love"),
            ("Tom Buchanan", "Daisy's wealthy, arrogant husband"),
            ("Jordan Baker", "Golf champion and Daisy's friend"),
            ("Myrtle Wilson", "Tom's mistress")
        ])
        let math = deck("Quadratics", "Math", "Forms and formulas.", [
            ("Quadratic formula", "x = (−b ± √(b² − 4ac)) / 2a"),
            ("Discriminant", "b² − 4ac"),
            ("Vertex form", "y = a(x − h)² + k"),
            ("Standard form", "y = ax² + bx + c"),
            ("Axis of symmetry", "x = −b / 2a")
        ])
        return [cells, spanish, gatsby, math]
    }

    /// What sample StudyDock has coming up: the two linked decks' quiz and test, a test with no deck
    /// yet, a quiz an unlinked deck fits, and a project.
    static func sampleUpcoming(_ decks: [Deck]) -> [UpcomingItem] {
        let now = Date()
        var items = decks.compactMap { deck in
            deck.studyDock.map { UpcomingItem(id: $0.taskID, title: $0.title, subject: $0.subject, kind: $0.kind, due: $0.due ?? now, notes: 300) }
        }
        items += [
            UpcomingItem(id: UUID(), title: "Periodic table test", subject: "Chemistry", kind: "test", due: now.addingTimeInterval(86400 * 4), notes: 1800),
            UpcomingItem(id: UUID(), title: "Gatsby chapters 1–3 quiz", subject: "English", kind: "quiz", due: now.addingTimeInterval(86400 * 3)),
            UpcomingItem(id: UUID(), title: "Civil War presentation", subject: "History", kind: "project", due: now.addingTimeInterval(86400 * 12))
        ]
        return items
    }

    static func sampleHistory(_ decks: [Deck]) -> [StudyRecord] {
        let now = Date()
        return (0..<4).map { day in
            StudyRecord(deckID: decks[day % decks.count].id, mode: .learn, seconds: 600, correct: 8, total: 10, finishedAt: now.addingTimeInterval(Double(-day) * 86400))
        }
    }
}
