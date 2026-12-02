# How CardDock and StudyDock talk to each other

CardDock and [StudyDock](https://github.com/EdwardWritesCodeIGuess/StudyDock) are separate apps in separate repositories. Each is sandboxed and keeps its own library. They never read each other's files. They only open each other's URLs, and anything that would save something in StudyDock opens a sheet you confirm first.

Either app works fine without the other. When the other one isn't installed, the buttons that need it offer a link to download it.

For a walkthrough of what each button does, see [HOW-IT-WORKS.md](HOW-IT-WORKS.md).

## Versions

`studydock://task` links work with every StudyDock 2. `add` and `pick` need StudyDock 2.1 or later, and `upcoming` and `cards` need 2.2. StudyDock declares the link version it understands in its `Info.plist` as `CardDockLinkVersion`: `1` for StudyDock 2.1, `2` for 2.2. CardDock reads that key from the StudyDock macOS would open every time before it sends a link, and compares it with `StudyDockBridge.minimumVersion(for:)`. When the key is missing, as in StudyDock 2.0, CardDock says StudyDock needs an update instead of sending a link StudyDock would ignore. Change the link format in both repositories together, and bump `StudyDockBridge.linkVersion` (CardDock) along with `CardDockLink.linkVersion` and the `Info.plist` key (StudyDock).

## What you can do

| Where | Action | What happens |
|---|---|---|
| StudyDock item → right-click → **Study Flashcards** (or **Flashcards** in the item sheet) | Sends `carddock://study` | CardDock opens the deck linked to that item. With no deck yet, it offers to make one, pre-filled with cards found in the item's notes and file text, or to link an existing deck. |
| CardDock deck → **Link to StudyDock…** | Sends `studydock://pick` | StudyDock lists what's coming up: same-class quizzes and tests first (class names match loosely, so a “Chem” deck finds “Chemistry Honors”; see `ClassName.swift`, which both apps share), then other quizzes and tests, then everything else, with overdue items last. Picking one sends `carddock://link` back. A StudyDock item has one deck, so linking another deck to it moves the link. |
| CardDock linked deck → **Open in StudyDock** | Sends `studydock://task/<id>` | StudyDock opens the item. (This link existed before CardDock.) |
| CardDock → **Up next from StudyDock** → **Refresh** | Sends `studydock://upcoming` without bringing StudyDock forward | StudyDock answers with `carddock://upcoming`: its unfinished quizzes, tests, and projects due from today through the next 45 days (at most 30). Only titles, classes, kinds, dates, and a count of note characters are sent, never the notes. CardDock ranks them and suggests a deck to make, link, or study. StudyDock 2.2 also adds the same list to `study` and `link` links as `upcoming`. If StudyDock's window was closed, macOS may reopen it behind CardDock. |
| CardDock suggestion → **Make Deck** | Sends `studydock://cards?task=<id>` | StudyDock sends its normal `carddock://study` link for that item, with its notes and file text, and CardDock offers the new deck. Without notes, CardDock opens the offer itself. |
| CardDock linked deck → **Plan a Review Session…** | Sends `studydock://add` | StudyDock's add sheet opens filled in as homework, so it goes to Reminders. Nothing is saved until you press Add. Study Flashcards on that session opens the same deck. |

A linked deck shows the item's title, date, a day countdown, and a daily goal: the unmastered cards divided by the days left. Spaced-review intervals are shortened so at least one review falls before the test. StudyDock sends the item's current title and date with every Study Flashcards link, so CardDock's copy stays current.

Both apps treat incoming links the same way. A link that arrives while you're adding or editing something waits until you save or cancel. A sheet that only shows something, or a notice, is closed and replaced. If StudyDock's window is closed, the link reopens it. StudyDock's main window is a single window, so links never open a second copy.

When StudyDock opens CardDock it also sends its theme name. The two apps have the same themes, and CardDock switches to match unless that's turned off in CardDock's Settings.

## URL reference

Every value is percent-encoded. A literal `+` is sent as `%2B`. Dates are ISO 8601 (`2026-11-20T14:00:00Z`). IDs are UUIDs. Unknown fields are ignored, and a link that's missing a required field does nothing.

### Into CardDock (`carddock://`)

| URL | Required | Optional |
|---|---|---|
| `carddock://deck/<deck-id>` | | |
| `carddock://study?…` | `task` (StudyDock item id) | `title`, `subject`, `kind` (`homework`, `quiz`, `test`, or `project`), `due`, `source` (notes and file text, at most 40,000 characters; a full link of about 120,000 characters has been tested), `theme` |
| `carddock://link?…` | `deck`, `task` | `title`, `subject`, `kind`, `due`, `theme`, `upcoming` |
| `carddock://upcoming?…` | `items`: a JSON array of `{id, title, subject, kind, due, notes}`, where `notes` is the number of characters of notes and file text | |

`study` also takes `upcoming`, in the same format as `items`.

### Into StudyDock (`studydock://`)

| URL | Required | Optional |
|---|---|---|
| `studydock://task/<item-id>` | | |
| `studydock://add?…` | `title` | `id` (the new item uses this id; if it already exists, StudyDock just opens that item), `subject`, `kind`, `due`, `minutes` (5–180), `notes`, `deck` |
| `studydock://pick?…` | `deck` | `name`, `subject` |
| `studydock://upcoming` | | |
| `studydock://cards?…` | `task` | |

## Where the code lives

- CardDock: `Sources/CardDockCore/StudyDockBridge.swift` parses `carddock://` links and builds `studydock://` ones. `Sources/CardDockApp/StudyDockLauncher.swift` checks the installed StudyDock and opens them.
- StudyDock: `Sources/StudyDockCore/CardDock.swift` does the reverse. `Sources/StudyDockApp/CardDockBridge.swift` has the opener and the pick sheet.
- Both repositories' `Scripts/CoreChecks.swift` check their side of the contract, including `+`, `&`, accents, line breaks, and dates.
- With `--demo --trace <folder>`, either app saves a picture of its windows after each link it receives. HOW-IT-WORKS.md explains how to use it.
