import Foundation

@main
enum CoreChecks {
    static func main() throws {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ title: String) {
            guard condition() else { fatalError("FAIL: \(title)") }
            passed += 1; print("PASS: \(title)")
        }

        // Importing
        let tabbed = CardImporter.parse("cell\tbasic unit of life\nnucleus\tholds DNA\n\n")
        check(tabbed.cards.count == 2 && tabbed.separator == .tab && tabbed.cards[1].definition == "holds DNA", "Tab-separated exports import")
        let notes = CardImporter.parse("Vocab for Friday:\n- Magna Carta - 1215 charter, limited the king\n• Feudalism: land for service\n3. Black Death — plague, 1347–1351")
        check(notes.cards.map(\.term) == ["Magna Carta", "Feudalism", "Black Death"] && notes.separator == .dash && notes.skipped == ["Vocab for Friday:"], "Detect handles mixed notes and strips bullets")
        let mixed = CardImporter.parse("a: one\nb: two\nc - three", term: .colon)
        check(mixed.cards.count == 2 && mixed.skipped == ["c - three"], "A chosen separator is used as given")
        check(CardImporter.parse("dog, a pet\ncat, another pet").separator == .comma, "Commas only when nothing else splits")
        check(CardImporter.parse("one=1;two=2", card: .semicolon).cards.map(\.term) == ["one", "two"], "Semicolon between cards")
        let blank = CardImporter.parse("Photosynthesis: plants make\nfood from light\n\nRespiration: cells release energy", card: .blankLine)
        check(blank.cards.count == 2 && blank.cards[0].definition.contains("food from light"), "Blank lines separate multi-line cards")
        let deck = [Card(term: "a, \"quoted\"", definition: "line\nbreak"), Card(term: "b", definition: "two")]
        let csv = CardImporter.parseCSV(CardImporter.csv(deck))
        check(csv.count == 2 && csv[0].term == "a, \"quoted\"" && csv[0].definition == "line\nbreak", "CSV round-trips commas, quotes, and line breaks")
        check(CardImporter.parse(CardImporter.export(deck)).cards.count == 2, "Text export imports back")

        // Grading
        check(AnswerGrader.grade("The Kitchen!", expected: "kitchen") == .correct, "Case, punctuation, and articles don't matter")
        check(AnswerGrader.grade("jardin", expected: "el jardín").isRight && AnswerGrader.grade("jardin", expected: "el jardín") != .correct, "Missing accents count with a note")
        check(AnswerGrader.grade("mitocondria", expected: "mitochondria").isRight, "One-letter typos in long words count with a note")
        check(AnswerGrader.grade("cat", expected: "car") == .wrong && AnswerGrader.grade("", expected: "x") == .wrong, "Short words must be exact; blank is wrong")
        check(AnswerGrader.grade("large", expected: "big; large").isRight && AnswerGrader.grade("run", expected: "(to) run") == .correct, "Alternatives and parentheses")

        // Progress
        var progress = CardProgress()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        progress.record(correct: true, written: false, at: now)
        check(progress.mastery == .learning, "Recognising a card starts learning it")
        progress.record(correct: true, written: true, at: now)
        check(progress.mastery == .mastered && !progress.isDue(at: now.addingTimeInterval(3600)), "Typing it next masters it and schedules a review")
        progress.record(correct: true, written: false, at: now)
        check(progress.mastery == .mastered, "Multiple choice never lowers a mastered card")
        progress.record(correct: false, written: true, at: now)
        check(progress.mastery == .familiar && progress.isDue(at: now), "A miss drops it a level and makes it due")
        var soon = CardProgress(); soon.mastery = .learning
        soon.record(correct: true, written: true, at: now, testDate: now.addingTimeInterval(86400))
        check((soon.nextReview ?? .distantFuture) <= now.addingTimeInterval(86400 / 2 + 1), "Reviews are pulled in before a close test")

        // Learn
        let cards = (1...10).map { Card(term: "term \($0)", definition: "definition \($0)") }
        var learn = LearnSession(cards: cards, roundSize: 7, seed: 42)
        learn.startRound()
        check(learn.queue.count == 7 && learn.total == 10, "Rounds hold seven cards")
        var first = learn.current()!
        if case .choice(let options) = first.format { check(options.count == 4 && options.contains(first.answer) && Set(options).count == 4, "Four distinct choices including the answer") }
        learn.answer(first, correct: false)
        check(learn.queue.last == first.cardID && learn.queue.count == 7, "A miss comes back later in the round")
        var guardCount = 0
        while !learn.isFinished && guardCount < 500 {
            guardCount += 1
            if learn.roundOver { learn.startRound(); continue }
            first = learn.current()!
            learn.answer(first, correct: true)
        }
        check(learn.isFinished && learn.done == 10, "Answering everything right finishes the session")
        var single = LearnSession(cards: [cards[0]], seed: 1); single.startRound()
        check(single.current()?.isWritten == true, "A one-card deck skips multiple choice")
        var override = LearnSession(cards: Array(cards.prefix(3)), seed: 3); override.startRound()
        let q = override.current()!; override.answer(q, correct: true)
        override.startRound()
        while let next = override.current(), next.cardID != q.cardID { override.answer(next, correct: true) }
        if let typed = override.current() { override.answer(typed, correct: false); override.overrule(typed) }
        check(!override.queue.contains(q.cardID), "“I was right” takes the card out of the round")

        // Test
        let test = TestBuilder.build(cards, count: 10, kinds: Set(TestKind.allCases), seed: 7)
        check(test.reduce(0) { $0 + $1.points } == 10 && Set(test.map(\.kind)) == Set(TestKind.allCases), "Test spreads cards over every kind")
        var responses: [Int: TestResponse] = [:]
        for question in test {
            var r = TestResponse()
            switch question.kind {
            case .trueFalse: r.truth = question.shownIsTrue
            case .multipleChoice: r.choice = question.options.firstIndex(of: question.answer)
            case .written: r.text = question.answer.uppercased()
            case .matching: for (i, pair) in question.pairs.enumerated() { r.matches[i] = question.options.firstIndex(of: pair.answer) }
            }
            responses[question.id] = r
        }
        check(TestBuilder.score(test, responses).percent == 100, "Right answers score 100%")
        check(TestBuilder.score(test, [:]).earned == 0, "Blank test scores zero")
        check(TestBuilder.build([cards[0]], count: 5, kinds: [.multipleChoice, .trueFalse], seed: 1).allSatisfy { $0.kind == .written }, "Tiny decks fall back to written questions")
        let tf = TestBuilder.build(cards, count: 10, kinds: [.trueFalse], seed: 9)
        check(tf.allSatisfy { $0.shownIsTrue == ($0.shown == $0.answer) }, "True/false statements are labelled honestly")

        // Match
        var match = MatchGame(cards: cards, pairs: 6, seed: 5)
        check(match.tiles.count == 12, "Match uses six pairs")
        let a = match.tiles[0]
        let wrong = match.tiles.first { $0.cardID != a.cardID }!
        match.tap(a.id)
        check(match.tap(wrong.id) == .missed && match.penalty == 1, "A wrong pair costs a second")
        for tile in match.tiles where !tile.matched {
            guard !match.tiles.first(where: { $0.id == tile.id })!.matched else { continue }
            let partner = match.tiles.first { $0.cardID == tile.cardID && $0.id != tile.id }!
            match.tap(tile.id); match.tap(partner.id)
        }
        check(match.isFinished, "Matching every pair finishes the game")
        let dupes = MatchGame(cards: [Card(term: "same", definition: "x"), Card(term: "same", definition: "y"), Card(term: "z", definition: "w")], seed: 1)
        check(dupes.pairCount == 2, "Duplicate terms aren't dealt together")

        // StudyDock links
        let item = StudyDockItem(id: UUID(), title: "Bio quiz + lab", subject: "Biology", kind: "quiz", due: now)
        let url = StudyDockBridge.study(item, source: "Nucleus - holds DNA", theme: "ocean")
        if case .study(let parsed, let source, let theme)? = StudyDockBridge.parse(url) {
            check(parsed == item && source == "Nucleus - holds DNA" && theme == "ocean", "Study links round-trip, including “+” and dates")
        } else { check(false, "Study links parse") }
        let deckID = UUID()
        let link = URL(string: "carddock://link?deck=\(deckID.uuidString)&task=\(item.id.uuidString)&title=Unit%203&kind=Test")!
        check(StudyDockBridge.parse(link) == .link(deck: deckID, item: StudyDockItem(id: item.id, title: "Unit 3", kind: "test"), theme: nil), "Link answers parse")
        check(StudyDockBridge.parse(URL(string: "carddock://deck/\(deckID.uuidString)")!) == .openDeck(deckID), "Deck links parse")
        check(StudyDockBridge.parse(URL(string: "carddock://study?title=x")!) == nil && StudyDockBridge.parse(URL(string: "https://example.com")!) == nil, "Bad links are ignored")
        let add = URLComponents(url: StudyDockBridge.addSession(id: deckID, title: "Review: A+B", subject: "Math", due: now, minutes: 20, notes: "n", deck: deckID), resolvingAgainstBaseURL: false)!
        check(add.host == "add" && add.queryItems?.first { $0.name == "title" }?.value == "Review: A+B" && add.queryItems?.first { $0.name == "minutes" }?.value == "20", "Review sessions build a StudyDock add link")

        let worksheet = "Name: ________\nDate: ______\nPeriod: 3\nUnit 4 Vocabulary\n1. photosynthesis - how plants make food\n2. chlorophyll - green pigment\n3. stomata - pores on a leaf"
        check(CardImporter.cards(inNotes: worksheet).map(\.term) == ["photosynthesis", "chlorophyll", "stomata"], "Cards from notes skip form blanks like “Name: ____”")
        check(CardImporter.cards(inNotes: "Chapter 5 - pages 100-120\nBring a pencil.").isEmpty, "One stray match in notes isn't offered as a deck")
        check(CardImporter.cards(inNotes: worksheet + "\n" + worksheet).count == 3, "Lines repeated on every page count once")
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        func at(_ text: String) -> Date { StudyDockBridge.date(text)! }
        let monday = at("2026-11-16T10:00:00Z")
        check(ReviewTime.suggest(before: at("2026-11-18T09:00:00Z"), now: monday, calendar: utc) == at("2026-11-17T16:00:00Z")
              && ReviewTime.suggest(before: at("2026-11-17T09:00:00Z"), now: monday, calendar: utc) == at("2026-11-16T18:00:00Z")
              && ReviewTime.suggest(before: at("2026-11-16T14:00:00Z"), now: monday.addingTimeInterval(125), calendar: utc) == at("2026-11-16T11:00:00Z")
              && ReviewTime.suggest(before: nil, now: monday, calendar: utc) == at("2026-11-17T16:00:00Z"),
              "Review sessions are suggested before the test")

        // Spell
        check(Spelling.isExact("La Cocina!", answer: "la cocina") && !Spelling.isExact("la cosina", answer: "la cocina")
              && !Spelling.isExact("el bano", answer: "el baño") && Spelling.isExact("large", answer: "big; large"),
              "Spelling ignores case and punctuation but not letters or accents")
        check(Spelling.target("big; large (adj.)") == "big", "Spell asks for the first alternative, without notes")
        let marks = Spelling.compare("cosina", to: "cocina")
        check(marks.contains(.missed("c")) && marks.contains(.extra("s")) && marks.filter { if case .right = $0 { return true } else { return false } }.count == 5,
              "Misspellings are marked letter by letter")
        let spellCards = [Card(term: "la cocina", definition: "the kitchen"), Card(term: "el baño", definition: "the bathroom")]
        var spell = SpellSession(cards: spellCards, spell: .term, seed: 3)
        let firstWord = spell.target!
        check(spell.answer("nope") != .correct && spell.target != firstWord && spell.missed.count == 1, "A misspelled card goes to the back")
        _ = spell.answer(spell.target!); _ = spell.answer(spell.target!)
        check(spell.isFinished && spell.firstTry == 1 && spell.spelled.count == 2, "Spell finishes when every card is spelled once")

        // Drop
        var drop = DropGame(cards: spellCards + [Card(term: "la sala", definition: "the living room")], answerWith: .term, seed: 9)
        _ = drop.tick(0.016)
        check(drop.drops.count == 1 && drop.submit("not it").isEmpty, "A drop falls, and a wrong answer clears nothing")
        let falling = drop.drops[0]
        check(drop.submit(falling.answer).first.map { if case .cleared(_, let points) = $0 { return points >= 10 } else { return false } } == true
              && drop.score >= 10 && drop.drops.isEmpty, "Typing the answer clears the card and scores")
        for _ in 0..<4 { _ = drop.tick(0.016); _ = drop.submit(drop.drops[0].answer) }
        check(drop.level == 2 && drop.cleared == 5, "Every five cleared cards is a new level")
        var events: [DropGame.Event] = []
        for _ in 0..<2000 where !drop.isOver { events += drop.tick(0.25) }
        check(drop.isOver && events.filter { if case .landed = $0 { return true } else { return false } }.count == DropGame.lives
              && events.last == .over && drop.drops.isEmpty && !drop.missed.isEmpty, "Three landings end the game")

        // Today's cards
        var today = Deck(title: "Vocab", cards: (0..<10).map { Card(term: "t\($0)", definition: "d\($0)") })
        today.studyDock = StudyDockLink(taskID: UUID(), title: "Quiz", due: now.addingTimeInterval(86400 * 5))
        today.cards[0].progress.mastery = .familiar
        today.cards[1].progress.mastery = .mastered; today.cards[1].progress.nextReview = now.addingTimeInterval(-60)
        let todays = today.todaysCards(now: now)
        check(todays.count == 3 && todays.prefix(2).allSatisfy { $0.progress.mastery == .new } && todays.last?.id == today.cards[1].id,
              "Today's cards are the daily goal's weakest cards plus due reviews")
        check(Deck(title: "No link", cards: today.cards).todaysCards(now: now).isEmpty, "Decks without a StudyDock date have no daily share")

        // Library
        var deckWithLink = Deck(title: "Cells", cards: cards)
        deckWithLink.studyDock = StudyDockLink(taskID: item.id, title: "Quiz", due: now.addingTimeInterval(86400 * 5))
        check(deckWithLink.dailyGoal(now: now) == 2, "Daily goal spreads unmastered cards over the days left")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("library.json")
        var state = LibrarySnapshot(); state.decks = [deckWithLink]
        state.history = [StudyRecord(deckID: deckWithLink.id, mode: .learn, seconds: 60, finishedAt: now)]
        try LibraryFile.write(state, to: file)
        let loaded = try LibraryFile.read(from: file)
        check(loaded.decks == state.decks && loaded.history.count == 1, "Atomic saving keeps decks, links, and history")
        try Data("corrupt".utf8).write(to: file)
        var rejected = false
        do { _ = try LibraryFile.read(from: file) } catch { rejected = true }
        check(rejected, "Corrupt data is surfaced instead of discarded")
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(identifier: "UTC")!
        let history = [0, 1, 2, 4].map { StudyRecord(deckID: deckID, mode: .learn, seconds: 60, finishedAt: now.addingTimeInterval(Double(-$0) * 86400)) }
        check(Streak.days(history, now: now, calendar: calendar) == 3, "Streak counts consecutive days")
        print("\(passed) behavioral checks passed.")
    }
}
