# CardDock

A native Mac flashcard app. Make decks of terms and definitions (or paste a link to a Quizlet set, a Gizmos lesson, or another page and get its cards), then study them six ways: flip through flashcards, learn them in adaptive rounds, take a graded practice test, race the clock in Match, spell what you hear, or type fast enough to stop falling cards in Drop. It works with [StudyDock](https://github.com/EdwardWritesCodeIGuess/StudyDock): open any quiz or test there and choose **Study Flashcards**.

## Install

Open **Terminal** (⌘Space, type `Terminal`, press Return), paste this line, and press Return:

```sh
curl -fsSL https://raw.githubusercontent.com/EdwardWritesCodeIGuess/CardDock/main/install.sh | bash
```

That downloads CardDock, puts it in Applications, and opens it.

- Needs macOS 14 or later.
- If no ready-made download exists yet, the installer builds the app on your Mac. That takes about a minute and needs Apple's free command-line tools. The installer opens the window that installs them if they're missing.
- To update later, run the same line again. Your decks are kept, and the previous app goes to the Trash.

## Study modes

| | |
|---|---|
| **Flashcards** | Click or press Space to flip. Sort cards into *Know it* (→) and *Still learning* (←), then study only the ones you missed. Shuffle, starred-only, choose which side is the front, and have cards read aloud in their own language. |
| **Learn** | Rounds of seven cards. Each card is asked as multiple choice first, then you type it. A miss comes back later in the same round, with a note saying so ("Try this one again"). Starts with your weakest cards. **Hint** (⇧⌘H) gives a clue that never contains the answer, then stronger ones: the answer's first letters, or ruling out wrong choices. Shift-click a choice to cross it out yourself. A wrong answer comes with *why it's wrong*, such as "that's the Ribosome's definition", plus a way to remember the right one. |
| **Test** | Pick how many questions and which kinds: true/false, multiple choice, written, matching. It's graded at the end, with the right answer shown under each miss. |
| **Match** | Pair six terms with their definitions as fast as you can. A wrong pair adds a second. Each deck keeps a personal leaderboard of your ten fastest games, with misses and dates, and shows where a new game placed. |
| **Spell** | Each answer is read aloud in its own language (with a slower option), with the other side shown as a hint. Type what you hear. Here every letter and accent counts: a miss shows the answer letter by letter with your mistakes marked, you type it correctly once, and the card comes back at the end. |
| **Drop** | A typing game. Cards fall from the top, and you type each answer before it lands. An exact answer clears a card the moment you finish typing; Return accepts a small typo. Every five cards the level goes up and cards fall faster. Three landings end the game, and you see the answers you missed. Best score saved per deck. |

**Typed answers are graded leniently.** Capitals, punctuation, extra spaces, leading articles ("the", "el", "la"…), and anything in parentheses are ignored. Answers with alternatives ("big; large") accept either one. A missing accent or a one-letter typo in a long word counts as right, with a note. If the grader still gets it wrong, click **I was right**.

**Progress is remembered per card**: *Not studied → Still learning → Almost there → Mastered*. Recognizing an answer moves a card up to *Almost there*. Typing it from memory after that masters it. Mastered cards come back for review after a few days, sooner if a test is close.

**Hints and explanations use Apple Intelligence when your Mac has it**, on the Mac itself; nothing is sent anywhere. Every hint is checked before it's shown, and one that names the answer, or a form of a word in it, is thrown away. Without Apple Intelligence, or with it turned off in Settings › Studying, Learn uses built-in hints (the answer's shape, first letters, ruled-out choices) and built-in explanations (which card a wrong answer belongs to, a spelling slip, or the part you left out). A typed answer you got with a hint counts as right in the round but doesn't make the card *Mastered*.

**Just for fun: Trenchcoat Guy.** Turn him on in Settings › Just for fun. A shady cartoon guy in a trenchcoat stands next to Flashcards, Learn, and Spell. Flip a card and he flashes you… the answer (his coat is lined with flashcards). Get one wrong and a boxing glove on a spring pops out of his coat, *boyoyoing*. Get one right and he shows off a gold medal. He's off until you turn him on, and his sound effects have their own switch.

## Making decks

- **Type them.** ⌘N, then fill in term and definition. Tab moves between boxes and ⌘Return adds a card.
- **Paste a list.** ⇧⌘I. One card per line, with term and definition split by a tab, a dash, a colon, or `=`. You can also set your own separator, or put each card on its own paragraph. A preview shows the cards before you add them. Lists copied from a spreadsheet, or exported as text from another flashcard app, paste straight in.
- **From a link.** ⇧⌘L, or **Import › From a Link…**. Paste a link and CardDock gets the cards from the page:
  - **Quizlet**: a set's link (the one with a number in it, like `quizlet.com/123456789/…`). Every card comes in, in order. Cards that are only a picture are left out, with a note saying how many.
  - **Gizmos**: any link to a Gizmo. CardDock opens its lesson page, reads the vocabulary words, and gets their definitions from the Gizmo's vocabulary sheet, leaving out the examples.
  - **Knowt** flashcard sets, and **Kahoot** quizzes (each question becomes a card with its right answer; polls and info slides are left out).
  - **Google Docs and Sheets** shared with anyone who has the link, and links straight to Word, PDF, text, or CSV files.
  - **Any other page**: flashcard data the page publishes for search engines, a table, a glossary, or lines like "mitosis – cell division". Worksheet labels like "Name:" or "Example:" are skipped.

  A preview shows the cards and a title; click a card to leave it out. Pages open inside CardDock, out of sight. If a site wants you to sign in or prove you're a person (Quizlet sometimes shows "Press & Hold"), the page appears in the sheet so you can do it, and CardDock carries on by itself. A link pasted into **Paste a List** offers to do the same.
- **Open a file.** `.txt`, `.tsv`, or `.csv`.
- **From StudyDock.** Study Flashcards on an item with no deck offers a new deck pre-filled from the item's notes and attached files.
- **Keep a picture beside you.** Drop pictures (a periodic table, a map, a diagram) anywhere on the deck editor, or click **Add Pictures…**. They float in the editor's bottom-right corner while you type cards: swipe or use the arrows to move between them, click one to see it large (pinch, double-click, or ⌘+ / ⌘− to zoom), or fold the shelf away. They're saved with the deck in CardDock's library.

Decks can be exported as text or CSV (••• menu on a deck), or copied as text.

## With StudyDock

The apps are separate downloads in separate repositories, with separate libraries. They link to each other:

- **StudyDock → CardDock.** *Study Flashcards* on any item opens its deck, or offers to make one.
- **Link a deck.** *Link to StudyDock…* on a deck lets you pick the quiz or test it's for in StudyDock.
- **Countdown and daily goal.** A linked deck shows the date, days left, and how many cards to study each day to master the whole deck in time. **Study today's cards** runs Learn on just that day's share: the weakest cards, plus mastered ones due for a review before the test.
- **Review sessions.** *Plan a Review Session…* opens StudyDock's add sheet filled in, which then goes to Reminders like any homework.
- **Which deck to make next.** *Up next from StudyDock*, at the top of All Decks and For StudyDock, asks StudyDock what's coming up and ranks it: tests count more than quizzes, quizzes more than projects, sooner matters more, and a deck you've mostly mastered matters less. Each suggestion has one button: **Make Deck** (from the item's notes when StudyDock has some), **Link Deck** when one of your decks looks like it's for that item, or **Study** for a linked deck with cards left to learn.
- **Matching themes.** CardDock has the same six themes as StudyDock and follows StudyDock's theme when StudyDock opens it.

Linking decks and planning review sessions need StudyDock 2.1 or later, and deck suggestions need StudyDock 2.2. CardDock's Settings shows which StudyDock it found.

Walkthrough, edge cases, and what happens behind each button: [HOW-IT-WORKS.md](HOW-IT-WORKS.md). The link format, URL by URL: [INTEGRATION.md](INTEGRATION.md).

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘N / ⇧⌘I / ⇧⌘L | New deck / new deck from pasted text / new deck from a link |
| ⌘E | Edit the open deck |
| ⌥⌘1 – ⌥⌘6 | Flashcards, Learn, Test, Match, Spell, Drop |
| ⌘1 / ⌘2 | All decks / decks for StudyDock |
| Esc | Back to the deck, then back to the library |
| Space, ← → , S | Flip, sort or move, star (Flashcards) |
| 1 – 4, Return | Pick a choice, continue (Learn) |
| ⇧⌘H, Shift-click | Hint, rule out a choice (Learn) |
| ⌘L | Hear it again (Spell) |
| ⌘P | Pause or resume (Drop) |

## Privacy

Decks and reference pictures stay on your Mac, in CardDock's sandboxed library. Nothing is uploaded. CardDock only goes online when you import from a link: it opens that page (and, for a Gizmo, its vocabulary sheet), the way a browser would, and nothing else. Sign-ins and "are you a person" checks done in the import sheet are remembered inside CardDock's sandbox, like a browser's cookies. Read-aloud uses macOS's built-in voices, and hints use Apple Intelligence's on-device model. The list of what's coming up that StudyDock sends holds only titles, classes, kinds, and dates, never notes.

## Building from source

Needs macOS 14 or later and Apple's command-line tools (`xcode-select --install`). Xcode, third-party packages, and API keys aren't needed.

```sh
git clone https://github.com/EdwardWritesCodeIGuess/CardDock.git
cd CardDock
bash install.sh              # build, install into Applications, open
bash Scripts/build-mac.sh    # or just build build/CardDock.app
bash Scripts/check-core.sh   # run the behavior checks
```

Layout:

- `Sources/CardDockCore`: models, importer, reading cards from links (`LinkImport.swift`), answer grading, Learn rounds, built-in hints and explanations (`Coach.swift`), test builder, Match and its leaderboard, deck suggestions (`Advice.swift`), and the StudyDock link contract. No UI.
- `Sources/CardDockApp`: SwiftUI screens and themes.
- `Scripts`: the build script, behavior checks, and icon drawing (`swift Scripts/make-icon.swift <folder>.iconset && iconutil -c icns <folder>.iconset -o Resources/CardDock.icns`).

To look around with sample decks that never touch your library: `open build/CardDock.app --args --demo`. To save a PNG of every screen: `open build/CardDock.app --args --demo --render-all <folder inside the app's container>`. To see what links from StudyDock do: `--demo --trace <folder>` (see [HOW-IT-WORKS.md](HOW-IT-WORKS.md#checking-it-yourself)). Add `--link <url>` to import from a link at launch; the result goes in `link.log`.

### Releasing

Push a tag such as `v1.0.1`. The **Release** workflow builds a universal app, zips it, and attaches `CardDock.zip` to a GitHub release. That zip is what the one-line installer downloads. Builds are ad-hoc signed. Developer ID signing and notarization need an Apple Developer account (`CODE_SIGN_IDENTITY` is honored by `Scripts/build-mac.sh`).
