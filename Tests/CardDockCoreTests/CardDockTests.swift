import XCTest
@testable import CardDockCore

final class CardDockTests: XCTestCase {
    func testImportDetectsSeparators() {
        XCTAssertEqual(CardImporter.parse("a\tone\nb\ttwo").separator, .tab)
        XCTAssertEqual(CardImporter.parse("- a - one\n- b - two").cards.map(\.term), ["a", "b"])
        XCTAssertEqual(CardImporter.parse("dog, a pet").separator, .comma)
    }

    func testCSVRoundTrip() {
        let cards = [Card(term: "x, \"y\"", definition: "line\nbreak")]
        let back = CardImporter.parseCSV(CardImporter.csv(cards))
        XCTAssertEqual(back.first?.term, "x, \"y\"")
        XCTAssertEqual(back.first?.definition, "line\nbreak")
    }

    func testGrading() {
        XCTAssertEqual(AnswerGrader.grade("The Kitchen", expected: "kitchen"), .correct)
        XCTAssertTrue(AnswerGrader.grade("jardin", expected: "el jardín").isRight)
        XCTAssertEqual(AnswerGrader.grade("cat", expected: "car"), .wrong)
        XCTAssertTrue(AnswerGrader.grade("large", expected: "big; large").isRight)
    }

    func testMasteryNeedsATypedAnswer() {
        var progress = CardProgress()
        progress.record(correct: true, written: false)
        progress.record(correct: true, written: false)
        XCTAssertEqual(progress.mastery, .familiar)
        progress.record(correct: true, written: true)
        XCTAssertEqual(progress.mastery, .mastered)
    }

    func testLearnFinishes() {
        let cards = (1...9).map { Card(term: "t\($0)", definition: "d\($0)") }
        var session = LearnSession(cards: cards, seed: 1)
        var steps = 0
        while !session.isFinished && steps < 200 {
            steps += 1
            if session.roundOver { session.startRound(); continue }
            if let q = session.current() { session.answer(q, correct: true) }
        }
        XCTAssertTrue(session.isFinished)
    }

    func testTestScoring() {
        let cards = (1...8).map { Card(term: "t\($0)", definition: "d\($0)") }
        let questions = TestBuilder.build(cards, count: 8, kinds: [.written], seed: 2)
        var responses: [Int: TestResponse] = [:]
        for q in questions { var r = TestResponse(); r.text = q.answer; responses[q.id] = r }
        XCTAssertEqual(TestBuilder.score(questions, responses).percent, 100)
    }

    func testMatchPenalty() {
        let cards = (1...6).map { Card(term: "t\($0)", definition: "d\($0)") }
        var game = MatchGame(cards: cards, seed: 3)
        let first = game.tiles[0]
        let wrong = game.tiles.first { $0.cardID != first.cardID }!
        game.tap(first.id)
        XCTAssertEqual(game.tap(wrong.id), .missed)
        XCTAssertEqual(game.penalty, 1)
    }

    func testStudyDockLinks() throws {
        let item = StudyDockItem(id: UUID(), title: "Quiz + lab", subject: "Bio", kind: "quiz", due: Date(timeIntervalSince1970: 1_800_000_000))
        guard case .study(let parsed, let source, _)? = StudyDockBridge.parse(StudyDockBridge.study(item, source: "a - b")) else { return XCTFail() }
        XCTAssertEqual(parsed, item)
        XCTAssertEqual(source, "a - b")
        XCTAssertNil(StudyDockBridge.parse(URL(string: "carddock://study")!))
    }

    func testCardsFromStudyDockNotes() {
        let notes = "Name: ____\nPeriod: 3\nla cocina - the kitchen\nel baño - the bathroom\nla cocina - the kitchen"
        XCTAssertEqual(CardImporter.cards(inNotes: notes).map(\.term), ["la cocina", "el baño"])
        XCTAssertTrue(CardImporter.cards(inNotes: "Chapter 5 - pages 100-120").isEmpty)
    }

    func testReviewTimeComesBeforeTheTest() throws {
        var utc = Calendar(identifier: .gregorian); utc.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = try XCTUnwrap(StudyDockBridge.date("2026-11-16T10:00:00Z"))
        let test = try XCTUnwrap(StudyDockBridge.date("2026-11-17T09:00:00Z"))
        XCTAssertEqual(ReviewTime.suggest(before: test, now: now, calendar: utc), StudyDockBridge.date("2026-11-16T18:00:00Z"))
    }
    func testSpellIsStrictAboutLetters() {
        XCTAssertTrue(Spelling.isExact("El Baño", answer: "el baño"))
        XCTAssertFalse(Spelling.isExact("el bano", answer: "el baño"))
        var session = SpellSession(cards: [Card(term: "la sala", definition: "the living room")], seed: 1)
        XCTAssertNotEqual(session.answer("la salla"), .correct)
        XCTAssertFalse(session.isFinished)
        XCTAssertEqual(session.answer("la sala"), .correct)
        XCTAssertTrue(session.isFinished)
    }

    func testLinkImport() throws {
        let link = try XCTUnwrap(LinkReader.link(in: "quizlet.com/123456789/cells-flash-cards/"))
        XCTAssertEqual(LinkReader.route(for: link), .page(link, site: .quizlet))
        let table = PageSnapshot(url: "https://a.com", tables: [[["Term", "Definition"], ["uno", "one"], ["dos", "two"]]])
        XCTAssertEqual(LinkReader.read(table, site: .web)?.cards.map(\.term), ["uno", "dos"])
        let lesson = GizmosLesson(title: "Cell Structure", terms: ["cell wall", "vacuole"], sheets: [])
        let sheet = "\t•\tCell wall – the rigid, porous outer layer of a plant cell.\n\t•\tExample: a plant cell\n\t•\tVacuole – a vesicle that stores water."
        XCTAssertEqual(LinkReader.gizmos(lesson, sheet: sheet)?.cards.map(\.term), ["Cell wall", "Vacuole"])
        XCTAssertNotNil(LinkReader.blocker(PageSnapshot(url: "https://quizlet.com/1/x/", title: "Just a moment...")))
    }

    func testDropClearsAndEnds() {
        var game = DropGame(cards: [Card(term: "uno", definition: "one"), Card(term: "dos", definition: "two")], answerWith: .term, seed: 4)
        _ = game.tick(0.02)
        guard let drop = game.drops.first else { return XCTFail("A card should be falling") }
        XCTAssertFalse(game.submit(drop.answer).isEmpty)
        var guardrail = 0
        while !game.isOver && guardrail < 5000 { _ = game.tick(0.25); guardrail += 1 }
        XCTAssertTrue(game.isOver)
        XCTAssertEqual(game.lives, 0)
    }
}
