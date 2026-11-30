import SwiftUI
import CardDockCore

struct MainWindow: View {
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @AppStorage("theme") private var themeID = Theme.automaticID
    @AppStorage("matchStudyDockTheme") private var matchTheme = true

    var body: some View {
        NavigationSplitView {
            Sidebar().navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 270)
        } detail: {
            ZStack(alignment: .bottom) {
                DockStyle.paper.ignoresSafeArea()
                if let deck = store.deck(app.deckID) {
                    if let mode = app.mode { StudyHost(deck: deck, mode: mode).id("\(deck.id)-\(mode)") }
                    else { DeckPage(deckID: deck.id) }
                } else if app.section == .settings { SettingsPage() }
                else { LibraryPage() }
                if let toast = app.toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.system(.subheadline, design: .rounded, weight: .medium))
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .foregroundStyle(DockStyle.onAccent)
                        .background(DockStyle.accent, in: Capsule())
                        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.2), value: app.toast)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { app.newDeck(importing: true) } label: { Label("Import", systemImage: "square.and.arrow.down") }
                        .help("New deck from pasted text (⇧⌘I)")
                    Button { app.newDeck() } label: { Label("New Deck", systemImage: "plus") }.help("New deck (⌘N)")
                }
            }
            .searchable(text: $app.query, placement: .toolbar, prompt: "Search decks and cards")
            .toolbarBackground(DockStyle.paper, for: .windowToolbar)
        }
        .sheet(item: $app.editing) { request in DeckEditor(request: request).environmentObject(store).environmentObject(app) }
        .sheet(item: $app.offer) { offer in StudyDockOfferView(offer: offer).environmentObject(store).environmentObject(app) }
        .sheet(item: Binding(get: { app.scheduling.map(DeckRef.init) }, set: { app.scheduling = $0?.id })) { ref in
            ScheduleSessionView(deckID: ref.id).environmentObject(store).environmentObject(app)
        }
        .alert("CardDock", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("OK", role: .cancel) { store.message = nil }
        } message: { Text(store.message ?? "") }
        .alert("StudyDock isn’t installed", isPresented: $app.studyDockMissing) {
            Button("Get StudyDock") { NSWorkspace.shared.open(StudyDockLauncher.downloadPage) }
            Button("Not Now", role: .cancel) {}
        } message: { Text("StudyDock is the free schoolwork planner CardDock works with. Install it to link decks to your quizzes and tests.") }
        .onOpenURL(perform: handle)
        .onChange(of: app.query) { _, query in
            if !query.isEmpty { app.mode = nil; app.deckID = nil; if app.section == .settings { app.section = .all } }
        }
        .onAppear { Preview.apply(to: app, store: store) }
    }

    private func handle(_ url: URL) {
        guard let request = StudyDockBridge.parse(url) else { return }
        switch request {
        case .openDeck(let id):
            if store.deck(id) != nil { app.open(id) } else { store.message = "That deck is no longer in CardDock." }
        case .study(let item, let source, let theme):
            adopt(theme)
            store.refresh(from: item)
            if let deck = store.deck(forTask: item.id) { app.open(deck.id) }
            else { app.offer = StudyDockOffer(item: item, source: source) }
        case .link(let deckID, let item, let theme):
            adopt(theme)
            guard store.deck(deckID) != nil else { store.message = "That deck is no longer in CardDock."; return }
            store.link(deckID, to: item)
            app.open(deckID)
            app.flash("Linked to “\(item.title)”")
        }
    }

    private func adopt(_ theme: String?) {
        guard matchTheme, let theme, theme == Theme.automaticID || Theme.all.contains(where: { $0.id == theme }) else { return }
        themeID = theme
    }
}

struct DeckRef: Identifiable { let id: UUID }

/// `--demo --page <name> --snapshot <file.png>` renders one screen to an image and quits. Used to check the UI.
@MainActor
enum Preview {
    static func value(_ flag: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: flag), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
    static var page: String? { value("--page") }

    static func apply(to app: AppState, store: DeckStore) {
        guard store.demo else { return }
        configure(page, app: app, store: store)
        guard let path = value("--snapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") ?? false }) else { NSApp.terminate(nil); return }
            let target = window.attachedSheet ?? window
            if let view = target.contentView?.superview ?? target.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                view.cacheDisplay(in: view.bounds, to: bitmap)
                if let png = bitmap.representation(using: .png, properties: [:]) { try? png.write(to: URL(fileURLWithPath: path)) }
            }
            NSApp.terminate(nil)
        }
    }
}

extension Preview {
    static let pages = ["all", "deck", "flashcards", "learn", "test", "match", "editor", "import", "offer", "schedule", "studydock", "settings"]

    static func configure(_ page: String?, app: AppState, store: DeckStore) {
        let first = store.decks.first
        switch page {
        case "deck": app.deckID = first?.id
        case "studydock": app.section = .studyDock
        case "settings": app.section = .settings
        case "editor": app.editing = first.map { EditRequest(deck: $0, isNew: false) }
        case "import": app.newDeck(importing: true)
        case "offer":
            app.offer = StudyDockOffer(item: StudyDockItem(id: UUID(), title: "Chapter 5 quiz", subject: "History", kind: "quiz", due: Date().addingTimeInterval(86400 * 3)),
                                       source: "Study these terms:\n- Magna Carta - 1215 charter limiting the king's power\n- Feudalism: land-for-service system\n- Black Death — plague pandemic of 1347–1351\nBring a pencil.")
        case "schedule": app.deckID = first?.id; app.scheduling = first?.id
        case let name?:
            if let mode = StudyMode(rawValue: name) { app.deckID = first?.id; app.mode = mode }
        default: break
        }
    }

    /// `--demo --render-all <folder>` draws every page into off-screen windows and saves a PNG of
    /// each, without needing SwiftUI to open a window. Used to check the UI from scripts.
    static func renderAll(into folder: String) {
        var remaining = pages
        var keep: [NSWindow] = []
        func next() {
            guard !remaining.isEmpty else { NSApp.terminate(nil); return }
            let page = remaining.removeFirst()
            let store = DeckStore(demo: true), app = AppState()
            configure(page, app: app, store: store)
            let root = Themed { MainWindow() }.environmentObject(store).environmentObject(app).frame(width: 1160, height: 800)
            let window = NSWindow(contentRect: NSRect(x: -4000, y: 0, width: 1160, height: 800), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: root)
            window.orderFrontRegardless()
            keep.append(window)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) {
                let target = window.attachedSheet ?? window
                if let view = target.contentView?.superview ?? target.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: bitmap)
                    let url = URL(fileURLWithPath: folder).appendingPathComponent("\(page).png")
                    try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
                }
                window.attachedSheet.map { window.endSheet($0) }
                window.orderOut(nil)
                next()
            }
        }
        next()
    }
}

struct Sidebar: View {
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 9) {
                Image(systemName: "rectangle.on.rectangle.angled").font(.title3).foregroundStyle(DockStyle.accent)
                Text("CardDock").font(.system(size: 20, weight: .bold, design: .rounded))
            }.padding(.horizontal, 10).padding(.top, 6).padding(.bottom, 16)

            SectionLabel("Library").padding(.horizontal, 10).padding(.bottom, 4)
            row(.all, symbol: "square.stack", count: store.decks.count)
            row(.studyDock, symbol: "graduationcap", count: store.linked.count)

            if !store.subjects.isEmpty {
                SectionLabel("Classes").padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 4)
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(store.subjects, id: \.self) { subject in
                            row(.subject(subject), symbol: "folder", count: store.decks.filter { $0.subject.caseInsensitiveCompare(subject) == .orderedSame }.count)
                        }
                    }
                }.frame(maxHeight: 260).fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 12)
            DockCard(padding: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "flame.fill").foregroundStyle(store.streak > 0 ? DockStyle.warning : DockStyle.muted)
                        Text(store.streak == 1 ? "1-day streak" : "\(store.streak)-day streak").font(.subheadline.weight(.semibold))
                    }
                    Text(store.minutesToday > 0 ? "\(store.minutesToday) min studied today" : "Nothing studied yet today").font(.caption).foregroundStyle(DockStyle.muted)
                    if store.cardsDue > 0 { Text("\(store.cardsDue) \(store.cardsDue == 1 ? "card" : "cards") to study").font(.caption).foregroundStyle(DockStyle.muted) }
                }
            }.padding(.bottom, 8)
            row(.settings, symbol: "gearshape", count: nil)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(DockStyle.paper)
    }

    private func row(_ section: Section, symbol: String, count: Int?) -> some View {
        let selected = app.section == section && app.deckID == nil
        return Button {
            app.section = section; app.deckID = nil; app.mode = nil; app.query = ""
        } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 20)
                Text(section.title).lineLimit(1)
                Spacer()
                if let count, count > 0 { Text("\(count)").font(.caption.monospacedDigit()).foregroundStyle(selected ? DockStyle.onAccent.opacity(0.85) : DockStyle.muted) }
            }
            .font(.system(size: 13, weight: selected ? .semibold : .regular))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .foregroundStyle(selected ? DockStyle.onAccent : DockStyle.ink)
            .background(selected ? DockStyle.accent : Color.clear, in: RoundedRectangle(cornerRadius: 9))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 9))
    }
}

struct LibraryPage: View {
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState

    private var decks: [Deck] {
        let query = app.query.trimmed
        var list: [Deck]
        switch app.section {
        case .studyDock: list = store.linked
        case .subject(let name): list = store.decks.filter { $0.subject.caseInsensitiveCompare(name) == .orderedSame }
        default: list = store.decks.sorted { ($0.lastStudied ?? $0.updatedAt) > ($1.lastStudied ?? $1.updatedAt) }
        }
        guard !query.isEmpty else { return list }
        return store.decks.filter { deck in
            deck.title.localizedCaseInsensitiveContains(query) || deck.subject.localizedCaseInsensitiveContains(query)
                || deck.cards.contains { $0.term.localizedCaseInsensitiveContains(query) || $0.definition.localizedCaseInsensitiveContains(query) }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(app.query.isEmpty ? app.section.title : "Results for “\(app.query)”").font(.system(size: 28, weight: .semibold, design: .rounded))
                    Text(subtitle).foregroundStyle(DockStyle.muted)
                }
                if app.section == .studyDock && app.query.isEmpty { StudyDockIntro() }
                if decks.isEmpty { empty } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 14)], spacing: 14) {
                        ForEach(decks) { deck in DeckTile(deck: deck) }
                    }
                }
            }.padding(28).frame(maxWidth: 1100, alignment: .leading)
        }
    }

    private var subtitle: String {
        if !app.query.isEmpty { return decks.count == 1 ? "1 deck" : "\(decks.count) decks" }
        switch app.section {
        case .studyDock: return "Decks linked to a quiz or test in StudyDock, soonest first."
        case .subject: return "\(decks.count) \(decks.count == 1 ? "deck" : "decks") in this class."
        default:
            let cards = store.decks.reduce(0) { $0 + $1.cards.count }
            return "\(store.decks.count) \(store.decks.count == 1 ? "deck" : "decks") · \(cards) cards"
        }
    }

    @ViewBuilder private var empty: some View {
        DockCard {
            VStack(alignment: .leading, spacing: 12) {
                if !app.query.isEmpty {
                    Text("Nothing matches “\(app.query)”.").font(.headline)
                    Button("Clear search") { app.query = "" }.buttonStyle(SecondaryButtonStyle())
                } else if app.section == .studyDock {
                    Text("No decks are linked to StudyDock yet.").font(.headline)
                    Hint("In StudyDock, right-click a quiz or test and choose Study Flashcards. Or open any deck here and click Link to StudyDock.")
                } else {
                    Text("Make your first deck").font(.headline)
                    Hint("Type cards one by one, or paste a list where each line is a term and a definition separated by a tab, a dash, or a colon. Exports from other flashcard apps paste straight in.")
                    HStack {
                        Button { app.newDeck() } label: { Label("New deck", systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
                        Button { app.newDeck(importing: true) } label: { Label("Paste a list", systemImage: "doc.on.clipboard") }.buttonStyle(SecondaryButtonStyle())
                    }
                }
            }
        }
    }
}

struct StudyDockIntro: View {
    @EnvironmentObject private var app: AppState
    var body: some View {
        DockCard(padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "graduationcap.fill").font(.title2).foregroundStyle(DockStyle.accent)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Works with StudyDock").font(.headline)
                    Hint("Choose Study Flashcards on any StudyDock item to open its deck here, or to make one from the item's notes and files. A linked deck shows a countdown to the quiz and how many cards to study each day.")
                    if !StudyDockLauncher.isInstalled {
                        Button("Get StudyDock") { NSWorkspace.shared.open(StudyDockLauncher.downloadPage) }.buttonStyle(SecondaryButtonStyle()).padding(.top, 4)
                    }
                }
            }
        }
    }
}

struct DeckTile: View {
    var deck: Deck
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @State private var hovered = false
    @State private var deleting = false

    var body: some View {
        Button { app.open(deck.id) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if !deck.subject.isEmpty { SubjectPill(text: deck.subject) }
                    Spacer()
                    Text("\(deck.cards.count) \(deck.cards.count == 1 ? "card" : "cards")").font(.caption).foregroundStyle(DockStyle.muted)
                }
                Text(deck.title).font(.system(size: 17, weight: .semibold, design: .rounded)).multilineTextAlignment(.leading).lineLimit(2)
                if let link = deck.studyDock { LinkBadge(link: link) }
                MasteryBar(deck: deck).frame(height: 6)
                Text(masteryLine).font(.caption).foregroundStyle(DockStyle.muted)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(hovered ? DockStyle.accent.opacity(0.6) : DockStyle.line, lineWidth: hovered ? 1.2 : 0.8))
        }
        .buttonStyle(ResponsiveButtonStyle(radius: 16))
        .onHover { hovered = $0 }
        .contextMenu {
            ForEach(StudyMode.allCases) { mode in
                Button { app.open(deck.id, mode: mode) } label: { Label(mode.title, systemImage: mode.symbol) }.disabled(deck.cards.count < (mode == .match ? 2 : 1))
            }
            Divider()
            Button { app.editing = EditRequest(deck: deck, isNew: false) } label: { Label("Edit…", systemImage: "pencil") }
            Button { if let copy = store.duplicate(deck.id) { app.flash("Made “\(copy.title)”") } } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
            Divider()
            Button(role: .destructive) { deleting = true } label: { Label("Delete…", systemImage: "trash") }
        }
        .confirmationDialog("Delete “\(deck.title)”?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Deck", role: .destructive) { store.delete(deck.id); app.flash("Deleted") }
        } message: { Text("Its \(deck.cards.count) cards and study history are removed. This can’t be undone.") }
    }

    private var masteryLine: String {
        guard !deck.cards.isEmpty else { return "No cards yet" }
        let mastered = deck.count(.mastered)
        if mastered == deck.cards.count { return "All mastered" }
        if let goal = deck.dailyGoal(), goal > 0 { return "\(mastered) of \(deck.cards.count) mastered · \(goal) a day to be ready" }
        return "\(mastered) of \(deck.cards.count) mastered"
    }
}

struct SubjectPill: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(DockStyle.accent)
            .padding(.horizontal, 8).padding(.vertical, 4).background(DockStyle.soft, in: Capsule())
    }
}

/// "Quiz · Friday, 9:00 AM" for the StudyDock item a deck is for.
struct LinkBadge: View {
    var link: StudyDockLink
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "graduationcap")
            Text(link.title).lineLimit(1)
            if let due = link.due { Text("·"); Text(DueText.string(due)).foregroundStyle(due < Date() ? DockStyle.danger : DockStyle.muted) }
        }.font(.caption).foregroundStyle(DockStyle.muted)
    }
}

struct MasteryBar: View {
    var deck: Deck
    var body: some View {
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Mastery.allCases.reversed(), id: \.self) { level in
                    let count = deck.count(level)
                    if count > 0 {
                        Capsule().fill(DockStyle.color(level)).frame(width: max(4, (geo.size.width - 6) * CGFloat(count) / CGFloat(max(1, deck.cards.count))))
                    }
                }
                if deck.cards.isEmpty { Capsule().fill(DockStyle.line) }
            }
        }
        .accessibilityElement().accessibilityLabel("\(deck.count(.mastered)) of \(deck.cards.count) cards mastered")
    }
}
