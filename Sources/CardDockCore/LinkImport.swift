import Foundation

/// The kind of site a link is on. Each one has its own way of holding its cards.
public enum LinkSite: String, Equatable, Sendable {
    case quizlet, gizmos, knowt, web
}

/// A file CardDock downloads directly instead of opening as a page.
public enum DownloadKind: String, Equatable, Sendable {
    /// Plain text, a Google Doc exported as text, or a `.txt` / `.tsv` file.
    case text
    /// A `.csv` file or a Google Sheet exported as CSV.
    case csv
    /// A Word `.docx` file, like a Gizmos vocabulary sheet.
    case word
    case pdf
    /// A Kahoot quiz, read through Kahoot's public quiz data.
    case kahoot
    /// Unknown until it arrives (a Google Drive file): decided from the first bytes.
    case sniff
}

/// How CardDock reads a link: open it as a page (in a web view, so pages that need a browser,
/// a sign-in, or a "are you a person?" check work), or download it as a file.
public enum LinkRoute: Equatable, Sendable {
    case page(URL, site: LinkSite)
    case download(URL, kind: DownloadKind, source: String)
}

/// What a web page looked like when CardDock read it. Filled in by a script in the web view.
public struct PageSnapshot: Codable, Equatable, Sendable {
    public struct Link: Codable, Equatable, Sendable {
        public var text: String
        public var href: String
        public init(text: String, href: String) { self.text = text; self.href = href }
    }
    public var url: String
    public var title: String
    /// The page's main heading.
    public var heading: String
    /// The `og:title` a page gives for sharing.
    public var shareTitle: String
    /// Next.js pages (Quizlet) keep their data in a `__NEXT_DATA__` script.
    public var nextData: String
    /// `application/ld+json` scripts: structured data such as schema.org flashcards.
    public var jsonLD: [String]
    public var tables: [[[String]]]
    /// `<dl>` lists, as [term, definition] pairs.
    public var definitionLists: [[[String]]]
    /// Card sides in page order (term, definition, term, …), for sites whose cards are known boxes.
    public var sides: [String]
    public var links: [Link]
    /// All visible text.
    public var text: String

    public init(url: String, title: String = "", heading: String = "", shareTitle: String = "", nextData: String = "", jsonLD: [String] = [],
                tables: [[[String]]] = [], definitionLists: [[[String]]] = [], sides: [String] = [], links: [Link] = [], text: String = "") {
        self.url = url; self.title = title; self.heading = heading; self.shareTitle = shareTitle; self.nextData = nextData; self.jsonLD = jsonLD
        self.tables = tables; self.definitionLists = definitionLists; self.sides = sides; self.links = links; self.text = text
    }
}

/// Cards read from a link, ready to preview.
public struct LinkResult: Equatable, Sendable {
    public var title: String
    public var cards: [Card]
    /// Where they came from, for "From Quizlet".
    public var source: String
    /// Things worth knowing, such as cards left out because they were only pictures.
    public var notes: [String]
    public init(title: String, cards: [Card], source: String, notes: [String] = []) {
        self.title = title; self.cards = cards; self.source = source; self.notes = notes
    }
}

/// A Gizmos lesson: the vocabulary words listed on its page, and its vocabulary sheet, which has
/// the definitions.
public struct GizmosLesson: Equatable, Sendable {
    public var title: String
    public var terms: [String]
    /// The vocabulary sheet: Word first (its text is cleaner), then PDF.
    public var sheets: [URL]
}

/// Turns a pasted link into cards. Knows Quizlet, Gizmos, Knowt, Kahoot, Google Docs and Sheets,
/// and plain files; any other page is read for flashcard data, tables, definition lists, or
/// "term – definition" lines.
public enum LinkReader {

    // MARK: Links

    /// The link in pasted text: the first web address in it, or a bare "quizlet.com/…".
    public static func link(in text: String) -> URL? {
        let trimmed = text.trimmed
        guard !trimmed.isEmpty else { return nil }
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            for match in detector.matches(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)) {
                guard let url = match.url, let scheme = url.scheme?.lowercased() else { continue }
                if scheme == "http" || scheme == "https" { return url.host?.contains(".") == true ? secure(url) : nil }
            }
        }
        guard !trimmed.contains(where: \.isWhitespace), trimmed.contains("."),
              let url = URL(string: "https://" + trimmed), url.host?.contains(".") == true else { return nil }
        return url
    }

    /// Study sites all use https, and macOS blocks plain http by default.
    private static func secure(_ url: URL) -> URL {
        guard url.scheme?.lowercased() == "http", var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url }
        parts.scheme = "https"
        return parts.url ?? url
    }

    /// Whether pasted text is nothing but a link, so a box meant for a list can offer to read it.
    public static func isOnlyLink(_ text: String) -> Bool {
        let trimmed = text.trimmed
        return !trimmed.contains(where: \.isNewline) && !trimmed.contains(" ") && link(in: trimmed) != nil
    }

    /// The site's name for "From Quizlet", or its address for any other page.
    public static func sourceName(_ url: URL) -> String {
        let host = (url.host ?? "").lowercased()
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if bare.hasSuffix("quizlet.com") { return "Quizlet" }
        if bare.hasSuffix("explorelearning.com") { return "Gizmos" }
        if bare.hasSuffix("knowt.com") { return "Knowt" }
        if bare.hasSuffix("kahoot.it") || bare.hasSuffix("kahoot.com") { return "Kahoot" }
        if bare == "docs.google.com" { return url.path.hasPrefix("/spreadsheets") ? "Google Sheets" : "Google Docs" }
        if bare == "drive.google.com" { return "Google Drive" }
        return bare
    }

    public static func route(for url: URL) -> LinkRoute {
        let host = (url.host ?? "").lowercased()
        let parts = url.pathComponents.filter { $0 != "/" }
        let source = sourceName(url)

        if host == "docs.google.com", let d = parts.firstIndex(of: "d"), parts.indices.contains(d + 1) {
            let id = parts[d + 1]
            // "Published to the web" links: /d/e/2PACX-…/pub. A published sheet can be read as CSV;
            // a published doc is an ordinary page.
            if id == "e", parts.indices.contains(d + 2) {
                if parts.first == "spreadsheets" {
                    return .download(URL(string: "https://docs.google.com/spreadsheets/d/e/\(parts[d + 2])/pub?output=csv")!, kind: .csv, source: source)
                }
                return .page(url, site: .web)
            }
            switch parts.first {
            case "document":
                return .download(URL(string: "https://docs.google.com/document/d/\(id)/export?format=txt")!, kind: .text, source: source)
            case "spreadsheets":
                // The tab: `?gid=` or `#gid=`.
                let gid = (query(url, "gid") ?? url.fragment.flatMap { fragment in
                    fragment.split(separator: "&").first { $0.hasPrefix("gid=") }.map { String($0.dropFirst(4)) }
                }).map { "&gid=\($0)" } ?? ""
                return .download(URL(string: "https://docs.google.com/spreadsheets/d/\(id)/export?format=csv\(gid)")!, kind: .csv, source: source)
            default: break
            }
        }
        if host == "drive.google.com" {
            let id = query(url, "id") ?? parts.firstIndex(of: "d").flatMap { parts.indices.contains($0 + 1) ? parts[$0 + 1] : nil }
            if let id { return .download(URL(string: "https://drive.google.com/uc?export=download&id=\(id)")!, kind: .sniff, source: source) }
        }
        if host.hasSuffix("kahoot.it") || host.hasSuffix("kahoot.com"), let id = firstUUID(in: url.absoluteString) {
            return .download(URL(string: "https://create.kahoot.it/rest/kahoots/\(id)/card/?includeKahoot=true")!, kind: .kahoot, source: source)
        }
        switch url.pathExtension.lowercased() {
        case "txt", "tsv", "text": return .download(url, kind: .text, source: source)
        case "csv": return .download(url, kind: .csv, source: source)
        case "docx": return .download(url, kind: .word, source: source)
        case "pdf": return .download(url, kind: .pdf, source: source)
        default: break
        }
        if host.hasSuffix("explorelearning.com") {
            // Any Gizmos link with the Gizmo's number goes to its lesson page, which lists the
            // vocabulary and links the vocabulary sheet.
            if let id = query(url, "resourceId"), id.allSatisfy(\.isNumber) {
                return .page(URL(string: "https://gizmos.explorelearning.com/find-gizmos/lesson-info?resourceId=\(id)")!, site: .gizmos)
            }
            return .page(url, site: .gizmos)
        }
        if host.hasSuffix("quizlet.com") { return .page(url, site: .quizlet) }
        if host.hasSuffix("knowt.com") { return .page(url, site: .knowt) }
        return .page(url, site: .web)
    }

    // MARK: Pages

    /// When a page is a "checking you're a person" screen rather than the page itself, says so.
    /// Only asked about pages that had no cards, since ordinary pages can mention reCAPTCHA too.
    public static func blocker(_ page: PageSnapshot) -> String? {
        let title = page.title.lowercased(), text = page.text.prefix(2000).lowercased()
        let titles = ["just a moment", "access to this page has been denied", "captcha", "attention required", "are you a robot",
                      "security check", "verify you are human", "one more step"]
        let phrases = ["press & hold", "press and hold", "verify you are human", "verifying you are human", "confirm you are a human",
                       "checking your browser", "checking if the site connection is secure", "unusual traffic", "i'm not a robot", "i’m not a robot"]
        guard titles.contains(where: title.contains) || phrases.contains(where: text.contains) else { return nil }
        return "\(siteName(page)) wants to check that you’re a person."
    }

    /// Reads the cards on a page. Returns nil when it found none.
    public static func read(_ page: PageSnapshot, site: LinkSite) -> LinkResult? {
        let source = siteName(page)
        var notes: [String] = []
        var cards: [Card] = []
        switch site {
        case .quizlet:
            var pictures = 0
            if let found = quizletCards(nextData: page.nextData) { cards = found.cards; pictures = found.picturesOnly }
            if cards.isEmpty { cards = pairs(page.sides) }
            if cards.isEmpty { cards = structuredCards(page.jsonLD) }
            if pictures > 0 { notes.append("\(pictures) \(pictures == 1 ? "card has" : "cards have") only a picture on one side, so \(pictures == 1 ? "it was" : "they were") left out.") }
            if let shown = count(page.text, pattern: #"Terms in this set \((\d+)\)"#), shown > cards.count + pictures, !cards.isEmpty {
                notes.append("Quizlet showed \(cards.count + pictures) of this set’s \(shown) terms. If you have to sign in to see the rest, click Show Page, sign in, and CardDock reads it again.")
            }
        case .knowt:
            cards = pairs(page.sides)
            let blank = page.sides.count / 2 - cards.count
            if cards.isEmpty { cards = genericCards(page) }
            if blank > 0 && !cards.isEmpty {
                notes.append("\(blank) \(blank == 1 ? "card has" : "cards have") a side with no words (usually a picture), so \(blank == 1 ? "it was" : "they were") left out.")
            }
            if let shown = count(page.text, pattern: #"(\d+)\s+Terms\b"#), shown > page.sides.count / 2, !cards.isEmpty {
                notes.append("Knowt showed \(page.sides.count / 2) of this set’s \(shown) terms.")
            }
        case .gizmos, .web:
            cards = genericCards(page)
        }
        let found = cards.count
        cards = deduplicated(cards.map(tidy))
        if found > cards.count && !cards.isEmpty {
            let twice = found - cards.count
            notes.append("\(twice) \(twice == 1 ? "card was" : "cards were") in the set twice, so \(twice == 1 ? "it’s" : "they’re") in once.")
        }
        guard !cards.isEmpty else { return nil }
        return LinkResult(title: title(page, site: site), cards: cards, source: source, notes: notes)
    }

    /// The best title for a deck made from the page.
    public static func title(_ page: PageSnapshot, site: LinkSite) -> String {
        let set = site == .quizlet ? quizletTitle(nextData: page.nextData) : nil
        for candidate in [set ?? "", page.heading, page.shareTitle, page.title] {
            var title = candidate.trimmed
            // "Cells Flashcards | Quizlet" → "Cells".
            if let bar = title.range(of: " | ") { title = String(title[..<bar.lowerBound]) }
            for suffix in [" Flashcards", " flashcards", " Flash Cards", " - Flashcards", " Vocabulary Flashcards"] where title.hasSuffix(suffix) && title.count > suffix.count {
                title = String(title.dropLast(suffix.count))
            }
            if title.count >= 2 && title.count <= 120 { return title.trimmed }
        }
        return ""
    }

    private static func siteName(_ page: PageSnapshot) -> String {
        URL(string: page.url).map(sourceName) ?? "The page"
    }

    // MARK: Quizlet

    /// Quizlet set pages keep every card in their page data, under `studiableItems`. Each item has
    /// card sides ("word", "definition"), and each side has media: text, or a picture.
    static func quizletCards(nextData: String) -> (cards: [Card], picturesOnly: Int)? {
        guard !nextData.isEmpty, let root = json(nextData), let items = findArray(named: "studiableItems", in: root) else { return nil }
        var cards: [(rank: Int, card: Card)] = [], pictures = 0
        for case let item as [String: Any] in items {
            if item["isDeleted"] as? Bool == true { continue }
            guard let sides = item["cardSides"] as? [[String: Any]] else { continue }
            func text(_ label: String, _ id: Int) -> String? {
                let side = sides.first { ($0["label"] as? String) == label } ?? sides.first { ($0["sideId"] as? Int) == id }
                guard let media = side?["media"] as? [[String: Any]] else { return nil }
                let words = media.compactMap { $0["plainText"] as? String }.map(\.trimmed).filter { !$0.isEmpty }
                return words.isEmpty ? nil : words.joined(separator: "\n")
            }
            guard let term = text("word", 1), let definition = text("definition", 2) else { pictures += 1; continue }
            cards.append((item["rank"] as? Int ?? cards.count, Card(term: term, definition: definition)))
        }
        guard !cards.isEmpty || pictures > 0 else { return nil }
        return (cards.sorted { $0.rank < $1.rank }.map(\.card), pictures)
    }

    static func quizletTitle(nextData: String) -> String? {
        guard !nextData.isEmpty, let root = json(nextData) as? [String: Any],
              let props = (root["props"] as? [String: Any])?["pageProps"] as? [String: Any],
              let title = (props["setTitle"] as? String)?.trimmed, !title.isEmpty else { return nil }
        return title
    }

    // MARK: Any page

    /// Flashcard data a page publishes (schema.org), then definition lists, tables, and finally
    /// lines of text. The first that makes two or more cards wins.
    static func genericCards(_ page: PageSnapshot) -> [Card] {
        let structured = structuredCards(page.jsonLD)
        if structured.count >= 2 { return structured }
        let lists = page.definitionLists.map { $0.compactMap(card(fromRow:)) }.max { $0.count < $1.count } ?? []
        if lists.count >= 2 { return lists }
        let tables = page.tables.map(tableCards).max { $0.count < $1.count } ?? []
        if tables.count >= 2 { return tables }
        let sides = pairs(page.sides)
        if sides.count >= 2 { return sides }
        return documentCards(page.text)
    }

    /// schema.org flashcards: a `Quiz` made of `Question`s with an `acceptedAnswer` (Quizlet and
    /// other study sites publish these for search engines), or a glossary's `DefinedTerm`s.
    static func structuredCards(_ scripts: [String]) -> [Card] {
        var cards: [Card] = []
        func visit(_ value: Any) {
            if let list = value as? [Any] { list.forEach(visit); return }
            guard let object = value as? [String: Any] else { return }
            let types = (object["@type"] as? String).map { [$0] } ?? (object["@type"] as? [String]) ?? []
            if types.contains("Question") {
                let question = plain((object["text"] as? String) ?? (object["name"] as? String) ?? "")
                let answers = (object["acceptedAnswer"] as? [String: Any]).map { [$0] } ?? (object["acceptedAnswer"] as? [[String: Any]]) ?? []
                let answer = answers.compactMap { ($0["text"] as? String).map(plain) }.filter { !$0.isEmpty }.joined(separator: "; ")
                if !question.isEmpty && !answer.isEmpty { cards.append(Card(term: question, definition: answer)) }
                return
            }
            if types.contains("DefinedTerm") {
                let term = plain(object["name"] as? String ?? ""), definition = plain(object["description"] as? String ?? "")
                if !term.isEmpty && !definition.isEmpty { cards.append(Card(term: term, definition: definition)) }
                return
            }
            for (key, child) in object where key != "@context" { visit(child) }
        }
        for script in scripts { if let value = json(script) { visit(value) } }
        return cards
    }

    /// A table's rows as cards: the first two filled columns. A header row such as
    /// "Term | Definition" is left out.
    static func tableCards(_ rows: [[String]]) -> [Card] {
        var cards = rows.compactMap(card(fromRow:))
        if let first = cards.first, isHeader(first) { cards.removeFirst() }
        return cards
    }

    private static func card(fromRow row: [String]) -> Card? {
        let cells = row.map(\.trimmed).filter { !$0.isEmpty }
        guard cells.count >= 2, cells[0].count <= 300 else { return nil }
        return Card(term: cells[0], definition: cells[1])
    }

    static func isHeader(_ card: Card) -> Bool {
        let fronts: Set<String> = ["term", "terms", "word", "words", "vocab", "vocabulary", "question", "front", "english", "concept"]
        let backs: Set<String> = ["definition", "definitions", "meaning", "answer", "back", "translation", "description", "explanation"]
        return fronts.contains(card.term.lowercased()) && backs.contains(card.definition.lowercased())
    }

    /// Side texts in order, paired up: term, definition, term, definition…
    static func pairs(_ sides: [String]) -> [Card] {
        stride(from: 0, to: sides.count - 1, by: 2).compactMap { index in
            let term = sides[index].trimmed, definition = sides[index + 1].trimmed
            return term.isEmpty || definition.isEmpty ? nil : Card(term: term, definition: definition)
        }
    }

    // MARK: Documents

    /// Cards in a document or a page's text: lines like "Mitosis – cell division" or
    /// "Mitosis: cell division". Lines that only look like that ("Example: 9 ÷ 2", "Name: ____",
    /// "Directions: read…") are skipped, and the separator that makes the most real cards wins.
    public static func documentCards(_ text: String, terms: [String] = []) -> [Card] {
        let wanted = Set(terms.map(key))
        let separators: [TermSeparator] = [.tab, .dash, .colon, .equals]
        var best: [Card] = []
        for separator in separators {
            let cards = CardImporter.parse(text, term: separator).cards.filter { card in
                looksLikeTerm(card.term) && card.definition.contains(where: \.isLetter) && !card.definition.allSatisfy { $0 == "_" || $0.isWhitespace }
                    && (wanted.isEmpty || wanted.contains(key(card.term)))
            }
            if cards.count > best.count { best = cards }
        }
        best = deduplicated(best)
        return best.count >= 2 || (!wanted.isEmpty && !best.isEmpty) ? best : []
    }

    /// Short enough to be a term, and not a label that's followed by a colon in worksheets.
    static func looksLikeTerm(_ text: String) -> Bool {
        let words = text.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty, words.count <= 8, text.count <= 80, text.contains(where: \.isLetter) else { return false }
        let labels: Set<String> = ["example", "examples", "e.g.", "eg", "note", "notes", "hint", "directions", "direction", "name", "date",
                                   "period", "class", "teacher", "vocabulary", "vocab", "page", "pages", "chapter", "unit", "due", "score",
                                   "question", "answer", "step", "part", "goal", "objective", "materials", "procedure", "source", "photo", "image"]
        let first = words[0].lowercased().trimmingCharacters(in: .punctuationCharacters)
        if labels.contains(first) && words.count <= 2 { return false }
        if first == "example" || first == "examples" { return false }
        return true
    }

    /// For matching a vocabulary word to its line on a sheet: lowercased, without "(…)".
    static func key(_ term: String) -> String {
        term.replacingOccurrences(of: #"\s*\([^)]*\)"#, with: "", options: .regularExpression).trimmed.lowercased()
    }

    // MARK: Gizmos

    /// A Gizmos lesson page lists its vocabulary under "Vocabulary" ("dividend, divisor, …") and
    /// links a vocabulary sheet (Word and PDF) that defines each word.
    public static func gizmosLesson(_ page: PageSnapshot) -> GizmosLesson? {
        let sheets = page.links.compactMap { link -> URL? in
            guard let url = URL(string: link.href), ["docx", "pdf"].contains(url.pathExtension.lowercased()) else { return nil }
            return url.lastPathComponent.lowercased().contains("vocab") ? url : nil
        }
        let ordered = sheets.filter { $0.pathExtension.lowercased() == "docx" } + sheets.filter { $0.pathExtension.lowercased() != "docx" }
        var terms: [String] = []
        let lines = page.text.components(separatedBy: .newlines).map(\.trimmed)
        if let index = lines.firstIndex(where: { $0.lowercased() == "vocabulary" || $0.lowercased() == "vocabulary:" }),
           let list = lines.dropFirst(index + 1).first(where: { !$0.isEmpty }) {
            terms = list.components(separatedBy: ",").map(\.trimmed).filter { !$0.isEmpty }
        }
        guard !sheets.isEmpty || !terms.isEmpty else { return nil }
        let title = page.heading.trimmed.isEmpty ? self.title(page, site: .gizmos) : page.heading.trimmed
        return GizmosLesson(title: title, terms: terms, sheets: ordered)
    }

    /// Cards from a Gizmos vocabulary sheet. Its bullets read "Dividend – a number that is divided
    /// by another number", followed by examples, which are left out. When the lesson page listed
    /// its words, only those words become cards.
    public static func vocabularySheet(_ text: String, terms: [String] = []) -> [Card] {
        let matched = documentCards(text, terms: terms)
        return matched.isEmpty && !terms.isEmpty ? documentCards(text) : matched
    }

    /// A Gizmos lesson's cards, from its vocabulary sheet's text, with a note naming any listed
    /// word the sheet didn't define.
    public static func gizmos(_ lesson: GizmosLesson, sheet text: String) -> LinkResult? {
        let cards = vocabularySheet(text, terms: lesson.terms).map(tidy)
        guard !cards.isEmpty else { return nil }
        let defined = Set(cards.map { key($0.term) })
        let missing = lesson.terms.filter { !defined.contains(key($0)) }
        let notes = missing.isEmpty ? [] : ["The vocabulary sheet doesn’t define \(missing.joined(separator: ", ")), so \(missing.count == 1 ? "it isn’t a card" : "they aren’t cards")."]
        return LinkResult(title: lesson.title, cards: cards, source: "Gizmos", notes: notes)
    }

    // MARK: Files

    /// Cards from a downloaded file's text.
    public static func fileCards(_ text: String, kind: DownloadKind) -> [Card] {
        if kind == .csv {
            var cards = CardImporter.parseCSV(text).map(tidy).filter { !$0.term.isEmpty && !$0.definition.isEmpty }
            if let first = cards.first, isHeader(first) { cards.removeFirst() }
            return cards
        }
        return documentCards(text).map(tidy)
    }

    /// A Kahoot quiz: each question becomes a card whose answer is the right choice (or choices,
    /// separated by semicolons, which grading accepts either of). Polls and slides are left out.
    public static func kahoot(_ data: Data) -> LinkResult? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kahoot = (root["kahoot"] as? [String: Any]) ?? (root["questions"] != nil ? root : nil),
              let questions = kahoot["questions"] as? [[String: Any]] else { return nil }
        var cards: [Card] = [], skipped = 0
        for question in questions {
            let prompt = plain(question["question"] as? String ?? "")
            let right = (question["choices"] as? [[String: Any]] ?? []).filter { $0["correct"] as? Bool == true }
                .compactMap { ($0["answer"] as? String).map(plain) }.filter { !$0.isEmpty }
            if prompt.isEmpty || right.isEmpty { skipped += 1; continue }
            cards.append(Card(term: prompt, definition: right.joined(separator: "; ")))
        }
        cards = cards.map(tidy)
        guard !cards.isEmpty else { return nil }
        let notes = skipped > 0 ? ["\(skipped) \(skipped == 1 ? "slide has" : "slides have") no right answer or no words (polls, info slides, picture questions), so \(skipped == 1 ? "it was" : "they were") left out."] : []
        return LinkResult(title: plain(kahoot["title"] as? String ?? ""), cards: cards, source: "Kahoot", notes: notes)
    }

    /// A deck title from a file name: "CellStructureVocab" → "Cell Structure Vocab".
    public static func title(fileName: String) -> String {
        var name = (fileName as NSString).deletingPathExtension.replacingOccurrences(of: "_", with: " ")
        if !name.contains(" ") {
            name = name.replacingOccurrences(of: #"(?<=[a-z])(?=[A-Z])"#, with: " ", options: .regularExpression)
            name = name.replacingOccurrences(of: "-", with: " ")
        }
        name = name.trimmed
        return ["export", "download", "document", "untitled"].contains(name.lowercased()) ? "" : name
    }

    /// Each side's lines trimmed, without blank lines between them.
    static func tidy(_ card: Card) -> Card {
        func clean(_ text: String) -> String {
            text.components(separatedBy: .newlines).map(\.trimmed).filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return Card(term: clean(card.term), definition: clean(card.definition))
    }

    // MARK: Helpers

    static func json(_ text: String) -> Any? {
        guard let data = text.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
    }

    /// Finds an array by key anywhere in decoded JSON, including inside strings that hold more
    /// JSON (Quizlet keeps its page state as a JSON string inside the page data).
    static func findArray(named name: String, in value: Any, depth: Int = 0) -> [Any]? {
        guard depth < 40 else { return nil }
        if let object = value as? [String: Any] {
            if let found = object[name] as? [Any], !found.isEmpty { return found }
            for child in object.values { if let found = findArray(named: name, in: child, depth: depth + 1) { return found } }
        } else if let list = value as? [Any] {
            for child in list { if let found = findArray(named: name, in: child, depth: depth + 1) { return found } }
        } else if let string = value as? String, string.count > 20, string.first == "{" || string.first == "[", string.contains("\"\(name)\""),
                  let inner = json(string) {
            return findArray(named: name, in: inner, depth: depth + 1)
        }
        return nil
    }

    /// Text without HTML tags or entities.
    static func plain(_ html: String) -> String {
        guard html.contains("<") || html.contains("&") else { return html.trimmed }
        var text = html.replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        let entities = ["&nbsp;": " ", "&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&apos;": "'"]
        for (entity, value) in entities { text = text.replacingOccurrences(of: entity, with: value) }
        if let regex = try? NSRegularExpression(pattern: #"&#(x?)([0-9a-fA-F]+);"#) {
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                guard let whole = Range(match.range, in: text), let hex = Range(match.range(at: 1), in: text), let digits = Range(match.range(at: 2), in: text),
                      let code = UInt32(text[digits], radix: text[hex].isEmpty ? 10 : 16), let scalar = Unicode.Scalar(code) else { continue }
                text.replaceSubrange(whole, with: String(Character(scalar)))
            }
        }
        return text.trimmed
    }

    private static func query(_ url: URL, _ name: String) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name.lowercased() == name.lowercased() }?.value
    }

    private static func firstUUID(in text: String) -> String? {
        text.range(of: #"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"#, options: .regularExpression).map { String(text[$0]) }
    }

    private static func count(_ text: String, pattern: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return Int(text[range])
    }

    static func deduplicated(_ cards: [Card]) -> [Card] {
        var seen = Set<String>()
        return cards.filter { seen.insert("\($0.term.lowercased())\u{1F}\($0.definition.lowercased())").inserted }
    }
}
