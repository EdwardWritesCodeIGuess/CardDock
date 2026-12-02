import Foundation

/// A quiz, test, or project coming up in StudyDock, as StudyDock describes it in
/// `carddock://upcoming` (and alongside its other links). See INTEGRATION.md.
public struct UpcomingItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var subject: String
    public var kind: String
    public var due: Date
    /// Characters of notes and file text StudyDock has for it, which a new deck can be made from.
    public var notes: Int
    public init(id: UUID, title: String, subject: String = "", kind: String = "test", due: Date, notes: Int = 0) {
        self.id = id; self.title = title; self.subject = subject; self.kind = kind; self.due = due; self.notes = notes
    }
    public var item: StudyDockItem { StudyDockItem(id: id, title: title, subject: subject, kind: kind, due: due) }
    public var kindTitle: String { kind.isEmpty ? "Schoolwork" : kind.capitalized }

    /// Reads the `items` field: a JSON array of objects with `id`, `title`, `subject`, `kind`,
    /// `due` (ISO 8601), and `notes`. Entries missing an id, title, or date are skipped.
    public static func decodeList(_ text: String) -> [UpcomingItem]? {
        guard let list = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]] else { return nil }
        return list.prefix(60).compactMap { entry in
            guard let id = (entry["id"] as? String).flatMap(UUID.init(uuidString:)),
                  let title = (entry["title"] as? String)?.trimmed, !title.isEmpty,
                  let due = (entry["due"] as? String).flatMap(StudyDockBridge.date) else { return nil }
            return UpcomingItem(id: id, title: String(title.prefix(200)), subject: ((entry["subject"] as? String) ?? "").trimmed,
                                kind: ((entry["kind"] as? String) ?? "").trimmed.lowercased(), due: due, notes: max(0, (entry["notes"] as? Int) ?? 0))
        }
    }

    public static func encodeList(_ items: [UpcomingItem]) -> String {
        let list: [[String: Any]] = items.map {
            ["id": $0.id.uuidString, "title": $0.title, "subject": $0.subject, "kind": $0.kind, "due": StudyDockBridge.stamp($0.due), "notes": $0.notes]
        }
        let data = (try? JSONSerialization.data(withJSONObject: list, options: [.sortedKeys])) ?? Data("[]".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}

/// One suggestion for what to study or make next, from what's coming up in StudyDock.
public struct DeckAdvice: Identifiable, Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        /// No deck yet: make one, from StudyDock's notes when it has some.
        case make
        /// An unlinked deck looks like it's for this item.
        case link(UUID)
        /// The linked deck still has cards to learn.
        case study(UUID)
    }
    public var item: UpcomingItem
    public var action: Action
    /// How much this matters right now, from 0 to 1: the kind of work, how soon it is, and how
    /// ready you already are.
    public var weight: Double
    public var reason: String
    public var id: UUID { item.id }
}

/// Ranks what's coming up in StudyDock by how much a deck would help right now.
public enum Advisor {
    /// Tests count most, then quizzes, then projects. Homework isn't studied with flashcards.
    public static func kindWeight(_ kind: String) -> Double {
        switch kind.lowercased() {
        case "test", "exam", "final", "midterm": return 1
        case "quiz": return 0.7
        case "project": return 0.35
        default: return 0
        }
    }

    /// 1 for anything within a day, then falling off: about 0.5 at four days, 0.25 at ten.
    public static func urgency(days: Double) -> Double { 1 / (1 + max(0, days - 1) / 3) }

    /// Suggestions, most important first. Items more than `horizon` days out, already past,
    /// or homework are left out.
    public static func advise(_ items: [UpcomingItem], decks: [Deck], now: Date = Date(), horizon: Double = 30, limit: Int = 6) -> [DeckAdvice] {
        var used = Set<UUID>()
        let advice: [DeckAdvice] = items.sorted { $0.due < $1.due }.compactMap { item in
            let kind = kindWeight(item.kind)
            let days = item.due.timeIntervalSince(now) / 86400
            guard kind > 0, days > -0.04, days <= horizon else { return nil }
            let soon = urgency(days: days)
            let when = DayCount.phrase(until: item.due, now: now)
            if let deck = decks.first(where: { $0.studyDock?.matches(item.id) == true }) {
                let left = deck.cards.filter { $0.progress.mastery < .mastered }.count
                let need = deck.cards.isEmpty ? 1 : Double(left) / Double(deck.cards.count)
                let reason = deck.cards.isEmpty ? "\(item.kindTitle) \(when) · the deck has no cards yet"
                    : left == 0 ? "\(item.kindTitle) \(when) · all \(deck.cards.count) mastered, a quick review keeps it fresh"
                    : "\(item.kindTitle) \(when) · \(left) of \(deck.cards.count) cards still to learn"
                return DeckAdvice(item: item, action: .study(deck.id), weight: kind * soon * (0.2 + 0.8 * need), reason: reason)
            }
            if let deck = likelyDeck(for: item, in: decks, taken: used) {
                used.insert(deck.id)
                return DeckAdvice(item: item, action: .link(deck.id), weight: kind * soon * 0.9,
                                  reason: "\(item.kindTitle) \(when) · “\(deck.title)” looks like it's for this")
            }
            let source = item.notes >= 40 ? "StudyDock has notes to make cards from" : "no deck yet"
            return DeckAdvice(item: item, action: .make, weight: kind * soon, reason: "\(item.kindTitle) \(when) · \(source)")
        }
        return Array(advice.sorted { $0.weight != $1.weight ? $0.weight > $1.weight : $0.item.due < $1.item.due }.prefix(limit))
    }

    /// An unlinked deck in the same class whose title shares a word with the item's, or the only
    /// unlinked deck in that class. Class names match loosely ("Chem" is "Chemistry Honors").
    static func likelyDeck(for item: UpcomingItem, in decks: [Deck], taken: Set<UUID>) -> Deck? {
        guard !item.subject.isEmpty else { return nil }
        let candidates = decks.filter {
            $0.studyDock == nil && !taken.contains($0.id) && !$0.cards.isEmpty && ClassName.same($0.subject, item.subject)
        }
        let generic: Set<String> = ["quiz", "test", "exam", "unit", "chapter", "vocabulary", "vocab", "review", "final", "midterm", "deck", "cards"]
        let itemWords = Set(Coach.keywords(item.title)).subtracting(generic)
        let numbers = Set(item.title.split { !$0.isNumber }.map(String.init))
        if let match = candidates.first(where: { deck in
            let words = Set(Coach.keywords(deck.title)).subtracting(generic)
            let shared = !words.isDisjoint(with: itemWords)
            let sameNumber = !numbers.isEmpty && !numbers.isDisjoint(with: Set(deck.title.split { !$0.isNumber }.map(String.init)))
            return shared || sameNumber
        }) { return match }
        return candidates.count == 1 ? candidates[0] : nil
    }
}

/// "today", "tomorrow", "in 3 days".
public enum DayCount {
    public static func phrase(until date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        switch days {
        case ..<0: return "already past"
        case 0: return "today"
        case 1: return "tomorrow"
        default: return "in \(days) days"
        }
    }
}
