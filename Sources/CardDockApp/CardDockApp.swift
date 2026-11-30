import SwiftUI
import CardDockCore

enum Section: Hashable {
    case all, studyDock, subject(String), settings
    var title: String {
        switch self {
        case .all: return "All Decks"
        case .studyDock: return "For StudyDock"
        case .subject(let name): return name
        case .settings: return "Settings"
        }
    }
}

/// What the deck editor should open with.
struct EditRequest: Identifiable {
    let id = UUID()
    var deck: Deck
    var isNew: Bool
    var startWithImport = false
}

/// "Study Flashcards" arrived from StudyDock for an item that has no deck yet.
struct StudyDockOffer: Identifiable {
    let id = UUID()
    var item: StudyDockItem
    var source: String?
}

@MainActor
final class AppState: ObservableObject {
    @Published var section: Section = .all
    @Published var deckID: UUID?
    @Published var mode: StudyMode?
    @Published var editing: EditRequest?
    @Published var offer: StudyDockOffer?
    @Published var scheduling: UUID?
    @Published var query = ""
    @Published var toast: String?
    @Published var studyDockMissing = false
    private var toastRun = 0

    func open(_ deck: UUID, mode: StudyMode? = nil) { deckID = deck; self.mode = mode }
    func newDeck(importing: Bool = false, subject: String = "") {
        editing = EditRequest(deck: Deck(title: "", subject: subject, cards: importing ? [] : [Card(term: "", definition: ""), Card(term: "", definition: "")]), isNew: true, startWithImport: importing)
    }

    func flash(_ text: String) {
        toast = text
        toastRun += 1
        let run = toastRun
        Task {
            try? await Task.sleep(for: .seconds(2.6))
            if run == toastRun { toast = nil }
        }
    }
}

@MainActor
enum MainWindowOpener {
    static func show(_ openWindow: OpenWindowAction) {
        NSApp.activate(ignoringOtherApps: true)
        let existing = NSApp.windows.first { ($0.identifier?.rawValue.hasPrefix("main") ?? false) && ($0.isVisible || $0.isMiniaturized) }
        if let existing {
            if existing.isMiniaturized { existing.deminiaturize(nil) }
            existing.makeKeyAndOrderFront(nil)
        } else { openWindow(id: "main") }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // SwiftPM executables need explicit activation when packaged outside Xcode.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        if ProcessInfo.processInfo.arguments.contains("--demo"), let folder = Preview.value("--render-all") {
            Task { @MainActor in Preview.renderAll(into: folder) }
        }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct CardDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var store = DeckStore(demo: ProcessInfo.processInfo.arguments.contains("--demo"))
    @StateObject private var app = AppState()

    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        WindowGroup("CardDock", id: "main") {
            Themed { MainWindow() }
                .environmentObject(store).environmentObject(app)
                .frame(minWidth: 900, minHeight: 620)
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        .defaultSize(width: 1160, height: 800)
        .commands { AppCommands(store: store, app: app) }
    }
}

struct AppCommands: Commands {
    @ObservedObject var store: DeckStore
    @ObservedObject var app: AppState
    @Environment(\.openWindow) private var openWindow

    private func show() { MainWindowOpener.show(openWindow) }
    private var deck: Deck? { store.deck(app.deckID) }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Deck…") { show(); app.newDeck() }.keyboardShortcut("n", modifiers: .command)
            Button("New Deck from Text…") { show(); app.newDeck(importing: true) }.keyboardShortcut("i", modifiers: [.command, .shift])
            Divider()
            Button("Show Main Window") { show() }.keyboardShortcut("0", modifiers: .command)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { show(); app.deckID = nil; app.section = .settings }.keyboardShortcut(",", modifiers: .command)
        }
        CommandMenu("Go") {
            Button("All Decks") { show(); app.deckID = nil; app.mode = nil; app.section = .all }.keyboardShortcut("1", modifiers: .command)
            Button("For StudyDock") { show(); app.deckID = nil; app.mode = nil; app.section = .studyDock }.keyboardShortcut("2", modifiers: .command)
            Divider()
            Button("Back to Deck") { app.mode = nil }.disabled(app.mode == nil)
        }
        CommandMenu("Study") {
            ForEach(Array(StudyMode.allCases.enumerated()), id: \.element) { index, mode in
                Button(mode.title) { show(); app.mode = mode }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [.command, .option])
                    .disabled(deck.map { $0.cards.count < (mode == .match ? 2 : 1) } ?? true)
            }
            Divider()
            Button("Edit Deck…") { if let deck { app.editing = EditRequest(deck: deck, isNew: false) } }
                .keyboardShortcut("e", modifiers: .command).disabled(deck == nil)
        }
    }
}
