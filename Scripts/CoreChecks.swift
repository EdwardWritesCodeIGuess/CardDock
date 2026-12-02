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
        // Learn: telling you when a card is dealt again
        var again = LearnSession(cards: Array(cards.prefix(4)), roundSize: 4, seed: 11)
        again.startRound()
        let missedCard = again.current()!
        check(again.redeal(for: missedCard.cardID) == nil, "A card's first showing isn't a redeal")
        again.answer(missedCard, correct: false)
        while let next = again.current(), next.cardID != missedCard.cardID { again.answer(next, correct: true) }
        check(again.redeal(for: missedCard.cardID) == .missedEarlier, "A missed card coming back in the round says so")
        again.answer(again.current()!, correct: false)
        while !again.roundOver { again.answer(again.current()!, correct: true) }
        again.startRound()
        check(again.redeal(for: missedCard.cardID) == .missedLastRound, "A card missed last round says so")
        let typedNext = again.queue.first { $0 != missedCard.cardID }
        check(typedNext.map { again.redeal(for: $0) } == .nowTyped, "A card right in multiple choice says it's now typed")

        // Hints never give the answer away
        check(Coach.leaks("Think of the cell's shipping center.", answer: "Packages and ships proteins"), "A hint using a form of an answer word leaks")
        check(!Coach.leaks("Think of the cell's post office that labels and sends things out.", answer: "Packages and ships proteins"), "A hint about the idea doesn't leak")
        check(Coach.leaks("It's the Golgi apparatus!", answer: "Golgi apparatus") && Coach.leaks("Starts like golgi", answer: "Golgi apparatus"), "Naming a short answer leaks")
        check(!Coach.leaks("This is how a cell gets energy out of what it eats.", answer: "Releases energy from food through cellular respiration"), "One shared word from a long definition is allowed")
        let golgi = Coach.builtInHints(for: "Golgi apparatus")
        check(golgi.count == 3 && golgi[0] == "2 words: 5 and 9 letters." && golgi[1].hasPrefix("G _ _ _ _") && golgi.allSatisfy { !$0.lowercased().contains("golgi") }, "Built-in hints go from shape to first letters to half the letters")
        check(Coach.builtInHints(for: "Releases energy from food through cellular respiration").last == "It begins: “Releases energy from …”", "Long answers get first letters, then their opening words")
        check(Coach.builtInHints(for: "ox").allSatisfy { $0 != "o x" }, "A tiny answer is never spelled out")
        let choices = ["Builds proteins", "Packages and ships proteins", "Stores water", "Holds DNA"]
        check(!Coach.ruleOutOrder(options: choices, answer: "Packages and ships proteins").contains(1) && Coach.ruleOutOrder(options: choices, answer: "Packages and ships proteins").last == 0, "Ruling out keeps the answer and leaves the closest wrong one for last")
        check(Coach.tidy("Hint: \"Think of a post office.\"") == "Think of a post office.", "Model replies lose labels and quotes")

        // Why it's wrong
        let organelles = [Card(term: "Ribosome", definition: "Builds proteins from amino acids"), Card(term: "Golgi apparatus", definition: "Packages and ships proteins"), Card(term: "Vacuole", definition: "Stores water, food, and waste")]
        let golgiQuestion = LearnQuestion(cardID: organelles[1].id, prompt: "Golgi apparatus", answer: "Packages and ships proteins", format: .written)
        let mixup = Coach.whyWrong(given: "Builds proteins from amino acids", question: golgiQuestion, answerWith: .definition, cards: organelles)
        check(mixup?.contains("Ribosome") == true, "Choosing another card's definition says whose it is")
        let backwards = LearnQuestion(cardID: organelles[1].id, prompt: "Packages and ships proteins", answer: "Golgi apparatus", format: .written)
        check(Coach.whyWrong(given: "ribosome", question: backwards, answerWith: .term, cards: organelles)?.contains("Builds proteins") == true, "Typing another card's term says what that term means")
        check(Coach.whyWrong(given: "Golgi aparatis", question: backwards, answerWith: .term, cards: organelles)?.hasPrefix("Close") == true, "A near miss is called a spelling slip")
        check(Coach.whyWrong(given: "it ships stuff", question: golgiQuestion, answerWith: .definition, cards: organelles)?.contains("“packages”") == true, "A partial answer says what's missing")
        check(Coach.whyWrong(given: "", question: golgiQuestion, answerWith: .definition, cards: organelles) == nil, "Don't know has nothing to explain")

        // Match leaderboard
        var board = Deck(title: "Board", cards: cards)
        board.bestMatchTime = 20
        check(board.matchLeaderboard.count == 1 && board.matchLeaderboard[0].date == nil, "A best time from before the leaderboard is kept")
        check(board.addMatchRun(MatchRun(time: 15, misses: 0, pairs: 6, date: now)) == 1 && board.bestMatchTime == 15, "A faster game takes first place")
        for time in stride(from: 21.0, through: 30.0, by: 1) { board.addMatchRun(MatchRun(time: time, misses: 1, pairs: 6, date: now)) }
        check(board.matchLeaderboard.count == 10 && board.matchLeaderboard.map(\.time) == board.matchLeaderboard.map(\.time).sorted(), "The board keeps ten, fastest first")
        check(board.addMatchRun(MatchRun(time: 99, misses: 9, pairs: 6, date: now)) == nil && board.addMatchRun(MatchRun(time: 16, misses: 0, pairs: 6, date: now)) == 2, "Slow games miss the board; others get their place")

        // What's coming up in StudyDock
        let soonTest = UpcomingItem(id: UUID(), title: "Chem test: periodic table", subject: "Chemistry", kind: "test", due: now.addingTimeInterval(86400 * 2), notes: 900)
        let laterQuiz = UpcomingItem(id: UUID(), title: "Spanish quiz", subject: "Spanish", kind: "quiz", due: now.addingTimeInterval(86400 * 9))
        let homework = UpcomingItem(id: UUID(), title: "Worksheet", subject: "Math", kind: "homework", due: now.addingTimeInterval(86400))
        let past = UpcomingItem(id: UUID(), title: "Old test", subject: "Math", kind: "test", due: now.addingTimeInterval(-86400 * 2))
        let decoded = UpcomingItem.decodeList(UpcomingItem.encodeList([soonTest, laterQuiz]))
        check(decoded?.count == 2 && decoded?[0].id == soonTest.id && abs((decoded?[0].due ?? now).timeIntervalSince(soonTest.due)) < 1 && decoded?[0].notes == 900, "Upcoming lists round-trip")
        let reply = StudyDockBridge.build("carddock", "upcoming", ["items": UpcomingItem.encodeList([soonTest])])
        check(StudyDockBridge.parse(reply).map { if case .upcoming(let items) = $0 { return items.count == 1 } else { return false } } == true, "Upcoming answers parse")
        let carrying = StudyDockBridge.study(item, upcoming: [soonTest, laterQuiz])
        check(StudyDockBridge.upcoming(in: carrying)?.count == 2 && StudyDockBridge.upcoming(in: url) == nil, "Study links can carry what's coming up")
        check(StudyDockBridge.minimumVersion(for: "task") == 0 && StudyDockBridge.minimumVersion(for: "pick") == 1 && StudyDockBridge.minimumVersion(for: "upcoming") == 2 && StudyDockBridge.minimumVersion(for: "cards") == 2, "Each StudyDock link needs the right version")
        var spanishDeck = Deck(title: "Unit 3 vocabulary", subject: "Spanish", cards: Array(cards.prefix(4)))
        spanishDeck.studyDock = StudyDockLink(taskID: laterQuiz.id, title: laterQuiz.title, kind: "quiz", due: laterQuiz.due)
        let advice = Advisor.advise([laterQuiz, homework, past, soonTest], decks: [spanishDeck], now: now)
        check(advice.map(\.item.id) == [soonTest.id, laterQuiz.id], "Advice skips homework and past items, sooner tests first")
        check(advice.first?.action == .make && advice.last?.action == .study(spanishDeck.id), "No deck means make one; a linked deck means study it")
        for i in spanishDeck.cards.indices { spanishDeck.cards[i].progress.mastery = .mastered }
        let ready = Advisor.advise([laterQuiz], decks: [spanishDeck], now: now)[0].weight
        check(ready < advice.last!.weight, "A deck you've mastered matters less")
        let gatsby = Deck(title: "Gatsby chapters 1-3", subject: "English", cards: Array(cards.prefix(3)))
        let gatsbyQuiz = UpcomingItem(id: UUID(), title: "Gatsby quiz", subject: "English", kind: "quiz", due: now.addingTimeInterval(86400 * 3))
        check(Advisor.advise([gatsbyQuiz], decks: [gatsby], now: now).first?.action == .link(gatsby.id), "An unlinked deck in the same class is suggested for linking")
        check(Advisor.urgency(days: 0.5) == 1 && Advisor.urgency(days: 4) == 0.5, "Urgency is full within a day and half at four days")

        let sameClasses = [("Chem", "Chemistry Honors"), ("AP Bio", "Biology"), ("Spanish II", "Spanish 2"), ("Precalc", "Pre-Calculus"),
                           ("Biology (Period 3)", "bio"), ("Chemistry Period 3", "Chem"), ("10th grade math", "Math 10"),
                           ("Pre-AP Biology", "Biology"), ("ELA", "English 10"), ("Comp Sci", "AP Computer Science"), ("english", "English")]
        check(sameClasses.allSatisfy { ClassName.same($0.0, $0.1) && ClassName.same($0.1, $0.0) }, "Short and fancy class names still match")
        let otherClasses = [("Algebra 1", "Algebra 2"), ("Pre-Calculus", "Calculus"), ("US History", "World History"), ("Chem", "Biochemistry"),
                            ("Pre-Algebra", "Precalc"), ("Biology", "Chemistry"), ("", ""), ("Chem", "")]
        check(otherClasses.allSatisfy { !ClassName.same($0.0, $0.1) && !ClassName.same($0.1, $0.0) }, "Different classes don't match")
        let ions = Deck(title: "Polyatomic ions", subject: "Chem", cards: Array(cards.prefix(3)))
        let unitTest = UpcomingItem(id: UUID(), title: "Unit 4 test", subject: "Chemistry Honors", kind: "test", due: now.addingTimeInterval(86400 * 6))
        check(Advisor.advise([unitTest], decks: [ions], now: now).first?.action == .link(ions.id), "A deck in “Chem” is suggested for a “Chemistry Honors” test")

        // Importing from a link
        func web(_ text: String) -> URL { URL(string: text)! }
        check(LinkReader.link(in: "quizlet.com/13483842/cell-organelles-flash-cards/")?.absoluteString == "https://quizlet.com/13483842/cell-organelles-flash-cards/", "A bare quizlet.com address is a link")
        check(LinkReader.link(in: "study this https://quizlet.com/1/a-flash-cards/ thanks")?.host == "quizlet.com" && LinkReader.link(in: "http://example.com/x")?.scheme == "https", "The link inside a message is found, and http becomes https")
        check(LinkReader.link(in: "mitosis - cell division") == nil && !LinkReader.isOnlyLink("cell: unit\nhttps://a.com") && LinkReader.isOnlyLink(" https://quizlet.com/1/x/ "), "Lists aren't links")
        check(LinkReader.route(for: web("https://quizlet.com/13483842/cell-organelles-flash-cards/")) == .page(web("https://quizlet.com/13483842/cell-organelles-flash-cards/"), site: .quizlet), "Quizlet sets open as pages")
        check(LinkReader.route(for: web("https://gizmos.explorelearning.com/find-gizmos/launch-gizmo?resourceId=1002")) == .page(web("https://gizmos.explorelearning.com/find-gizmos/lesson-info?resourceId=1002"), site: .gizmos), "A Gizmo link goes to its lesson page")
        check(LinkReader.route(for: web("https://docs.google.com/document/d/abc123/edit?usp=sharing")) == .download(web("https://docs.google.com/document/d/abc123/export?format=txt"), kind: .text, source: "Google Docs"), "Google Docs download as text")
        check(LinkReader.route(for: web("https://docs.google.com/spreadsheets/d/xyz/edit#gid=42")) == .download(web("https://docs.google.com/spreadsheets/d/xyz/export?format=csv&gid=42"), kind: .csv, source: "Google Sheets"), "Google Sheets download the right tab as CSV")
        check(LinkReader.route(for: web("https://docs.google.com/spreadsheets/d/e/2PACX-1v/pubhtml")) == .download(web("https://docs.google.com/spreadsheets/d/e/2PACX-1v/pub?output=csv"), kind: .csv, source: "Google Sheets"), "Published sheets download as CSV")
        check(LinkReader.route(for: web("https://create.kahoot.it/details/cell-organelles/bc86e97f-bfaf-4b65-b2a8-89a2b3824120")) == .download(web("https://create.kahoot.it/rest/kahoots/bc86e97f-bfaf-4b65-b2a8-89a2b3824120/card/?includeKahoot=true"), kind: .kahoot, source: "Kahoot"), "Kahoot links read the quiz's data")
        check(LinkReader.route(for: web("https://el-gizmos.s3.amazonaws.com/grizzly/materials/CellStructureVocab.docx")) == .download(web("https://el-gizmos.s3.amazonaws.com/grizzly/materials/CellStructureVocab.docx"), kind: .word, source: "el-gizmos.s3.amazonaws.com"), "Word files download")

        // Shaped like a real Quizlet set page: the cards sit in a JSON string inside the page data.
        func side(_ label: String, _ id: Int, _ text: String?) -> [String: Any] {
            ["sideId": id, "label": label, "media": text.map { [["type": 1, "plainText": $0, "languageCode": "en"]] } ?? [["type": 2, "url": "https://o.quizlet.com/x.jpg"]]]
        }
        let items: [[String: Any]] = [
            ["id": 2, "rank": 1, "isDeleted": false, "cardSides": [side("word", 1, "Cell Membrane"), side("definition", 2, "a thin layer around the cytoplasm of a cell")]],
            ["id": 1, "rank": 0, "isDeleted": false, "cardSides": [side("word", 1, "Ribosomes"), side("definition", 2, "small round structures that make proteins")]],
            ["id": 3, "rank": 2, "isDeleted": false, "cardSides": [side("word", 1, "Label the nucleus"), side("definition", 2, nil)]],
            ["id": 4, "rank": 3, "isDeleted": true, "cardSides": [side("word", 1, "Gone"), side("definition", 2, "deleted card")]],
        ]
        let redux = String(data: try JSONSerialization.data(withJSONObject: ["studyModesCommon": ["studiableData": ["studiableItems": items]]]), encoding: .utf8)!
        let nextData = String(data: try JSONSerialization.data(withJSONObject: ["props": ["pageProps": ["setTitle": "Cell Organelles Flashcards", "dehydratedReduxStateKey": redux]]]), encoding: .utf8)!
        let quizletPage = PageSnapshot(url: "https://quizlet.com/13483842/cell-organelles-flash-cards/", title: "Cell Organelles Flashcards | Quizlet", nextData: nextData,
                                       text: "Cell Organelles\nTerms in this set (3)\nRibosomes")
        let quizlet = LinkReader.read(quizletPage, site: .quizlet)
        check(quizlet?.cards.map(\.term) == ["Ribosomes", "Cell Membrane"] && quizlet?.title == "Cell Organelles" && quizlet?.source == "Quizlet", "Quizlet sets import in order, without deleted cards")
        check(quizlet?.notes.count == 1 && quizlet?.notes.first?.contains("1 card has only a picture") == true, "Picture-only Quizlet cards are left out with a note")
        let ld = #"{"@context":"https://schema.org/","@type":"Quiz","hasPart":[{"@type":"Question","eduQuestionType":"Flashcard","text":"Ribosomes","acceptedAnswer":{"@type":"Answer","text":"small round structures that make proteins"}},{"@type":"Question","text":"Nucleus &amp; DNA","acceptedAnswer":{"@type":"Answer","text":"holds the <b>DNA</b>"}}]}"#
        let structured = LinkReader.read(PageSnapshot(url: "https://quizlet.com/1/x/", title: "Cells | Quizlet", jsonLD: [ld]), site: .quizlet)
        check(structured?.cards.map(\.definition) == ["small round structures that make proteins", "holds the DNA"] && structured?.cards[1].term == "Nucleus & DNA", "Without page data, schema.org flashcards are read, HTML removed")
        check(LinkReader.read(PageSnapshot(url: "https://quizlet.com/1/x/", sides: ["uno", "one", "dos", "two"]), site: .quizlet)?.cards.map(\.term) == ["uno", "dos"], "Quizlet's term list is the last resort")
        check(LinkReader.read(PageSnapshot(url: "https://knowt.com/flashcards/1", title: "T cells Flashcards | Knowt", sides: ["What do naive B cells become?", "plasma cells", "What is a synapse?", "a junction"], text: "39 Terms"), site: .knowt)?.notes.first?.contains("2 of this set’s 39") == true, "Knowt sets import, saying when some terms were missing")

        let knowt = LinkReader.read(PageSnapshot(url: "https://knowt.com/flashcards/1", sides: ["B cells become?", "plasma cells\n\n\n\nmemory B cells  ", "Label this", "", "Synapse", "a junction", "Synapse", "a junction"], text: "4 Terms"), site: .knowt)
        check(knowt?.cards.map(\.definition) == ["plasma cells\nmemory B cells", "a junction"] && knowt?.notes == ["1 card has a side with no words (usually a picture), so it was left out.", "1 card was in the set twice, so it’s in once."], "Blank lines are tidied; wordless and repeated cards are counted, not blamed on the site")
        check(LinkReader.title(fileName: "CellStructureVocab.docx") == "Cell Structure Vocab" && LinkReader.title(fileName: "unit_3 vocab.txt") == "unit 3 vocab" && LinkReader.title(fileName: "export.txt") == "", "File names make readable titles")
        let blocked = PageSnapshot(url: "https://quizlet.com/1/x/", title: "Access to this page has been denied", text: "Before we continue...\nPress & Hold to confirm you are\na human (and not a bot).")
        check(LinkReader.blocker(blocked) == "Quizlet wants to check that you’re a person." && LinkReader.read(blocked, site: .quizlet) == nil, "A human check is spotted")
        check(LinkReader.blocker(PageSnapshot(url: "https://a.com", title: "Glossary", text: "This site is protected by reCAPTCHA and the Google Privacy Policy.")) == nil, "Mentioning reCAPTCHA isn't a human check")

        let table = PageSnapshot(url: "https://teacher.example.com/unit3", title: "Unit 3 Vocabulary - Mr. Smith", heading: "Unit 3 Vocabulary",
                                 tables: [[["Term", "Definition"], ["la sala", "the living room"], ["la cocina", "the kitchen"], ["el baño", "the bathroom"]], [["Mon", "Tue"]]])
        let fromTable = LinkReader.read(table, site: .web)
        check(fromTable?.cards.count == 3 && fromTable?.cards[0].term == "la sala" && fromTable?.title == "Unit 3 Vocabulary" && fromTable?.source == "teacher.example.com", "Any page: the biggest table, without its header row")
        check(LinkReader.read(PageSnapshot(url: "https://a.com", definitionLists: [[["osmosis", "water crossing a membrane"], ["diffusion", "spreading out"]]]), site: .web)?.cards.count == 2, "Any page: definition lists")
        let notesPage = PageSnapshot(url: "https://a.com/notes", title: "Notes", text: "Home\nAbout\nName: ________\nDirections: Read the chapter.\nMitosis – cell division making two identical cells\nMeiosis – cell division making sex cells\nGamete – a sex cell\nExample: a sperm cell")
        check(LinkReader.read(notesPage, site: .web)?.cards.map(\.term) == ["Mitosis", "Meiosis", "Gamete"], "Any page: term lines, skipping worksheet labels and examples")
        check(LinkReader.read(PageSnapshot(url: "https://a.com", title: "News", text: "Welcome to our site\nRead more stories"), site: .web) == nil, "A page with no terms has no cards")

        // The real text of a Gizmos vocabulary sheet (No Alien Left Behind), and its lesson page.
        let sheet = "Vocabulary: No Alien Left Behind\n\nVocabulary\n\n\t•\tDividend – a number that is divided by another number.\n\t•\tExample: 20 ÷ 4 = 5. The dividend is 20.\n\t•\tExample: 9 ÷ 2 = 4 R1. The dividend is 9.\n\n\t•\tDivisor – a number that divides another number.\n\t•\tExample: 20 ÷ 4 = 5. The divisor is 4.\n\n\t•\tQuotient – the result of division.\n\t•\tExample: 9 ÷ 2 = 4 R1. The quotient is 4, and the remainder is 1.\n\n\t•\tRemainder – the number “left over” when two numbers are divided.\n\t•\tA remainder can also be expressed as a fraction; the remainder is the numerator, and the divisor is the denominator."
        let lessonPage = PageSnapshot(url: "https://gizmos.explorelearning.com/find-gizmos/lesson-info?resourceId=1002", title: "Lesson Info for No Alien Left Behind (Division with Remainders) | ExploreLearning Gizmos",
                                      heading: "No Alien Left Behind (Division with Remainders)",
                                      links: [.init(text: "MS Word", href: "https://el-gizmos.s3.amazonaws.com/grizzly/materials/NoAlienLeftBehindSE.docx"),
                                              .init(text: "PDF", href: "https://el-gizmos.s3.amazonaws.com/grizzly/materials/NoAlienLeftBehindVocab.pdf"),
                                              .init(text: "MS Word", href: "https://el-gizmos.s3.amazonaws.com/grizzly/materials/NoAlienLeftBehindVocab.docx")],
                                      text: "Learning Objectives\nModel division of whole numbers.\n\nVOCABULARY\n\ndividend, divisor, quotient, remainder, factor\n\nLesson Materials")
        let lesson = LinkReader.gizmosLesson(lessonPage)
        check(lesson?.terms == ["dividend", "divisor", "quotient", "remainder", "factor"] && lesson?.sheets.map(\.pathExtension) == ["docx", "pdf"] && lesson?.title == "No Alien Left Behind (Division with Remainders)", "A Gizmos lesson's words and vocabulary sheet are found, Word first")
        let gizmo = lesson.flatMap { LinkReader.gizmos($0, sheet: sheet) }
        check(gizmo?.cards.map(\.term) == ["Dividend", "Divisor", "Quotient", "Remainder"] && gizmo?.cards[2].definition == "the result of division.", "Gizmos definitions come from the sheet, without the examples")
        check(gizmo?.notes.first?.contains("factor") == true, "A listed word the sheet doesn't define is named")
        check(LinkReader.fileCards(sheet, kind: .word).count == 4, "A vocabulary sheet opened directly reads the same")
        check(LinkReader.fileCards("Term,Definition\nosmosis,water crossing a membrane\n\"cell, plant\",has a wall\n", kind: .csv).map(\.term) == ["osmosis", "cell, plant"], "Sheets as CSV, without a header row")

        // Shaped like Kahoot's public quiz data.
        let kahootData = try JSONSerialization.data(withJSONObject: ["kahoot": ["title": "Cell Organelles", "questions": [
            ["type": "quiz", "question": "Plants absorb sunlight using which <b>organelle</b>?", "choices": [["answer": "Chloroplast", "correct": true], ["answer": "Nucleus", "correct": false]]],
            ["type": "multiple_select_quiz", "question": "Which are in animal cells?", "choices": [["answer": "Nucleus", "correct": true], ["answer": "Cell wall", "correct": false], ["answer": "Mitochondria", "correct": true]]],
            ["type": "survey", "question": "Did you like this?", "choices": [["answer": "Yes", "correct": false]]],
            ["type": "content", "title": "Info slide"],
        ] as [Any]]])
        let kahoot = LinkReader.kahoot(kahootData)
        check(kahoot?.cards.map(\.definition) == ["Chloroplast", "Nucleus; Mitochondria"] && kahoot?.cards[0].term == "Plants absorb sunlight using which organelle?" && kahoot?.title == "Cell Organelles", "Kahoot questions become cards with their right answers")
        check(kahoot?.notes.first?.hasPrefix("2 slides") == true, "Polls and info slides are left out with a note")

        print("\(passed) behavioral checks passed.")
    }
}
