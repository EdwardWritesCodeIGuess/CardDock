import Foundation

public struct LearnQuestion: Equatable, Sendable {
    public enum Format: Equatable, Sendable { case choice([String]), written }
    public var cardID: UUID
    public var prompt: String
    public var answer: String
    public var format: Format
    public var isWritten: Bool { format == .written }
}

/// Why Learn is showing a card you've already seen, so it can say so.
public enum Redeal: Equatable, Sendable {
    /// You missed it earlier in this round, so it's back for another try.
    case missedEarlier
    /// You missed it last round.
    case missedLastRound
    /// You picked it out of a list; now it's asked as a typed answer.
    case nowTyped
}

/// Adaptive study in short rounds. Each card is first asked as multiple choice; once you pick the
/// right answer it comes back as a typed question. A card is done for the session when you type it
/// correctly. Misses are asked again later in the same round.
public struct LearnSession: Sendable {
    public let answerWith: Side
    public let roundSize: Int
    public private(set) var roundNumber = 0
    public private(set) var queue: [UUID] = []
    public private(set) var roundCorrect = 0
    public private(set) var roundAsked = 0
    private var order: [UUID]
    private var stage: [UUID: Int] = [:]          // 0 = multiple choice, 1 = typed, 2 = done
    private var requeued: Set<UUID> = []
    private var lastRound: [UUID] = []
    private var seenThisRound: [UUID: Int] = [:]
    private var carried: Set<UUID> = []
    private var missed: Set<UUID> = []
    private var choiceRight: Set<UUID> = []
    private let cards: [UUID: Card]
    private var rng: SeededGenerator

    public init(cards: [Card], answerWith: Side = .definition, roundSize: Int = 7, seed: UInt64 = UInt64.random(in: 0...UInt64.max)) {
        let usable = cards.filter { !$0.term.trimmed.isEmpty && !$0.definition.trimmed.isEmpty }
        self.answerWith = answerWith; self.roundSize = max(1, roundSize)
        rng = SeededGenerator(seed: seed)
        self.cards = Dictionary(usable.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        // Weakest cards first, then a shuffle so sessions don't feel identical.
        order = usable.shuffled(using: &rng).sorted { $0.progress.mastery < $1.progress.mastery }.map(\.id)
        let choicesPossible = Set(usable.map { AnswerGrader.normalize($0.text(answerWith), foldAccents: true) }).count >= 2
        for card in usable {
            stage[card.id] = (!choicesPossible || card.progress.mastery >= .familiar) ? 1 : 0
        }
    }

    public var total: Int { order.count }
    public var done: Int { stage.values.filter { $0 >= 2 }.count }
    /// Cards answered correctly at least once this session (on the way to done).
    public var halfway: Int { stage.values.filter { $0 == 1 }.count }
    public var isFinished: Bool { done == total }
    public var roundOver: Bool { queue.isEmpty }

    /// Starts the next round: unfinished cards from the last round, topped up with new ones.
    public mutating func startRound() {
        guard !isFinished else { queue = []; return }
        roundNumber += 1; roundCorrect = 0; roundAsked = 0; requeued = []; seenThisRound = [:]
        var next = lastRound.filter { (stage[$0] ?? 2) < 2 }
        carried = Set(next)
        for id in order where next.count < roundSize && (stage[id] ?? 2) < 2 && !next.contains(id) { next.append(id) }
        queue = next; lastRound = next
    }

    public mutating func current() -> LearnQuestion? {
        guard let id = queue.first, let card = cards[id] else { return nil }
        let prompt = card.text(answerWith.other), answer = card.text(answerWith)
        if stage[id] == 0 { return LearnQuestion(cardID: id, prompt: prompt, answer: answer, format: .choice(choices(for: card))) }
        return LearnQuestion(cardID: id, prompt: prompt, answer: answer, format: .written)
    }

    public mutating func answer(_ question: LearnQuestion, correct: Bool) {
        guard queue.first == question.cardID else { return }
        queue.removeFirst()
        roundAsked += 1
        let id = question.cardID
        seenThisRound[id, default: 0] += 1
        if correct {
            roundCorrect += 1
            stage[id] = min(2, (stage[id] ?? 0) + 1)
            if !question.isWritten { choiceRight.insert(id) }
            missed.remove(id)   // Only a card whose latest answer was wrong counts as missed.
        } else {
            missed.insert(id)
            stage[id] = max(0, (stage[id] ?? 0) - (question.isWritten ? 0 : 1))
            if !requeued.contains(id) { requeued.insert(id); queue.append(id) }
        }
    }

    /// Lets "I was right" undo a wrong typed answer.
    public mutating func overrule(_ question: LearnQuestion) {
        let id = question.cardID
        if let index = queue.lastIndex(of: id), requeued.contains(id) { queue.remove(at: index); requeued.remove(id) }
        roundCorrect += 1
        stage[id] = 2
        missed.remove(id)
    }

    /// Why this card is being shown again, or nil the first time you see it.
    public func redeal(for id: UUID) -> Redeal? {
        if (seenThisRound[id] ?? 0) > 0 { return .missedEarlier }
        if carried.contains(id) && missed.contains(id) { return .missedLastRound }
        if stage[id] == 1 && choiceRight.contains(id) { return .nowTyped }
        return nil
    }

    private mutating func choices(for card: Card) -> [String] {
        let answer = card.text(answerWith)
        var seen: Set<String> = [AnswerGrader.normalize(answer, foldAccents: true)]
        var distractors: [String] = []
        // Prefer answers of a similar length so the right one doesn't stand out.
        let others = cards.values.filter { $0.id != card.id }.shuffled(using: &rng)
            .sorted { abs($0.text(answerWith).count - answer.count) < abs($1.text(answerWith).count - answer.count) }
        for other in others where distractors.count < 3 {
            let text = other.text(answerWith)
            if seen.insert(AnswerGrader.normalize(text, foldAccents: true)).inserted { distractors.append(text) }
        }
        return (distractors + [answer]).shuffled(using: &rng)
    }
}
