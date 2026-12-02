import Foundation

/// The StudyDock item a link refers to, as StudyDock describes it in the URL.
public struct StudyDockItem: Equatable, Sendable {
    public var id: UUID
    public var title: String
    public var subject: String
    public var kind: String
    public var due: Date?
    public init(id: UUID, title: String, subject: String = "", kind: String = "", due: Date? = nil) {
        self.id = id; self.title = title; self.subject = subject; self.kind = kind; self.due = due
    }
    public var link: StudyDockLink { StudyDockLink(taskID: id, title: title, subject: subject, kind: kind, due: due) }
}

/// Everything CardDock can be asked to do through a `carddock://` link. See INTEGRATION.md.
public enum CardDockRequest: Equatable, Sendable {
    /// `carddock://deck/<deck-id>`
    case openDeck(UUID)
    /// `carddock://study?task=<id>&title=…&subject=…&kind=…&due=…&source=…&theme=…`
    /// Opens the deck made for that StudyDock item, or offers to make one.
    case study(StudyDockItem, source: String?, theme: String?)
    /// `carddock://link?deck=<deck-id>&task=<id>&title=…&subject=…&kind=…&due=…&theme=…`
    /// StudyDock's answer after you pick which item a deck is for.
    case link(deck: UUID, item: StudyDockItem, theme: String?)
    /// `carddock://upcoming?items=<JSON>`: StudyDock's answer to `studydock://upcoming`, the
    /// quizzes, tests, and projects coming up. Used to suggest which decks to make or study.
    case upcoming([UpcomingItem])
}

public enum StudyDockBridge {
    public static let scheme = "carddock"
    public static let studyDockScheme = "studydock"
    /// The contract version this CardDock speaks. StudyDock declares the version it understands as
    /// `CardDockLinkVersion` in its Info.plist; StudyDock 2.0 has none. See `minimumVersion(for:)`.
    public static let linkVersion = 2

    /// The StudyDock link version each `studydock://` action needs: `task` works with every
    /// StudyDock 2, `add` and `pick` need 1 (StudyDock 2.1), `upcoming` and `cards` need 2 (2.2).
    public static func minimumVersion(for action: String) -> Int {
        switch action.lowercased() {
        case "task": return 0
        case "add", "pick": return 1
        default: return 2
        }
    }
    /// Longest text accepted from a link. Anything past it is ignored.
    public static let sourceLimit = 40_000

    public static func parse(_ url: URL) -> CardDockRequest? {
        guard url.scheme?.lowercased() == scheme, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var query: [String: String] = [:]
        for item in parts.queryItems ?? [] { if let value = item.value { query[item.name] = value } }
        let action = (url.host ?? "").lowercased()
        let theme = query["theme"].flatMap { $0.isEmpty ? nil : $0 }
        func item() -> StudyDockItem? {
            guard let id = query["task"].flatMap(UUID.init(uuidString:)) else { return nil }
            let title = (query["title"] ?? "").trimmed
            return StudyDockItem(id: id, title: title.isEmpty ? "StudyDock item" : title, subject: (query["subject"] ?? "").trimmed,
                                 kind: (query["kind"] ?? "").trimmed.lowercased(), due: query["due"].flatMap(date))
        }
        switch action {
        case "deck":
            return UUID(uuidString: url.lastPathComponent).map(CardDockRequest.openDeck)
        case "study":
            guard let item = item() else { return nil }
            let source = query["source"].map { String($0.prefix(sourceLimit)) }.flatMap { $0.trimmed.isEmpty ? nil : $0 }
            return .study(item, source: source, theme: theme)
        case "link":
            guard let deck = query["deck"].flatMap(UUID.init(uuidString:)), let item = item() else { return nil }
            return .link(deck: deck, item: item, theme: theme)
        case "upcoming":
            guard let items = query["items"].flatMap(UpcomingItem.decodeList) else { return nil }
            return .upcoming(items)
        default: return nil
        }
    }

    /// StudyDock 2.2 also sends what's coming up with `study` and `link`, as an `upcoming` field in
    /// the same format as `carddock://upcoming`. Nil when the link doesn't carry it.
    public static func upcoming(in url: URL) -> [UpcomingItem]? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "upcoming" }?.value
        return value.flatMap(UpcomingItem.decodeList)
    }

    // MARK: Links into StudyDock

    /// `studydock://upcoming` asks StudyDock what's coming up. StudyDock answers with
    /// `carddock://upcoming` and shows nothing.
    public static func upcomingRequest() -> URL { URL(string: "\(studyDockScheme)://upcoming")! }

    /// `studydock://cards?task=<id>` asks StudyDock to send that item's Study Flashcards link, which
    /// carries its notes and file text for a new deck.
    public static func cards(task: UUID) -> URL { build(studyDockScheme, "cards", ["task": task.uuidString]) }

    /// `studydock://task/<id>` opens that item in StudyDock (supported since StudyDock 2.0).
    public static func task(_ id: UUID) -> URL { URL(string: "\(studyDockScheme)://task/\(id.uuidString)")! }

    /// `studydock://add?…` opens StudyDock's add sheet filled in. Nothing is saved until you press Add.
    public static func addSession(id: UUID, title: String, subject: String, due: Date, minutes: Int, notes: String, deck: UUID) -> URL {
        build(studyDockScheme, "add", [
            "id": id.uuidString, "title": title, "subject": subject, "kind": "homework",
            "due": stamp(due), "minutes": String(minutes), "notes": notes, "deck": deck.uuidString
        ])
    }

    /// `studydock://pick?deck=<id>&name=…` asks StudyDock which item a deck is for. StudyDock answers
    /// with `carddock://link`.
    public static func pick(deck: UUID, name: String, subject: String) -> URL {
        build(studyDockScheme, "pick", ["deck": deck.uuidString, "name": name, "subject": subject])
    }

    /// The study link StudyDock sends. Here so the contract is tested from both sides.
    public static func study(_ item: StudyDockItem, source: String? = nil, theme: String? = nil, upcoming: [UpcomingItem]? = nil) -> URL {
        var fields = ["task": item.id.uuidString, "title": item.title, "subject": item.subject, "kind": item.kind]
        if let due = item.due { fields["due"] = stamp(due) }
        if let source, !source.isEmpty { fields["source"] = String(source.prefix(sourceLimit)) }
        if let theme { fields["theme"] = theme }
        if let upcoming { fields["upcoming"] = UpcomingItem.encodeList(upcoming) }
        return build(scheme, "study", fields)
    }

    public static func build(_ scheme: String, _ action: String, _ fields: [String: String]) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme; parts.host = action
        parts.queryItems = fields.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        // URLComponents leaves "+" alone, which some readers turn into a space.
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return parts.url!
    }

    public static func stamp(_ date: Date) -> String { ISO8601DateFormatter().string(from: date) }
    public static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.date(from: text)
    }
}

/// When "Plan a Review Session" suggests studying.
public enum ReviewTime {
    /// Tomorrow at 4 PM, or 6 PM the evening before the test when that comes sooner. When the test
    /// is sooner than both, the next half hour at least 30 minutes from now.
    public static func suggest(before test: Date?, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        var pick = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        guard let test, test > now else { return pick }
        if let eve = calendar.date(byAdding: .day, value: -1, to: test),
           let evening = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: eve), evening > now, evening < pick { pick = evening }
        if pick >= test {
            let soon = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: now.addingTimeInterval(30 * 60))
            let start = calendar.date(from: soon) ?? now
            let rounded = calendar.date(byAdding: .minute, value: (30 - (soon.minute ?? 0) % 30) % 30, to: start) ?? start
            pick = rounded < test ? rounded : now
        }
        return pick
    }
}
