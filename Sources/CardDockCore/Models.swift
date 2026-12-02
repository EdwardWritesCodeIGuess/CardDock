import Foundation

/// How well a card is known, from never studied to mastered.
public enum Mastery: Int, Codable, CaseIterable, Comparable, Sendable {
    case new = 0, learning = 1, familiar = 2, mastered = 3
    public static func < (a: Mastery, b: Mastery) -> Bool { a.rawValue < b.rawValue }
    public var title: String {
        switch self {
        case .new: return "Not studied"
        case .learning: return "Still learning"
        case .familiar: return "Almost there"
        case .mastered: return "Mastered"
        }
    }
}

/// Long-term memory for one card. Learn and Test update it; Flashcards' "know it" sorting does too.
public struct CardProgress: Codable, Hashable, Sendable {
    public var mastery: Mastery = .new
    public var correct = 0
    public var missed = 0
    public var lastStudied: Date?
    public var nextReview: Date?
    public init() {}

    /// Days until the next review after each level. Shortened when a test is close.
    static let intervals: [Mastery: Double] = [.new: 0, .learning: 0, .familiar: 1, .mastered: 4]

    public mutating func record(correct right: Bool, written: Bool, at now: Date = Date(), testDate: Date? = nil) {
        lastStudied = now
        if right {
            correct += 1
            // Recognising an answer (multiple choice, "I know it") can lift a card to "almost there".
            // Only typing it from memory after that masters it.
            if written { mastery = mastery >= .learning ? .mastered : .familiar }
            else { mastery = max(mastery, min(.familiar, Mastery(rawValue: min(3, mastery.rawValue + 1))!)) }
        } else {
            missed += 1
            mastery = max(.learning, Mastery(rawValue: max(0, mastery.rawValue - 1))!)
        }
        var days = Self.intervals[mastery] ?? 0
        if mastery == .mastered { days = Double(min(14, 4 * max(1, correct - missed))) }
        if let testDate, testDate > now {
            // Keep at least one review between now and the test.
            let untilTest = testDate.timeIntervalSince(now) / 86400
            days = min(days, max(0, untilTest / 2))
        }
        nextReview = now.addingTimeInterval(days * 86400)
    }

    public func isDue(at now: Date = Date()) -> Bool { mastery < .mastered || (nextReview ?? .distantPast) <= now }
}

public struct Card: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var term: String
    public var definition: String
    public var starred: Bool
    public var progress: CardProgress
    public init(id: UUID = UUID(), term: String, definition: String, starred: Bool = false) {
        self.id = id; self.term = term; self.definition = definition; self.starred = starred; progress = CardProgress()
    }
    public var isBlank: Bool { term.trimmed.isEmpty && definition.trimmed.isEmpty }
}

/// Which side of a card a question shows, and which side you answer with.
public enum Side: String, Codable, CaseIterable, Identifiable, Sendable {
    case term, definition
    public var id: String { rawValue }
    public var other: Side { self == .term ? .definition : .term }
    public var title: String { rawValue.capitalized }
}

extension Card {
    public func text(_ side: Side) -> String { side == .term ? term : definition }
}

/// The StudyDock item a deck is studied for, usually a quiz or test.
public struct StudyDockLink: Codable, Equatable, Sendable {
    public var taskID: UUID
    public var title: String
    public var subject: String
    public var kind: String
    public var due: Date?
    /// Review sessions this deck added to StudyDock. "Study Flashcards" on those opens this deck too.
    public var sessionIDs: [UUID]
    public init(taskID: UUID, title: String, subject: String = "", kind: String = "test", due: Date? = nil, sessionIDs: [UUID] = []) {
        self.taskID = taskID; self.title = title; self.subject = subject; self.kind = kind; self.due = due; self.sessionIDs = sessionIDs
    }
    public func matches(_ id: UUID) -> Bool { taskID == id || sessionIDs.contains(id) }
    public var kindTitle: String { kind.isEmpty ? "Schoolwork" : kind.capitalized }
}

public struct Deck: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var subject: String
    public var summary: String
    public var cards: [Card]
    public var studyDock: StudyDockLink?
    public var createdAt: Date
    public var updatedAt: Date
    public var lastStudied: Date?
    public var bestMatchTime: Double?
    public var bestDropScore: Int?
    public var studySeconds: Int
    /// Your fastest Match games on this deck. Nil in libraries saved before the leaderboard.
    public var matchRuns: [MatchRun]?
    /// Pictures kept beside the deck editor for reference, like a periodic table.
    public var references: [ReferenceImage]?

    public init(id: UUID = UUID(), title: String, subject: String = "", summary: String = "", cards: [Card] = [], studyDock: StudyDockLink? = nil, now: Date = Date()) {
        self.id = id; self.title = title; self.subject = subject; self.summary = summary; self.cards = cards
        self.studyDock = studyDock; createdAt = now; updatedAt = now; studySeconds = 0
    }

    public func count(_ mastery: Mastery) -> Int { cards.filter { $0.progress.mastery == mastery }.count }
    public var masteredFraction: Double { cards.isEmpty ? 0 : Double(count(.mastered)) / Double(cards.count) }
    public var testDate: Date? { studyDock?.due }
    public func dueCards(at now: Date = Date()) -> [Card] { cards.filter { $0.progress.isDue(at: now) } }
    public var deepLink: URL { URL(string: "carddock://deck/\(id.uuidString)")! }

    /// Cards to study each day so everything is mastered by the linked test, or nil without one.
    public func dailyGoal(now: Date = Date(), calendar: Calendar = .current) -> Int? {
        guard let due = testDate, due > now else { return nil }
        let left = cards.filter { $0.progress.mastery < .mastered }.count
        guard left > 0 else { return 0 }
        let days = max(1, calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).day ?? 1)
        return Int((Double(left) / Double(days)).rounded(.up))
    }
}

/// One finished game of Match, kept for the deck's personal leaderboard.
public struct MatchRun: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var time: Double
    /// Wrong pairs, each already counted in `time` as a second. Nil for a best time saved before
    /// the leaderboard existed.
    public var misses: Int?
    public var pairs: Int?
    public var date: Date?
    public init(id: UUID = UUID(), time: Double, misses: Int?, pairs: Int?, date: Date?) {
        self.id = id; self.time = time; self.misses = misses; self.pairs = pairs; self.date = date
    }
}

extension Deck {
    public static let leaderboardSize = 10

    /// Your best Match games on this deck, fastest first. A best time saved before the leaderboard
    /// existed is kept as its first entry.
    public var matchLeaderboard: [MatchRun] {
        if let runs = matchRuns, !runs.isEmpty { return runs.sorted(by: Self.faster) }
        guard let best = bestMatchTime else { return [] }
        return [MatchRun(id: UUID(uuidString: "00000000-0000-0000-0000-00000000BE57")!, time: best, misses: nil, pairs: nil, date: nil)]
    }

    /// Adds a finished game. Returns its place on the board (1 is fastest), or nil when it was
    /// slower than all of the top ten.
    @discardableResult
    public mutating func addMatchRun(_ run: MatchRun) -> Int? {
        let board = Array((matchLeaderboard + [run]).sorted(by: Self.faster).prefix(Self.leaderboardSize))
        matchRuns = board
        bestMatchTime = board.first?.time
        return board.firstIndex { $0.id == run.id }.map { $0 + 1 }
    }

    /// Faster first; a tie goes to the game played first.
    static func faster(_ a: MatchRun, _ b: MatchRun) -> Bool {
        a.time != b.time ? a.time < b.time : (a.date ?? .distantPast) < (b.date ?? .distantPast)
    }
}

/// A picture saved with a deck. The file lives in CardDock's References folder.
public struct ReferenceImage: Codable, Identifiable, Equatable, Hashable, Sendable {
    public var id: UUID
    /// The original file name, shown as a caption.
    public var name: String
    /// The stored file's name inside the References folder.
    public var file: String
    public init(id: UUID = UUID(), name: String, file: String) { self.id = id; self.name = name; self.file = file }
}

public enum StudyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case flashcards, learn, test, match, spell, drop
    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var symbol: String {
        switch self {
        case .flashcards: return "rectangle.on.rectangle.angled"
        case .learn: return "brain.head.profile"
        case .test: return "doc.text.magnifyingglass"
        case .match: return "square.grid.3x2"
        case .spell: return "character.cursor.ibeam"
        case .drop: return "arrow.down.to.line.compact"
        }
    }
    /// Match needs two cards to pair; every other mode works with one.
    public var minimumCards: Int { self == .match ? 2 : 1 }
    public var blurb: String {
        switch self {
        case .flashcards: return "Flip through cards and sort the ones you know."
        case .learn: return "Multiple choice first, then type answers until each card sticks."
        case .test: return "A graded practice test built from your cards."
        case .match: return "Race the clock to pair every term with its definition."
        case .spell: return "Hear each answer read aloud and type it, letter for letter."
        case .drop: return "Type each answer before its card hits the bottom. It speeds up as you go."
        }
    }
}

public struct StudyRecord: Codable, Identifiable, Sendable {
    public var id: UUID
    public var deckID: UUID
    public var mode: StudyMode
    public var seconds: Int
    public var correct: Int
    public var total: Int
    public var finishedAt: Date
    public init(id: UUID = UUID(), deckID: UUID, mode: StudyMode, seconds: Int, correct: Int = 0, total: Int = 0, finishedAt: Date = Date()) {
        self.id = id; self.deckID = deckID; self.mode = mode; self.seconds = seconds; self.correct = correct; self.total = total; self.finishedAt = finishedAt
    }
}

public struct LibrarySnapshot: Codable, Sendable {
    public var version = 1
    public var decks: [Deck] = []
    public var history: [StudyRecord] = []
    public init() {}
}

public enum LibraryFile {
    public static func read(from url: URL) throws -> LibrarySnapshot {
        guard FileManager.default.fileExists(atPath: url.path) else { return LibrarySnapshot() }
        let decoder = JSONDecoder()
        let snapshot = try decoder.decode(LibrarySnapshot.self, from: Data(contentsOf: url))
        guard snapshot.version == 1 else { throw CocoaError(.coderReadCorrupt) }
        return snapshot
    }
    public static func write(_ snapshot: LibrarySnapshot, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(snapshot).write(to: url, options: .atomic)
    }
}

/// Study streak in days, counting today if you studied today, otherwise ending yesterday.
public enum Streak {
    public static func days(_ history: [StudyRecord], now: Date = Date(), calendar: Calendar = .current) -> Int {
        let days = Set(history.map { calendar.startOfDay(for: $0.finishedAt) })
        var cursor = calendar.startOfDay(for: now)
        if !days.contains(cursor) { cursor = calendar.date(byAdding: .day, value: -1, to: cursor) ?? cursor }
        var count = 0
        while days.contains(cursor) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return count
    }
}

/// Deterministic shuffling so tests and checks are repeatable. SplitMix64.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
