import Foundation

/// Hints and explanations for Learn. Everything here works without AI. The app asks Apple
/// Intelligence for a richer hint or explanation when this Mac has it, and runs every AI hint
/// through `leaks` before showing it, so a hint never hands over the answer.
public enum Coach {
    // MARK: Words

    static let filler: Set<String> = [
        "the", "and", "for", "that", "with", "from", "into", "this", "its", "are", "was", "were", "has", "have", "had",
        "not", "but", "you", "your", "what", "which", "who", "whom", "when", "where", "how", "why", "can", "will",
        "they", "them", "their", "there", "then", "than", "also", "each", "other", "some", "any", "all", "one", "out",
        "off", "over", "under", "about", "onto", "upon", "very", "more", "most", "less", "such", "only", "own", "same",
        "too", "just", "does", "did", "been", "being", "use", "used", "uses", "like", "it's", "is", "of", "in", "on",
        "to", "a", "an", "or", "by", "as", "at", "be", "it"
    ]

    /// The words in `text` that carry its meaning: lowercased, accents folded, three letters or
    /// more, without filler, each once.
    public static func keywords(_ text: String) -> [String] {
        var seen = Set<String>()
        return words(text).filter { $0.count >= 3 && !filler.contains($0) && seen.insert($0).inserted }
    }

    static func words(_ text: String) -> [String] {
        AnswerGrader.normalize(text, foldAccents: true).split(separator: " ").map(String.init)
    }

    /// True when `word` is `key` or a form of it ("ships", "shipping", and "shipped" for "ship").
    static func same(_ word: String, _ key: String) -> Bool {
        if word == key { return true }
        if key.count <= 4 { return word.hasPrefix(key) && word.count <= key.count + 3 }
        let root = String(key.prefix(max(4, key.count - 2)))
        return word.hasPrefix(root) || (word.count >= 4 && key.hasPrefix(word))
    }

    /// True when `hint` gives `answer` away: the whole answer, or any of its key words when it has
    /// three or fewer, or more than a third of them when it's longer.
    public static func leaks(_ hint: String, answer: String) -> Bool {
        let given = words(hint)
        let padded = " " + given.joined(separator: " ") + " "
        for option in AnswerGrader.alternatives(answer) {
            let whole = AnswerGrader.normalize(option, foldAccents: true)
            if !whole.isEmpty && padded.contains(" \(whole) ") { return true }
        }
        let keys = keywords(answer)
        guard !keys.isEmpty else { return false }
        let used = keys.filter { key in given.contains { same($0, key) } }.count
        return keys.count <= 3 ? used > 0 : Double(used) / Double(keys.count) > 0.34
    }

    // MARK: Built-in hints

    /// Hints that need no AI, weakest first. None of them is the whole answer.
    /// 1. How long the answer is. 2. The first letter of each word. 3. About half of it.
    public static func builtInHints(for answer: String) -> [String] {
        let target = Spelling.target(answer)
        let parts = target.split(separator: " ").map(String.init)
        guard !parts.isEmpty else { return [] }
        var hints: [String] = [shape(parts)]
        if parts.count > 5 || target.count > 40 {
            hints.append("First letters: " + parts.map { "\($0.prefix(1))…" }.joined(separator: " "))
            if parts.count >= 4 { hints.append("It begins: “\(parts.prefix(parts.count / 2).joined(separator: " ")) …”") }
        } else {
            // A pattern with nothing hidden would be the answer itself.
            for every in [0, 2] {
                let shown = pattern(parts, revealEvery: every)
                if shown.contains("_") && !hints.contains(shown) { hints.append(shown) }
            }
        }
        return hints
    }

    static func shape(_ parts: [String]) -> String {
        let lengths = parts.map { $0.filter { $0.isLetter || $0.isNumber }.count }
        if parts.count == 1 { return "One word, \(lengths[0]) \(lengths[0] == 1 ? "letter" : "letters")." }
        if parts.count <= 4 { return "\(parts.count) words: \(list(lengths.map(String.init))) letters." }
        return "\(parts.count) words long."
    }

    /// "G _ _ _ _   a p _ a _ a _ u s": the first letter of each word, plus every `revealEvery`th
    /// letter when it's above 0. Spaces and punctuation always show.
    static func pattern(_ parts: [String], revealEvery: Int) -> String {
        parts.map { word in
            var index = 0
            return word.map { character -> String in
                guard character.isLetter || character.isNumber else { return String(character) }
                defer { index += 1 }
                let shown = index == 0 || (revealEvery > 0 && index % revealEvery == 0)
                return shown ? String(character) : "_"
            }.joined(separator: " ")
        }.joined(separator: "     ")
    }

    static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + ", and " + items.last!
        }
    }

    /// Which wrong options a "rule one out" hint should strike, in order: the ones least like the
    /// answer go first, so the last two standing are the hard choice.
    public static func ruleOutOrder(options: [String], answer: String) -> [Int] {
        let keys = Set(keywords(answer))
        func likeness(_ text: String) -> Int {
            let shared = keywords(text).filter { word in keys.contains { same(word, $0) } }.count
            return shared * 100 - abs(text.count - answer.count)
        }
        return options.indices.filter { options[$0] != answer }.sorted { likeness(options[$0]) < likeness(options[$1]) }
    }

    // MARK: Why it's wrong

    /// The card a wrong answer really belongs to, when it's another card's answer.
    public static func confusedCard(given: String, question: LearnQuestion, answerWith: Side, cards: [Card]) -> Card? {
        let text = given.trimmed
        guard !text.isEmpty else { return nil }
        return cards.first { $0.id != question.cardID && AnswerGrader.grade(text, expected: $0.text(answerWith)) == .correct }
            ?? cards.first { $0.id != question.cardID && AnswerGrader.grade(text, expected: $0.text(answerWith)).isRight }
    }

    /// A short note on why an answer was wrong that is always true, or nil when nothing certain
    /// can be said (Apple Intelligence may still explain it).
    public static func whyWrong(given: String, question: LearnQuestion, answerWith: Side, cards: [Card]) -> String? {
        let text = given.trimmed
        guard !text.isEmpty else { return nil }
        if let other = confusedCard(given: text, question: question, answerWith: answerWith, cards: cards) {
            switch answerWith {
            case .definition:
                return "“\(clip(other.definition))” is what \(clip(other.term, 40)) means, not \(clip(question.prompt, 40)). The two are easy to mix up."
            case .term:
                return "\(clip(other.term, 40)) is a different card: it means “\(clip(other.definition))”."
            }
        }
        let typed = AnswerGrader.normalize(text, foldAccents: true)
        let options = AnswerGrader.alternatives(question.answer).map { AnswerGrader.normalize($0, foldAccents: true) }
        if let closest = options.min(by: { AnswerGrader.distance(typed, $0, limit: 99) < AnswerGrader.distance(typed, $1, limit: 99) }), closest.count >= 4 {
            let off = AnswerGrader.distance(typed, closest, limit: 99)
            if off <= max(2, closest.count / 3) {
                return "Close, but the spelling is off by \(off) \(off == 1 ? "letter" : "letters"). Compare what you wrote with the answer letter by letter."
            }
        }
        let wanted = keywords(question.answer)
        guard wanted.count >= 2 else { return nil }
        let given = keywords(text)
        let had = wanted.filter { key in given.contains { same($0, key) } }
        let left = wanted.filter { !had.contains($0) }
        if !had.isEmpty && !left.isEmpty {
            return "You had part of it (\(list(had.prefix(3).map { "“\($0)”" }))), but the answer also needs \(list(left.prefix(3).map { "“\($0)”" }))."
        }
        return nil
    }

    static func clip(_ text: String, _ limit: Int = 90) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmed
        return flat.count <= limit ? flat : String(flat.prefix(limit - 1)).trimmed + "…"
    }

    // MARK: AI output

    /// Cleans up a model's reply: no "Hint:" label, wrapping quotes, or extra lines, at most a few sentences.
    public static func tidy(_ text: String, limit: Int = 320) -> String {
        var result = text.trimmed
        for label in ["hint:", "clue:", "explanation:", "tip:"] where result.lowercased().hasPrefix(label) {
            result = String(result.dropFirst(label.count)).trimmed
        }
        result = result.split(whereSeparator: \.isNewline).map { String($0).trimmed }.filter { !$0.isEmpty }.joined(separator: " ")
        if result.count > 2, let first = result.first, let last = result.last, "\"“'".contains(first), "\"”'".contains(last) {
            result = String(result.dropFirst().dropLast()).trimmed
        }
        result = result.replacingOccurrences(of: "**", with: "")
        guard result.count > limit else { return result }
        let cut = String(result.prefix(limit))
        if let end = cut.lastIndex(where: { ".!?".contains($0) }) { return String(cut[...end]) }
        return cut.trimmed + "…"
    }
}
