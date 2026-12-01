import Foundation

// MARK: Spell

/// Strict checks for Spell mode, where the spelling itself is the point. Case, punctuation, extra
/// spaces, and anything in parentheses still don't matter, but every letter and accent does.
public enum Spelling {
    /// What Spell asks you to type for an answer: its first alternative, without notes in parentheses.
    public static func target(_ answer: String) -> String {
        let first = AnswerGrader.alternatives(answer).first ?? answer
        return AnswerGrader.stripParentheses(first).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func key(_ text: String) -> String {
        let lowered = AnswerGrader.stripParentheses(text).lowercased().replacingOccurrences(of: "’", with: "'")
        let kept = lowered.map { $0.isLetter || $0.isNumber || $0 == "'" ? $0 : " " }
        return String(kept).split(separator: " ").joined(separator: " ")
    }

    /// True when the typed text spells the answer, or any of its alternatives, exactly.
    public static func isExact(_ typed: String, answer: String) -> Bool {
        let given = key(typed)
        guard !given.isEmpty else { return false }
        return AnswerGrader.alternatives(answer).contains { key($0) == given }
    }

    public enum Mark: Equatable, Sendable {
        /// A letter of the answer you typed correctly.
        case right(Character)
        /// A letter of the answer you left out or got wrong.
        case missed(Character)
        /// A letter you typed that isn't in the answer.
        case extra(Character)
    }

    /// The answer letter by letter, marked against what you typed (a longest-common-subsequence
    /// alignment, ignoring case). Used to show exactly where a spelling went wrong.
    public static func compare(_ typed: String, to answer: String) -> [Mark] {
        let a = Array(answer.prefix(200)), t = Array(typed.trimmed.prefix(200))
        let al = a.map { Character($0.lowercased()) }, tl = t.map { Character($0.lowercased()) }
        var table = Array(repeating: Array(repeating: 0, count: t.count + 1), count: a.count + 1)
        if !a.isEmpty && !t.isEmpty {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: t.count - 1, through: 0, by: -1) {
                    table[i][j] = al[i] == tl[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
        var marks: [Mark] = [], i = 0, j = 0
        while i < a.count || j < t.count {
            if i < a.count && j < t.count && al[i] == tl[j] { marks.append(.right(a[i])); i += 1; j += 1 }
            else if j < t.count && (i == a.count || table[i][j + 1] >= table[i + 1][j]) { marks.append(.extra(t[j])); j += 1 }
            else { marks.append(.missed(a[i])); i += 1 }
        }
        return marks
    }
}

/// Spell mode: hear a card's answer read aloud, see the other side as a hint, and type it. A
/// misspelled card comes back at the end until you spell it right once.
public struct SpellSession: Sendable {
    public enum Result: Equatable, Sendable {
        case correct
        case misspelled([Spelling.Mark])
    }

    /// The side you type (and hear).
    public let spell: Side
    public private(set) var queue: [UUID]
    public private(set) var spelled: Set<UUID> = []
    /// Cards misspelled at least once, in the order they were missed.
    public private(set) var missed: [UUID] = []
    public private(set) var asked = 0
    public private(set) var firstTry = 0
    private var tried: Set<UUID> = []
    private let cards: [UUID: Card]

    public init(cards: [Card], spell: Side = .term, seed: UInt64 = UInt64.random(in: 0...UInt64.max)) {
        let usable = cards.filter { !Spelling.key($0.text(spell)).isEmpty && !$0.text(spell.other).trimmed.isEmpty }
        var rng = SeededGenerator(seed: seed)
        self.spell = spell
        self.cards = Dictionary(usable.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        queue = usable.shuffled(using: &rng).sorted { $0.progress.mastery < $1.progress.mastery }.map(\.id)
    }

    public var total: Int { cards.count }
    public var isFinished: Bool { queue.isEmpty }
    public var current: Card? { queue.first.flatMap { cards[$0] } }
    /// What to type for the current card.
    public var target: String? { current.map { Spelling.target($0.text(spell)) } }

    public mutating func answer(_ typed: String) -> Result {
        guard let card = current else { return .correct }
        asked += 1
        let firstTime = tried.insert(card.id).inserted
        if Spelling.isExact(typed, answer: card.text(spell)) {
            queue.removeFirst()
            spelled.insert(card.id)
            if firstTime { firstTry += 1 }
            return .correct
        }
        if !missed.contains(card.id) { missed.append(card.id) }
        queue.append(queue.removeFirst())
        return .misspelled(Spelling.compare(typed, to: Spelling.target(card.text(spell))))
    }
}

// MARK: Drop

/// Drop: cards fall down the screen and you type each answer before the card lands. Every five
/// cleared cards the level goes up and cards fall faster and more often. Three landings end the
/// game. Positions are fractions of the play area (0 at the top, 1 at the bottom).
public struct DropGame: Sendable {
    public struct Drop: Identifiable, Equatable, Sendable {
        public let id: UUID
        public let cardID: UUID
        public let prompt: String
        public let answer: String
        /// Horizontal center, 0...1.
        public let x: Double
        /// How far it has fallen, 0...1.
        public var y: Double
        /// Play-area heights per second.
        public let speed: Double
    }

    public enum Event: Equatable, Sendable {
        case cleared(Drop, points: Int)
        case landed(Drop)
        case levelUp(Int)
        case over
    }

    public static let lives = 3
    public static let perLevel = 5

    public let answerWith: Side
    public private(set) var drops: [Drop] = []
    public private(set) var score = 0
    public private(set) var lives = DropGame.lives
    public private(set) var level = 1
    public private(set) var cleared = 0
    /// Cards that landed, in order, without repeats.
    public private(set) var missed: [UUID] = []
    public private(set) var elapsed: Double = 0
    private var upcoming: [UUID] = []
    private var spawnIn: Double = 0
    private let cards: [UUID: Card]
    private let order: [UUID]
    private var rng: SeededGenerator

    public init(cards: [Card], answerWith: Side = .definition, seed: UInt64 = UInt64.random(in: 0...UInt64.max)) {
        let usable = cards.filter { !$0.term.trimmed.isEmpty && !$0.definition.trimmed.isEmpty }
        self.answerWith = answerWith
        self.cards = Dictionary(usable.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        rng = SeededGenerator(seed: seed)
        order = usable.map(\.id)
    }

    public var isOver: Bool { lives <= 0 }
    public var isEmpty: Bool { cards.isEmpty }
    /// Seconds a card takes to fall the whole way at this level.
    public var fallTime: Double { max(4.5, 12 - 1.2 * Double(level - 1)) }
    var spawnGap: Double { max(1.4, 4.6 - 0.45 * Double(level - 1)) }
    var maxDrops: Int { min(4, 1 + level / 2) }

    /// Moves time forward. Returns what happened, in order.
    public mutating func tick(_ seconds: Double) -> [Event] {
        guard !isOver, !cards.isEmpty, seconds > 0 else { return [] }
        let dt = min(seconds, 0.25)   // A long pause (sleep, a stall) shouldn't drop everything at once.
        elapsed += dt
        var events: [Event] = []
        for index in drops.indices { drops[index].y += drops[index].speed * dt }
        for drop in drops where drop.y >= 1 {
            drops.removeAll { $0.id == drop.id }
            lives -= 1
            if !missed.contains(drop.cardID) { missed.append(drop.cardID) }
            upcoming.insert(drop.cardID, at: min(2, upcoming.count))   // You'll see it again soon.
            events.append(.landed(drop))
            if isOver { drops = []; events.append(.over); return events }
        }
        spawnIn -= dt
        if spawnIn <= 0 || drops.isEmpty {
            if drops.count < maxDrops { spawn() }
            spawnIn = spawnGap
        }
        return events
    }

    /// Clears the lowest falling card that `typed` answers, if any.
    public mutating func submit(_ typed: String) -> [Event] {
        guard !isOver else { return [] }
        let hits = drops.filter { AnswerGrader.grade(typed, expected: $0.answer).isRight }
        guard let hit = hits.max(by: { $0.y < $1.y }) else { return [] }
        return clear(hit)
    }

    /// The card `typed` answers exactly, so it can be cleared without pressing Return.
    public func exactMatch(_ typed: String) -> Drop? {
        drops.filter { AnswerGrader.grade(typed, expected: $0.answer) == .correct }.max(by: { $0.y < $1.y })
    }

    private mutating func clear(_ drop: Drop) -> [Event] {
        drops.removeAll { $0.id == drop.id }
        let points = 10 * level + Int(((1 - drop.y) * 10).rounded())
        score += points
        cleared += 1
        var events: [Event] = [.cleared(drop, points: points)]
        if cleared % Self.perLevel == 0 {
            level += 1
            events.append(.levelUp(level))
        }
        if drops.isEmpty { spawnIn = min(spawnIn, 0.6) }
        return events
    }

    private mutating func spawn() {
        if upcoming.isEmpty { upcoming = order.shuffled(using: &rng) }
        // Skip a card that's already falling when there's another choice.
        let falling = Set(drops.map(\.cardID))
        let index = upcoming.firstIndex { !falling.contains($0) } ?? 0
        let id = upcoming.remove(at: index)
        guard let card = cards[id] else { return }
        // Keep new cards away from ones still near the top.
        var x = 0.5
        for _ in 0..<8 {
            x = Double.random(in: 0.18...0.82, using: &rng)
            if !drops.contains(where: { $0.y < 0.35 && abs($0.x - x) < 0.28 }) { break }
        }
        drops.append(Drop(id: UUID(), cardID: id, prompt: card.text(answerWith.other), answer: card.text(answerWith),
                          x: x, y: 0, speed: 1 / fallTime))
    }
}

// MARK: Today's cards

extension Deck {
    /// What "Study today's cards" covers on a deck linked to a StudyDock quiz or test: the daily
    /// goal's worth of the weakest unmastered cards, plus mastered cards due for review.
    public func todaysCards(now: Date = Date(), calendar: Calendar = .current) -> [Card] {
        guard let goal = dailyGoal(now: now, calendar: calendar), goal > 0 || cards.contains(where: { $0.progress.mastery == .mastered && $0.progress.isDue(at: now) }) else { return [] }
        let learning = cards.filter { $0.progress.mastery < .mastered }
            .sorted { ($0.progress.mastery, $0.progress.lastStudied ?? .distantPast) < ($1.progress.mastery, $1.progress.lastStudied ?? .distantPast) }
        let reviews = cards.filter { $0.progress.mastery == .mastered && $0.progress.isDue(at: now) }
        return Array(learning.prefix(goal)) + reviews
    }
}
