import Foundation

/// What separates a term from its definition on one line.
public enum TermSeparator: Hashable, Sendable {
    case automatic, tab, comma, dash, colon, equals, custom(String)
    public static let choices: [TermSeparator] = [.automatic, .tab, .dash, .colon, .equals, .comma]
    public var title: String {
        switch self {
        case .automatic: return "Detect"
        case .tab: return "Tab"
        case .comma: return "Comma"
        case .dash: return "Dash ( - )"
        case .colon: return "Colon"
        case .equals: return "Equals"
        case .custom(let text): return "“\(text)”"
        }
    }
    /// The strings this separator splits on, most specific first.
    var tokens: [String] {
        switch self {
        case .automatic: return []
        case .tab: return ["\t"]
        case .comma: return [","]
        case .dash: return [" — ", " – ", " - ", "—", "–"]
        case .colon: return [": ", ":"]
        case .equals: return [" = ", "="]
        case .custom(let text): return text.isEmpty ? [] : [text]
        }
    }
}

/// What separates one card from the next.
public enum CardSeparator: Hashable, Sendable {
    case newline, semicolon, blankLine, custom(String)
    public static let choices: [CardSeparator] = [.newline, .blankLine, .semicolon]
    public var title: String {
        switch self {
        case .newline: return "New line"
        case .semicolon: return "Semicolon"
        case .blankLine: return "Blank line"
        case .custom(let text): return "“\(text)”"
        }
    }
}

public struct ImportResult: Equatable, Sendable {
    public var cards: [Card]
    /// Non-empty chunks that had no separator, so no card was made from them.
    public var skipped: [String]
    public var separator: TermSeparator
    public init(cards: [Card], skipped: [String], separator: TermSeparator) { self.cards = cards; self.skipped = skipped; self.separator = separator }
}

/// Turns pasted text into cards. Handles tab-separated exports from other flashcard apps,
/// spreadsheets, and notes written as "term - definition" or "term: definition".
public enum CardImporter {
    private static let bullet = try! NSRegularExpression(pattern: #"^\s*(?:[-*•▪◦·]|\d{1,3}[.)])\s+"#)

    public static func parse(_ text: String, term: TermSeparator = .automatic, card: CardSeparator = .newline) -> ImportResult {
        let chunks = split(text, by: card).map(stripBullet).filter { !$0.isEmpty }
        let separator = term == .automatic ? detect(chunks) : term
        var cards: [Card] = [], skipped: [String] = []
        // Detecting also tries the other separators on lines the main one can't split, because notes
        // often mix "term - definition" with "term: definition". Commas are never a fallback.
        let fallback = term == .automatic ? [TermSeparator.tab, .dash, .colon, .equals].filter { $0 != separator }.flatMap(\.tokens) : []
        for chunk in chunks {
            if let (front, back) = cut(chunk, tokens: separator.tokens + fallback) { cards.append(Card(term: front, definition: back)) }
            else { skipped.append(chunk) }
        }
        return ImportResult(cards: cards, skipped: skipped, separator: separator)
    }

    /// Picks the separator that turns the most lines into cards. Commas only win when nothing else
    /// works, because definitions are full of them.
    /// Cards found in a StudyDock item's notes and file text. Stricter than `parse`: form blanks
    /// such as "Name: ____" or "Period: 3" are skipped, lines repeated on every page of a file count
    /// once, and a single match is treated as an ordinary note ("Chapter 5 - pages 100-120"), not
    /// a list of terms.
    public static func cards(inNotes text: String) -> [Card] {
        var seen = Set<String>()
        let cards = parse(text).cards.filter { card in
            card.term.count <= 80 && [card.term, card.definition].allSatisfy { side in side.contains(where: \.isLetter) }
                && seen.insert("\(card.term.lowercased())\u{1F}\(card.definition.lowercased())").inserted
        }
        return cards.count >= 2 ? cards : []
    }

    public static func detect(_ chunks: [String]) -> TermSeparator {
        let candidates: [TermSeparator] = [.tab, .dash, .colon, .equals]
        var best: (TermSeparator, Int) = (.tab, 0)
        for candidate in candidates {
            let hits = chunks.filter { cut($0, tokens: candidate.tokens) != nil }.count
            if hits > best.1 { best = (candidate, hits) }
        }
        if best.1 == 0 && chunks.contains(where: { $0.contains(",") }) { return .comma }
        return best.0
    }

    static func split(_ text: String, by separator: CardSeparator) -> [String] {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        switch separator {
        case .newline: return normalized.components(separatedBy: "\n")
        case .semicolon: return normalized.components(separatedBy: ";")
        case .blankLine:
            return normalized.components(separatedBy: "\n").split(whereSeparator: { $0.trimmed.isEmpty }).map { $0.joined(separator: "\n") }
        case .custom(let token): return token.isEmpty ? [normalized] : normalized.components(separatedBy: token)
        }
    }

    static func stripBullet(_ line: String) -> String {
        let range = NSRange(line.startIndex..., in: line)
        return bullet.stringByReplacingMatches(in: line, range: range, withTemplate: "").trimmed
    }

    static func cut(_ line: String, tokens: [String]) -> (String, String)? {
        for token in tokens {
            guard let range = line.range(of: token) else { continue }
            let front = String(line[..<range.lowerBound]).trimmed
            let back = String(line[range.upperBound...]).trimmed
            if !front.isEmpty && !back.isEmpty { return (front, back) }
        }
        return nil
    }

    /// Cards as text, one per line: the same format the importer reads, so decks round-trip.
    public static func export(_ cards: [Card], term: String = "\t", card: String = "\n") -> String {
        cards.filter { !$0.isBlank }.map { "\(flatten($0.term))\(term)\(flatten($0.definition))" }.joined(separator: card)
    }

    /// CSV with a header row, quoted so commas and line breaks survive.
    public static func csv(_ cards: [Card]) -> String {
        func quote(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return (["term,definition"] + cards.filter { !$0.isBlank }.map { "\(quote($0.term)),\(quote($0.definition))" }).joined(separator: "\n") + "\n"
    }

    /// Reads a CSV file (with or without a header row) into cards.
    public static func parseCSV(_ text: String) -> [Card] {
        var rows: [[String]] = [], row: [String] = [], field = "", quoted = false
        var iterator = text.makeIterator()
        var pending: Character?
        while let char = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if char == "\"" {
                    if let next = iterator.next() {
                        if next == "\"" { field.append("\"") } else { quoted = false; pending = next }
                    } else { quoted = false }
                } else { field.append(char) }
            } else if char == "\"" { quoted = true }
            else if char == "," { row.append(field); field = "" }
            else if char == "\n" || char == "\r\n" || char == "\r" { row.append(field); rows.append(row); row = []; field = "" }
            else { field.append(char) }
        }
        if !field.isEmpty || !row.isEmpty { row.append(field); rows.append(row) }
        if let first = rows.first, first.count >= 2, first[0].trimmed.lowercased() == "term" { rows.removeFirst() }
        return rows.compactMap { columns in
            guard columns.count >= 2 else { return nil }
            let card = Card(term: columns[0].trimmed, definition: columns[1].trimmed)
            return card.term.isEmpty && card.definition.isEmpty ? nil : card
        }
    }

    private static func flatten(_ s: String) -> String {
        s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ").trimmed
    }
}
