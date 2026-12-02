# How CardDock and StudyDock work together

StudyDock keeps track of what's due. CardDock is where you study for it. They're separate apps, in separate repositories, with separate libraries. They talk to each other only by opening links (`carddock://…` and `studydock://…`). Anything that would save something in StudyDock opens a sheet first, and nothing is saved until you press **Add**.

This page covers using the two apps together, then what happens behind each button. The exact link formats are in [INTEGRATION.md](INTEGRATION.md).

## What you need

| App | Version | Get it |
|---|---|---|
| CardDock | 1.0 or later | [Install](README.md#install) from this repository |
| StudyDock | 2.1 or later, the first version with CardDock links | [StudyDock repository](https://github.com/EdwardWritesCodeIGuess/StudyDock): the same one-line install |

To check, open CardDock's **Settings**. The StudyDock section says one of three things:

- **StudyDock 2.1.0 is installed**: everything works.
- **StudyDock 2.0.0 needs an update**: **Open in StudyDock** still works. **Link to StudyDock** and **Plan a Review Session** explain that StudyDock needs an update instead of sending a link it would ignore.
- **StudyDock isn't installed**: the StudyDock buttons offer a download link instead.

## The big picture

```mermaid
flowchart LR
    S["StudyDock<br/>your schoolwork"]
    C["CardDock<br/>your decks"]
    S -->|"Study Flashcards<br/>carddock://study"| C
    C -->|"Link to StudyDock<br/>studydock://pick"| S
    S -->|"you pick the quiz<br/>carddock://link"| C
    C -->|"Plan a Review Session<br/>studydock://add"| S
    C -->|"Open in StudyDock<br/>studydock://task"| S
```

## Using them together

### 1. Study a quiz or test with flashcards

In StudyDock, right-click any item and choose **Study Flashcards**, or open the item and click **Flashcards**.

- **The item already has a deck.** CardDock opens it. This also works for review sessions that CardDock added to StudyDock: they open the deck they were planned for.
- **No deck yet.** CardDock asks **Flashcards for "Chapter 5 quiz"** and offers two choices:
  - **Make a new deck.** The deck is named after the item and linked to it. It starts with cards found in the item's notes and in the text of its attached files. The editor opens so you can check and fix them before saving.
  - **Use a deck you already have.** Links that deck to the item. Decks from the same class are listed first (“Chem” counts as “Chemistry Honors”).

**How cards are found in notes.** Each line shaped like *term – definition* becomes a card. A tab, dash, colon, or `=` can separate the term from the definition, and bullets and numbering are removed. To avoid junk cards:

- Form blanks such as `Name: ____` or `Period: 3` are skipped.
- A line repeated on every page of a PDF, like a page header, counts once.
- If only one line in the notes looks like a card (say `Chapter 5 - pages 100-120`), it's treated as an ordinary note, and the new deck starts empty.

### 2. Link a deck you made in CardDock

On a deck page, click **Link to StudyDock…**. StudyDock comes forward and asks **What is "Cell organelles" for?** It lists what's coming up in this order:

1. Quizzes and tests in the deck's class.
2. Other quizzes and tests.
3. Everything else.

Overdue items go last. Click **Link** next to one and CardDock links the deck to it.

Each StudyDock item has at most one deck. Linking a second deck to the same quiz moves the link, and CardDock tells you which deck it moved from. To change or remove a link, use **Change ▾** on the deck.

### 3. What a linked deck shows

- **Countdown**: days until the quiz or test.
- **Daily goal**: cards not mastered yet ÷ days left, rounded up. For example, 12 cards and 5 days left means 3 cards a day.
- **Study today's cards**: one click starts Learn with just today's share. That's the daily goal's worth of your weakest cards, plus mastered cards due for a review. The button says how many of each.
- **Earlier reviews**: CardDock normally waits a few days before bringing a mastered card back. For a linked deck, it never waits more than half the time left before the test, so every card gets at least one review before the test.

### 4. Plan a review session

On a linked deck, click **Plan a Review Session…** and choose when and for how long. CardDock suggests a time:

- 6 PM the evening before the test, if that's sooner than tomorrow.
- Otherwise tomorrow at 4 PM.
- If the test is sooner than both, the next half hour at least 30 minutes away.

Click **Continue in StudyDock**. StudyDock's **Add schoolwork** sheet opens filled in:

- Title "Review: *deck name*".
- Type homework, so it goes to Reminders like any homework.
- Your chosen time and length.
- A note saying which cards to study.

Nothing is saved until you press **Add**. Later, **Study Flashcards** on that session brings you back to the same deck.

### 5. Go back to StudyDock

**Open in StudyDock** on a linked deck opens the item in StudyDock. If the item was deleted, StudyDock says so.

### 6. See which deck to make next

**Up next from StudyDock** sits at the top of All Decks (three suggestions) and For StudyDock (six). **Refresh** asks StudyDock what's coming up; StudyDock answers in the background without coming forward. Study Flashcards and Link from StudyDock 2.2 bring the list along too, so it's usually current already.

Only unfinished quizzes, tests, and projects in the next 30 days count. Each one gets a weight from 0 to 100, shown as High, Medium, or Low:

- **What it is:** a test 1, a quiz 0.7, a project 0.35.
- **How soon:** full weight within a day, half at four days, a quarter at ten.
- **How ready you are:** for a linked deck, multiplied by 0.2 + 0.8 × the share of cards not yet mastered, so a mastered deck still shows but sinks.

Then one button: **Make Deck** when nothing is linked (StudyDock sends the item's notes so the new deck starts with cards found there), **Link Deck** when an unlinked deck in the same class shares a word or number with the item's title (or is the only one in that class), or **Study** to run Learn on today's cards.

Class names match loosely, so you don't have to type them the same way in both apps: “Chem” counts as “Chemistry Honors”, “AP Bio” as “Biology”, “Spanish II” as “Spanish 2”, and “Precalc” as “Pre-Calculus”. Different numbers or a different first word keep classes apart, so “Algebra 1” isn't “Algebra 2” and “Pre-Calculus” isn't “Calculus”. The rule lives in `ClassName.swift`, with an identical copy in StudyDock.

### 7. Matching looks

Both apps have the same six themes (Classic Dock, Ocean, Sunrise, Lavender, Midnight, Graphite) plus Automatic. StudyDock sends its current theme with every link, and CardDock switches to match. To keep CardDock's own theme, turn off **Match StudyDock's theme** in CardDock's Settings.

## When things aren't simple

| Situation | What happens |
|---|---|
| The other app isn't installed | The button explains and offers a download link. |
| StudyDock is version 2.0 | Open in StudyDock works. Link and Plan say StudyDock needs an update. |
| The other app isn't running | The link starts it, and it opens straight to the right screen. |
| StudyDock's window is closed (it's only in the menu bar) | The window comes back, showing what the link asked for. |
| You're adding or editing something (StudyDock's add or edit sheet, or CardDock's deck editor) | The link waits and opens when you save or cancel. Nothing you typed is lost. |
| Something else is open (an item, the pick list, the offer, a notice) | It closes and is replaced by what the link asked for. |
| You renamed or moved the quiz in StudyDock | StudyDock sends the current title and date with every Study Flashcards link, so CardDock updates its copy the next time you use it. Until then, the deck shows the old date. |
| You deleted the StudyDock item | Open in StudyDock says the item is gone. The deck keeps its cards, and you can link it to something else. |
| You deleted the deck | Study Flashcards on the item offers to make a new one. |
| You cancel a review session in StudyDock's add sheet | Nothing is saved in StudyDock. |

## Under the hood

### Two apps, two libraries

Both apps are sandboxed, and each keeps its own library file:

- CardDock: `~/Library/Containers/com.edwardlink.CardDock/Data/Library/Application Support/CardDock/library.json`
- StudyDock: `~/Library/Containers/com.edwardlink.StudyDock/Data/Library/Application Support/StudyDock/library.json`

Neither app reads the other's files. For each linked deck, CardDock keeps a small copy of the StudyDock item: its ID, title, class, kind, and due date, plus the IDs of review sessions it planned. StudyDock keeps nothing about CardDock. Links are passed by macOS, so nothing goes over the network.

### The links

| Link | Sent by | When |
|---|---|---|
| `carddock://study?task=…&title=…&due=…&source=…` | StudyDock | Study Flashcards. `source` holds the notes and file text, at most 40,000 characters. |
| `carddock://link?deck=…&task=…&title=…&due=…` | StudyDock | After you pick an item for a deck |
| `carddock://deck/<id>` | anything | Opens a deck |
| `studydock://pick?deck=…&name=…&subject=…` | CardDock | Link to StudyDock… |
| `studydock://add?id=…&title=…&due=…&minutes=…&notes=…` | CardDock | Plan a Review Session… The new item uses `id`, which is how Study Flashcards on it finds the deck later. |
| `studydock://task/<id>` | CardDock | Open in StudyDock |
| `studydock://upcoming` | CardDock | Refresh in Up next from StudyDock. StudyDock answers without showing anything. |
| `carddock://upcoming?items=…` | StudyDock | The answer: what's coming up, as a JSON list of titles, classes, kinds, dates, and how much note text each has |
| `studydock://cards?task=…` | CardDock | Make Deck on a suggestion. StudyDock answers with its usual Study Flashcards link. |

StudyDock also sends its `theme` along. Every value is percent-encoded, a literal `+` is sent as `%2B`, and dates are ISO 8601. All fields are listed in [INTEGRATION.md](INTEGRATION.md).

### A round trip, step by step

This is what happens when you link a deck:

```mermaid
sequenceDiagram
    actor You
    participant C as CardDock
    participant M as macOS
    participant S as StudyDock
    You->>C: Link to StudyDock…
    C->>C: Is StudyDock installed and new enough?
    C->>M: open studydock://pick?deck=…&name=…
    M->>S: deliver the link (start StudyDock if needed)
    S->>You: "What is Cell organelles for?"
    You->>S: Link "Cell biology quiz"
    S->>M: open carddock://link?deck=…&task=…&title=…&due=…
    M->>C: deliver the link
    C->>C: save the link on the deck
    C->>You: countdown and daily goal
```

### How CardDock knows StudyDock is new enough

StudyDock 2.1's `Info.plist` contains `CardDockLinkVersion = 1`, and 2.2's contains `2`. Before sending a link, CardDock reads that value from the StudyDock that macOS would open: `pick` and `add` need 1, `upcoming` and `cards` need 2. It reads it fresh every time, so updating StudyDock takes effect without restarting CardDock. StudyDock 2.0 doesn't have the key, so CardDock explains the problem instead of sending a link StudyDock would ignore.

If the link format ever changes, bump the version in both repositories together:

- CardDock: `StudyDockBridge.linkVersion`.
- StudyDock: `CardDockLink.linkVersion` and `CardDockLinkVersion` in `Configuration/Info.plist`. A check in StudyDock's `Scripts/CoreChecks.swift` makes sure those two match.

### Links never interrupt typing

Both apps handle every incoming link the same way:

- **If you're adding or editing something**, the link is parked and opens when that sheet closes.
- **If a sheet that only shows something is open** (an item, the pick list, the offer, a notice), it's closed first. The new sheet then opens a moment later, because a Mac window shows one sheet at a time.

StudyDock's main window is a single window rather than a window group. A window group would open a second window for every link that arrives, and that window would show the same sheet again.

## How CardDock teaches

**Progress per card.** Each card moves through *Not studied → Still learning → Almost there → Mastered*.

- Recognizing an answer, by picking it in multiple choice or marking a flashcard *Know it*, lifts a card to *Almost there* at most.
- Typing the answer from memory after that masters it.
- A miss drops a card one level, but never below *Still learning*.

**When cards come back.** Cards that aren't mastered are always up for study. Mastered cards return after 4 days × (times right − times wrong), up to 14 days. For a linked deck, no card waits more than half the time left before the test.

**The six modes:**

- **Learn**: rounds of 7 cards, weakest first. Each card is multiple choice first, then typed. A miss comes back later in the same round. Cards already *Almost there* skip straight to typing. A card you've seen before says why it's back: missed a few cards ago, missed last round, or right in multiple choice and now typed.
  - **Hint** gives a clue first, then stronger help. For multiple choice the stronger help rules out wrong choices, the least likely first, until two are left. For typed answers it's the first letter of each word, then about half the letters. The first clue comes from Apple Intelligence when it's available; it's asked not to use any word from the answer, and CardDock checks anyway (forms like "shipping" for "ships" count) and asks once more, then falls back to the answer's shape ("2 words: 5 and 9 letters").
  - **Shift-click** a choice (or right-click › Rule Out) to cross it out; a crossed-out choice can't be picked by accident until you shift-click it back.
  - **Why it's wrong.** If your answer is another card's, it says whose. If it's a near miss, it says the spelling is off. If you had some of the key words, it says which ones are missing. Apple Intelligence then explains the difference and gives a way to remember it.
- **Test**: true/false, multiple choice, written, and matching (up to 5 pairs per question). It's graded at the end, with **I was right** for answers the grader got wrong.
- **Flashcards**: flip, sort into *Know it* and *Still learning*, then study only the misses.
- **Match**: pair terms against the clock. A wrong pair adds a second. Your ten fastest games per deck make a personal leaderboard (time, misses, date), and a new game shows its place on it. A best time from before the leaderboard stays on it as "earlier".
- **Spell**: hear the answer and type it. Unlike everywhere else, accents and every letter count. A miss shows the answer letter by letter, with letters you got in green, letters you missed in red, and extra ones struck through. You type it correctly once, and the card returns at the end. The read-aloud language is worked out from the whole side of the deck, so one short word isn't read with the wrong accent.
- **Drop**: cards fall; type each answer before it lands. Points are 10 × level, plus a bonus for clearing a card early. The level rises every 5 cards, and cards fall faster (12 seconds a screen at first, down to 4.5) and more of them at once (up to 4). Three landings end it. The game pauses when you switch apps.

Every mode except Match updates the same per-card progress (Flashcards when you sort cards), so a Drop game or a Spell round counts toward mastery and the daily goal.

**Trenchcoat Guy** (Settings › Just for fun, off by default) is a joke sidekick for Flashcards, Learn, and Spell. He flashes the answer when you flip a card, pops a boxing glove on a spring when you miss, and shows off a medal when you're right. He only reacts: grading and progress are the same with him on or off. He and his sound effects are drawn and made in code (`Sources/CardDockApp/TrenchcoatGuy.swift`), so there are no image or sound files.

**Lenient grading.** When checking typed answers, CardDock ignores:

- Capitals, punctuation, and extra spaces.
- Leading articles such as "the", "el", or "la".
- Anything in parentheses.

Answers with alternatives ("big; large", "big / large") accept either one. A missing accent, or one typo in a long word (two in a very long one), counts as right with a note.

## Importing from a link

**Import › From a Link…** (⇧⌘L) reads cards from a page. How it reads each kind of link (`LinkReader` in `Sources/CardDockCore/LinkImport.swift`):

| Link | How the cards are read |
|---|---|
| Quizlet set | The set page carries every card in its page data (`__NEXT_DATA__`, inside a JSON string under `studiableItems`). Each card has a term side and a definition side; a side that's only a picture can't be a card, so it's left out and counted in a note. If that data is missing, the term list on the page, then the schema.org flashcards Quizlet publishes for search engines (only the first ten). |
| Gizmos | Any link with a Gizmo's `resourceId` goes to its lesson page. The page lists the vocabulary ("dividend, divisor, …") and links a vocabulary sheet (`…Vocab.docx`, `…Vocab.pdf`). CardDock downloads the Word sheet (PDF if that fails), reads lines like "Dividend – a number that is divided…", and keeps only the listed words, so the examples under each one stay out. |
| Knowt | The card editors in the set's list, in pairs. |
| Kahoot | Kahoot's public quiz data (`create.kahoot.it/rest/kahoots/<id>/card`). Each question's right choices become the answer, separated by semicolons so either is accepted. |
| Google Docs / Sheets | Downloaded as text / CSV through Google's export links. A file that isn't shared with "Anyone with the link" comes back as a sign-in page, and CardDock says so. |
| Word, PDF, text, CSV | Downloaded and read with macOS's own converters. |
| Any other page | schema.org flashcards or glossary terms, then `<dl>` lists, then the biggest table, then lines of text. For lines, the separator (tab, dash, colon, equals) that makes the most real cards wins; labels like "Name:", "Directions:", or "Example:" don't count as terms. |

Pages open in a web view inside the sheet, kept out of sight. CardDock reads the page a few times as it settles (Quizlet's data is complete at once; other pages count as done when two reads in a row agree). If the page is a human check ("Press & Hold", "Just a moment…", CAPTCHA), the page appears so you can do it yourself, and CardDock keeps reading it until the cards show up. **Show Page** shows what it's reading at any time, which is also how you sign in to see a private or class set. Plain downloads of Quizlet and Gizmos pages get a CAPTCHA page instead, which is why a real web view is used.

CardDock never gets around these checks itself; you do them, the same as in a browser.

To try a link without touching your library: `open -a CardDock --args --demo --trace ~/Library/Containers/com.edwardlink.CardDock/Data/trace --link "<url>"`. What it found goes in `link.log` in that folder, with a picture of the sheet.

Checked this way on Dec 2, 2026, in the app:

- A 20-card public Quizlet set: all 20 cards, in order, in about 2 seconds. No human check came up that time; that path (the page appearing for "Press & Hold") is covered by the behavior checks, not yet by a real Quizlet check.
- A Gizmos lesson link and a Gizmos launch link: the 4 vocabulary words with their definitions, without the examples.
- A Knowt set (39 terms: 37 cards, one wordless card and one repeat noted), a 22-question Kahoot, a Gizmos vocabulary sheet linked directly (17 of 17), and a public Google Doc.
- Not a link, and a page with no terms: each says so.

## Checking it yourself

Each repository has behavior checks that run with only Apple's command-line tools. Both include their side of the link contract.

```sh
bash Scripts/check-core.sh    # CardDock: 121 checks. StudyDock: 24 checks.
```

To watch real links arrive, use **trace mode**. It only works together with `--demo`, so your library is never touched. After each link, the app saves a picture of every open window and a line in `trace.log`.

```sh
# CardDock: the folder has to be inside its sandbox container.
open -a CardDock --args --demo --trace ~/Library/Containers/com.edwardlink.CardDock/Data/trace
open "carddock://study?task=$(uuidgen)&title=Chapter%205%20quiz&source=Magna%20Carta%20-%201215%0AFeudalism%3A%20land%20for%20service"
```

StudyDock has the same mode (`--demo --trace ~/Library/Containers/com.edwardlink.StudyDock/Data/trace`). In trace mode only, both apps also take these debug links:

- `…://debug/snap` saves pictures without doing anything else.
- `…://debug/cancel` closes sheets as Cancel would.
- `…://debug/send?url=…` sends a link to the other app the way its buttons do.
- `studydock://debug/close` closes StudyDock's window, to test the menu-bar case.

Checked this way on Nov 30, 2026:

- Each app was started by a link.
- Links arrived while each app was open, while a sheet was open, and while you were adding or editing.
- A link arrived with StudyDock's window closed.
- A 120,000-character link containing accents, Chinese characters, emoji, and `&+%#` came through.
- CardDock correctly spotted an installed StudyDock 2.0 as too old.

## Where the code lives

| | CardDock (this repository) | StudyDock |
|---|---|---|
| Link format | `Sources/CardDockCore/StudyDockBridge.swift` | `Sources/StudyDockCore/CardDock.swift` |
| Opening links and the version check | `Sources/CardDockApp/StudyDockLauncher.swift` | `Sources/StudyDockApp/CardDockBridge.swift` |
| Receiving links | `handle(_:)` in `Sources/CardDockApp/MainWindow.swift` | `handle(_:)` in `Sources/StudyDockApp/MainWindow.swift` |
| Waiting while you edit | `AppState.receive` in `Sources/CardDockApp/CardDockApp.swift` | `AppState.receive` in `Sources/StudyDockApp/StudyDockApp.swift` |
| Screens | `Sources/CardDockApp/StudyDockSheets.swift` (offer, review session), `DeckPage.swift` (linked deck card) | `CardPickView` in `CardDockBridge.swift`, the Flashcards button in `TaskDetail.swift` |
| Cards from notes | `CardImporter.cards(inNotes:)` in `Sources/CardDockCore/Importer.swift` | |
| Cards from a link | `LinkReader` in `Sources/CardDockCore/LinkImport.swift`, `LinkImportSheet.swift` | |
