# CardDock

A native Mac flashcard app. Make decks of terms and definitions, then study them six ways: flip through flashcards, learn them in adaptive rounds, take a graded practice test, race the clock in Match, spell what you hear, or type fast enough to stop falling cards in Drop. It works with [StudyDock](https://github.com/EdwardWritesCodeIGuess/StudyDock): open any quiz or test there and choose **Study Flashcards**.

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
| **Learn** | Rounds of seven cards. Each card is asked as multiple choice first, then you type it. A miss comes back later in the same round. Starts with your weakest cards. |
| **Test** | Pick how many questions and which kinds: true/false, multiple choice, written, matching. It's graded at the end, with the right answer shown under each miss. |
| **Match** | Pair six terms with their definitions as fast as you can. A wrong pair adds a second. Your best time is saved per deck. |
| **Spell** | Each answer is read aloud in its own language (with a slower option), with the other side shown as a hint. Type what you hear. Here every letter and accent counts: a miss shows the answer letter by letter with your mistakes marked, you type it correctly once, and the card comes back at the end. |
| **Drop** | A typing game. Cards fall from the top, and you type each answer before it lands. An exact answer clears a card the moment you finish typing; Return accepts a small typo. Every five cards the level goes up and cards fall faster. Three landings end the game, and you see the answers you missed. Best score saved per deck. |

**Typed answers are graded leniently.** Capitals, punctuation, extra spaces, leading articles ("the", "el", "la"…), and anything in parentheses are ignored. Answers with alternatives ("big; large") accept either one. A missing accent or a one-letter typo in a long word counts as right, with a note. If the grader still gets it wrong, click **I was right**.

**Progress is remembered per card**: *Not studied → Still learning → Almost there → Mastered*. Recognizing an answer moves a card up to *Almost there*. Typing it from memory after that masters it. Mastered cards come back for review after a few days, sooner if a test is close.

**Just for fun: Trenchcoat Guy.** Turn him on in Settings › Just for fun. A shady cartoon guy in a trenchcoat stands next to Flashcards, Learn, and Spell. Flip a card and he flashes you… the answer (his coat is lined with flashcards). Get one wrong and a boxing glove on a spring pops out of his coat, *boyoyoing*. Get one right and he shows off a gold medal. He's off until you turn him on, and his sound effects have their own switch.

## Making decks

- **Type them.** ⌘N, then fill in term and definition. Tab moves between boxes and ⌘Return adds a card.
- **Paste a list.** ⇧⌘I. One card per line, with term and definition split by a tab, a dash, a colon, or `=`. You can also set your own separator, or put each card on its own paragraph. A preview shows the cards before you add them. Lists copied from a spreadsheet, or exported as text from another flashcard app, paste straight in.
- **Open a file.** `.txt`, `.tsv`, or `.csv`.
- **From StudyDock.** Study Flashcards on an item with no deck offers a new deck pre-filled from the item's notes and attached files.

Decks can be exported as text or CSV (••• menu on a deck), or copied as text.

## With StudyDock

The apps are separate downloads in separate repositories, with separate libraries. They link to each other:

- **StudyDock → CardDock.** *Study Flashcards* on any item opens its deck, or offers to make one.
- **Link a deck.** *Link to StudyDock…* on a deck lets you pick the quiz or test it's for in StudyDock.
- **Countdown and daily goal.** A linked deck shows the date, days left, and how many cards to study each day to master the whole deck in time. **Study today's cards** runs Learn on just that day's share: the weakest cards, plus mastered ones due for a review before the test.
- **Review sessions.** *Plan a Review Session…* opens StudyDock's add sheet filled in, which then goes to Reminders like any homework.
- **Matching themes.** CardDock has the same six themes as StudyDock and follows StudyDock's theme when StudyDock opens it.

Linking decks and planning review sessions need StudyDock 2.1 or later. CardDock's Settings shows which StudyDock it found.

Walkthrough, edge cases, and what happens behind each button: [HOW-IT-WORKS.md](HOW-IT-WORKS.md). The link format, URL by URL: [INTEGRATION.md](INTEGRATION.md).

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘N / ⇧⌘I | New deck / new deck from pasted text |
| ⌘E | Edit the open deck |
| ⌥⌘1 – ⌥⌘6 | Flashcards, Learn, Test, Match, Spell, Drop |
| ⌘1 / ⌘2 | All decks / decks for StudyDock |
| Esc | Back to the deck, then back to the library |
| Space, ← → , S | Flip, sort or move, star (Flashcards) |
| 1 – 4, Return | Pick a choice, continue (Learn) |
| ⌘L | Hear it again (Spell) |
| ⌘P | Pause or resume (Drop) |

## Privacy

Decks stay on your Mac, in CardDock's sandboxed library. Nothing is uploaded, and the app has no network access. Read-aloud uses macOS's built-in voices.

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

- `Sources/CardDockCore`: models, importer, answer grading, Learn rounds, test builder, Match, and the StudyDock link contract. No UI.
- `Sources/CardDockApp`: SwiftUI screens and themes.
- `Scripts`: the build script, behavior checks, and icon drawing (`swift Scripts/make-icon.swift <folder>.iconset && iconutil -c icns <folder>.iconset -o Resources/CardDock.icns`).

To look around with sample decks that never touch your library: `open build/CardDock.app --args --demo`. To save a PNG of every screen: `open build/CardDock.app --args --demo --render-all <folder inside the app's container>`. To see what links from StudyDock do: `--demo --trace <folder>` (see [HOW-IT-WORKS.md](HOW-IT-WORKS.md#checking-it-yourself)).

### Releasing

Push a tag such as `v1.0.1`. The **Release** workflow builds a universal app, zips it, and attaches `CardDock.zip` to a GitHub release. That zip is what the one-line installer downloads. Builds are ad-hoc signed. Developer ID signing and notarization need an Apple Developer account (`CODE_SIGN_IDENTITY` is honored by `Scripts/build-mac.sh`).
