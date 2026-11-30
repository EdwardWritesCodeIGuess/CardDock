import Foundation

// MARK: Test

public enum TestKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case trueFalse, multipleChoice, written, matching
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .trueFalse: return "True or false"
        case .multipleChoice: return "Multiple choice"
        case .written: return "Written"
        case .matching: return "Matching"
        }
    }
}

public struct MatchPair: Equatable, Sendable {
    public var cardID: UUID
    public var prompt: String
    public var answer: String
}

public struct TestQuestion: Identifiable, Equatable, Sendable {
    public var id: Int
    public var kind: TestKind
    public var cardID: UUID?
    public var prompt: String
    public var answer: String
    /// Multiple choice options, or the matching answers in shuffled order.
    public var options: [String] = []
    /// True or false: the answer shown next to the prompt, and whether it is the real one.
    public var shown: String = ""
    public var shownIsTrue = true
    public var pairs: [MatchPair] = []
    public var points: Int { kind == .matching ? pairs.count : 1 }
}

public struct TestResponse: Equatable, Sendable {
    public var choice: Int?
    public var text = ""
    public var truth: Bool?
    /// Matching: index of the pair → index into `options`.
    public var matches: [Int: Int] = [:]
    public var overruled = false
    public init() {}
}

public struct TestScore: Equatable, Sendable {
    public var earned: Int
    public var possible: Int
    public var percent: Int { possible == 0 ? 0 : Int((Double(earned) / Double(possible) * 100).rounded()) }
}

public enum TestBuilder {
    /// Builds a test of `count` cards spread across the chosen kinds. Matching groups up to five
    /// cards into one question. Kinds that need other cards for wrong answers are skipped when the
    /// deck is too small for them.
    public static func build(_ cards: [Card], count: Int, kinds: Set<TestKind>, answerWith: Side = .definition, seed: UInt64 = UInt64.random(in: 0...UInt64.max)) -> [TestQuestion] {
        var rng = SeededGenerator(seed: seed)
        let usable = cards.filter { !$0.term.trimmed.isEmpty && !$0.definition.trimmed.isEmpty }
        let distinct = Set(usable.map { AnswerGrader.normalize($0.text(answerWith), foldAccents: true) }).count
        var allowed = TestKind.allCases.filter { kinds.contains($0) }
        if distinct < 2 { allowed.removeAll { $0 != .written } }
        if allowed.isEmpty { allowed = [.written] }
        let picked = Array(usable.shuffled(using: &rng).prefix(max(1, count)))

        // Split the picked cards into one group per kind, in order.
        var groups: [TestKind: [Card]] = [:]
        let share = picked.count / allowed.count, extra = picked.count % allowed.count
        var cursor = 0
        for (index, kind) in allowed.enumerated() {
            let size = share + (index < extra ? 1 : 0)
            groups[kind] = Array(picked[cursor..<cursor + size]); cursor += size
        }
        // A one-card matching question is pointless: fold it into another kind.
        if let lone = groups[.matching], lone.count == 1, let other = allowed.first(where: { $0 != .matching }) {
            groups[other, default: []] += lone; groups[.matching] = []
        }

        var questions: [TestQuestion] = []
        func add(_ q: TestQuestion) { var q = q; q.id = questions.count; questions.append(q) }
        for kind in allowed {
            for card in groups[kind] ?? [] where kind != .matching {
                let prompt = card.text(answerWith.other), answer = card.text(answerWith)
                var q = TestQuestion(id: 0, kind: kind, cardID: card.id, prompt: prompt, answer: answer)
                switch kind {
                case .trueFalse:
                    q.shownIsTrue = Bool.random(using: &rng)
                    q.shown = q.shownIsTrue ? answer : (distractors(for: card, in: usable, side: answerWith, count: 1, rng: &rng).first ?? answer)
                    if q.shown == answer { q.shownIsTrue = true }
                case .multipleChoice:
                    q.options = (distractors(for: card, in: usable, side: answerWith, count: 3, rng: &rng) + [answer]).shuffled(using: &rng)
                default: break
                }
                add(q)
            }
            if kind == .matching {
                let all = groups[.matching] ?? []
                for start in stride(from: 0, to: all.count, by: 5) {
                    let chunk = Array(all[start..<min(all.count, start + 5)])
                    var q = TestQuestion(id: 0, kind: .matching, cardID: nil, prompt: "", answer: "")
                    q.pairs = chunk.map { MatchPair(cardID: $0.id, prompt: $0.text(answerWith.other), answer: $0.text(answerWith)) }
                    q.options = q.pairs.map(\.answer).shuffled(using: &rng)
                    add(q)
                }
            }
        }
        return questions
    }

    public static func earned(_ q: TestQuestion, _ r: TestResponse) -> Int {
        switch q.kind {
        case .trueFalse: return r.truth == q.shownIsTrue ? 1 : 0
        case .multipleChoice: return r.choice.map { q.options.indices.contains($0) && q.options[$0] == q.answer } == true ? 1 : 0
        case .written: return r.overruled || AnswerGrader.grade(r.text, expected: q.answer).isRight ? 1 : 0
        case .matching:
            return q.pairs.indices.filter { index in
                r.matches[index].map { q.options.indices.contains($0) && q.options[$0] == q.pairs[index].answer } == true
            }.count
        }
    }

    public static func score(_ questions: [TestQuestion], _ responses: [Int: TestResponse]) -> TestScore {
        TestScore(earned: questions.reduce(0) { $0 + earned($1, responses[$1.id] ?? TestResponse()) },
                  possible: questions.reduce(0) { $0 + $1.points })
    }

    static func distractors(for card: Card, in cards: [Card], side: Side, count: Int, rng: inout SeededGenerator) -> [String] {
        var seen: Set<String> = [AnswerGrader.normalize(card.text(side), foldAccents: true)]
        var result: [String] = []
        for other in cards.shuffled(using: &rng) where other.id != card.id && result.count < count {
            if seen.insert(AnswerGrader.normalize(other.text(side), foldAccents: true)).inserted { result.append(other.text(side)) }
        }
        return result
    }
}

// MARK: Match

public struct MatchTile: Identifiable, Equatable, Sendable {
    public var id: Int
    public var cardID: UUID
    public var text: String
    public var side: Side
    public var matched = false
}

/// Pair every term with its definition as fast as you can. A wrong pair adds a one-second penalty.
public struct MatchGame: Sendable {
    public enum Outcome: Equatable, Sendable { case selected, deselected, matched, missed, ignored }
    public static let penaltySeconds = 1.0
    public private(set) var tiles: [MatchTile]
    public private(set) var selected: Int?
    public private(set) var penalty = 0.0
    public private(set) var misses = 0

    public init(cards: [Card], pairs: Int = 6, seed: UInt64 = UInt64.random(in: 0...UInt64.max)) {
        var rng = SeededGenerator(seed: seed)
        var seenTerms = Set<String>(), seenDefinitions = Set<String>()
        let chosen = cards.filter { !$0.term.trimmed.isEmpty && !$0.definition.trimmed.isEmpty }.shuffled(using: &rng).filter {
            // Duplicate texts would make two tiles look identical but only one of them correct.
            seenTerms.insert($0.term.trimmed.lowercased()).inserted && seenDefinitions.insert($0.definition.trimmed.lowercased()).inserted
        }.prefix(max(1, pairs))
        var tiles: [MatchTile] = []
        for card in chosen {
            tiles.append(MatchTile(id: tiles.count, cardID: card.id, text: card.term, side: .term))
            tiles.append(MatchTile(id: tiles.count, cardID: card.id, text: card.definition, side: .definition))
        }
        self.tiles = tiles.shuffled(using: &rng)
    }

    public var isFinished: Bool { !tiles.isEmpty && tiles.allSatisfy(\.matched) }
    public var pairCount: Int { tiles.count / 2 }

    @discardableResult
    public mutating func tap(_ id: Int) -> Outcome {
        guard let index = tiles.firstIndex(where: { $0.id == id }), !tiles[index].matched else { return .ignored }
        guard let first = selected else { selected = id; return .selected }
        if first == id { selected = nil; return .deselected }
        guard let other = tiles.firstIndex(where: { $0.id == first }) else { selected = id; return .selected }
        selected = nil
        if tiles[other].cardID == tiles[index].cardID && tiles[other].side != tiles[index].side {
            tiles[other].matched = true; tiles[index].matched = true
            return .matched
        }
        penalty += Self.penaltySeconds; misses += 1
        return .missed
    }
}
