# How CardDock and StudyDock talk to each other

CardDock and [StudyDock](https://github.com/EdwardWritesCodeIGuess/StudyDock2) are separate apps in separate repositories. Each is sandboxed and keeps its own library. They never read each other's files. They only open each other's URLs, and anything that would save something in StudyDock opens a sheet you confirm first.

Either app works fine without the other. When the other one isn't installed, the buttons that need it offer a link to download it.

## What you can do

| Where | Action | What happens |
|---|---|---|
| StudyDock item → right-click → **Study Flashcards** (or **Flashcards** in the item sheet) | Sends `carddock://study` | CardDock opens the deck linked to that item. With no deck yet, it offers to make one, pre-filled with cards found in the item's notes and file text, or to link an existing deck. |
| CardDock deck → **Link to StudyDock…** | Sends `studydock://pick` | StudyDock lists what's coming up (same-class quizzes and tests first). Picking one sends `carddock://link` back. |
| CardDock linked deck → **Open in StudyDock** | Sends `studydock://task/<id>` | StudyDock opens the item. (This link existed before CardDock.) |
| CardDock linked deck → **Plan a Review Session…** | Sends `studydock://add` | StudyDock's add sheet opens filled in as homework, so it goes to Reminders. Nothing is saved until you press Add. Study Flashcards on that session opens the same deck. |

A linked deck shows the item's title, date, a day countdown, and a daily goal: the unmastered cards divided by the days left. Spaced-review intervals are shortened so at least one review falls before the test. StudyDock sends the item's current title and date with every Study Flashcards link, so CardDock's copy stays current.

When StudyDock opens CardDock it also sends its theme name. The two apps have the same themes, and CardDock switches to match unless that's turned off in CardDock's Settings.

## URL reference

Every value is percent-encoded. A literal `+` is sent as `%2B`. Dates are ISO 8601 (`2026-11-20T14:00:00Z`). IDs are UUIDs. Unknown fields are ignored, and a link that's missing a required field does nothing.

### Into CardDock (`carddock://`)

| URL | Required | Optional |
|---|---|---|
| `carddock://deck/<deck-id>` | | |
| `carddock://study?…` | `task` (StudyDock item id) | `title`, `subject`, `kind` (`homework`, `quiz`, `test`, or `project`), `due`, `source` (notes and file text, at most 40,000 characters), `theme` |
| `carddock://link?…` | `deck`, `task` | `title`, `subject`, `kind`, `due`, `theme` |

### Into StudyDock (`studydock://`)

| URL | Required | Optional |
|---|---|---|
| `studydock://task/<item-id>` | | |
| `studydock://add?…` | `title` | `id` (the new item uses this id; if it already exists, StudyDock just opens that item), `subject`, `kind`, `due`, `minutes` (5–180), `notes`, `deck` |
| `studydock://pick?…` | `deck` | `name`, `subject` |

## Where the code lives

- CardDock: `Sources/CardDockCore/StudyDockBridge.swift` parses `carddock://` links and builds `studydock://` ones. `Sources/CardDockApp/StudyDockLauncher.swift` opens them.
- StudyDock: `Sources/StudyDockCore/CardDock.swift` does the reverse. `Sources/StudyDockApp/CardDockBridge.swift` has the opener and the pick sheet.
- Both repositories' `Scripts/CoreChecks.swift` check their side of the contract, including `+`, `&`, accents, line breaks, and dates.
