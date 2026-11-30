import Foundation

public enum Grade: Equatable, Sendable {
    case correct
    /// Counted as right, with a note such as a missing accent or a small typo.
    case close(String)
    case wrong
    public var isRight: Bool { self != .wrong }
}

/// Forgiving checks for typed answers. Case, punctuation, extra spaces, leading articles, and
/// anything in parentheses never matter. Accents and one-letter typos count, with a note.
/// Answers listing alternatives ("big; large", "big / large") accept any one of them.
public enum AnswerGrader {
    public static func grade(_ answer: String, expected: String) -> Grade {
        let given = normalize(answer, foldAccents: false)
        guard !given.isEmpty else { return .wrong }
        let options = alternatives(expected)
        if options.contains(where: { normalize($0, foldAccents: false) == given }) { return .correct }
        if normalize(stripParentheses(expected), foldAccents: false) == given { return .correct }
        let folded = normalize(answer, foldAccents: true)
        if let match = options.first(where: { normalize($0, foldAccents: true) == folded }) {
            return .close("Check the accents: \(match.trimmed)")
        }
        for option in options {
            let target = normalize(option, foldAccents: true)
            let allowed = target.count >= 12 ? 2 : target.count >= 6 ? 1 : 0
            if allowed > 0 && distance(folded, target, limit: allowed) <= allowed { return .close("Watch the spelling: \(option.trimmed)") }
        }
        return .wrong
    }

    static func alternatives(_ expected: String) -> [String] {
        var parts = [expected]
        for token in [";", " / ", "/"] where expected.contains(token) {
            parts = expected.components(separatedBy: token)
            break
        }
        return parts.map(\.trimmed).filter { !$0.isEmpty } + [expected]
    }

    static func stripParentheses(_ s: String) -> String {
        s.replacingOccurrences(of: #"\([^)]*\)"#, with: " ", options: .regularExpression)
    }

    public static func normalize(_ s: String, foldAccents: Bool) -> String {
        var text = stripParentheses(s).lowercased()
        if foldAccents { text = text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil) }
        text = text.replacingOccurrences(of: "’", with: "'")
        let kept = text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) || $0 == "'" ? Character($0) : " " }
        var words = String(kept).split(separator: " ").map(String.init)
        if words.count > 1, ["a", "an", "the", "to", "el", "la", "los", "las", "le", "les", "un", "une", "der", "die", "das"].contains(words[0]) {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    /// Levenshtein distance, giving up early once it passes `limit`.
    static func distance(_ a: String, _ b: String, limit: Int) -> Int {
        let a = Array(a), b = Array(b)
        if abs(a.count - b.count) > limit { return limit + 1 }
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            var best = current[0]
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                best = min(best, current[j])
            }
            if best > limit { return limit + 1 }
            previous = current
        }
        return previous[b.count]
    }
}
