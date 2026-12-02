import SwiftUI
import UniformTypeIdentifiers
import CardDockCore

struct DeckEditor: View {
    @EnvironmentObject private var store: DeckStore
    @EnvironmentObject private var app: AppState
    @Environment(\.dismiss) private var dismiss
    let request: EditRequest
    @State private var deck: Deck
    @State private var importing = false
    @State private var linking: LinkStart?
    @FocusState private var focused: Field?
    /// Pictures stored while this editor was open. If you cancel, they're deleted again.
    @State private var added: [ReferenceImage] = []
    @State private var saved = false
    @State private var choosingPictures = false
    @State private var dropping = false
    @State private var shelfIndex = 0
    @State private var shelfFolded = false
    @State private var enlarged: Int?
    @State private var pictureNote: String?

    enum Field: Hashable { case title, term(UUID), definition(UUID) }

    init(request: EditRequest) {
        self.request = request
        _deck = State(initialValue: request.deck)
        _importing = State(initialValue: request.startWithImport)
        _linking = State(initialValue: request.startWithLink.map { LinkStart(link: $0) })
    }

    private var filled: Int { deck.cards.filter { !$0.isBlank }.count }
    private var pictures: [ReferenceImage] { deck.references ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(request.isNew ? "New deck" : "Edit deck").font(.system(size: 22, weight: .semibold, design: .rounded))
                Spacer()
                Button { importing = true } label: { Label("Paste a List…", systemImage: "doc.on.clipboard") }.buttonStyle(SecondaryButtonStyle())
                Button { linking = LinkStart(link: "") } label: { Label("From a Link…", systemImage: "link") }.buttonStyle(SecondaryButtonStyle())
                    .help("Get the cards from a Quizlet set, a Gizmos lesson, a Google Doc, or another page")
                Button { choosingPictures = true } label: { Label("Add Pictures…", systemImage: "photo.on.rectangle.angled") }.buttonStyle(SecondaryButtonStyle())
                    .help("Keep pictures, like a periodic table, floating beside your cards while you write them. You can also drop them anywhere here.")
                Button { swapSides() } label: { Label("Swap Sides", systemImage: "arrow.left.arrow.right") }.buttonStyle(SecondaryButtonStyle())
                    .help("Swap every term with its definition").disabled(filled == 0)
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        DockCard(padding: 16) {
                            VStack(alignment: .leading, spacing: 10) {
                                TextField("Title, like “Unit 3 vocabulary”", text: $deck.title)
                                    .textFieldStyle(.plain).font(.system(size: 18, weight: .semibold)).focused($focused, equals: .title)
                                Divider()
                                HStack {
                                    TextField("Class", text: $deck.subject).textFieldStyle(.plain).frame(maxWidth: 220)
                                    if !store.subjects.isEmpty {
                                        Menu("Choose") { ForEach(store.subjects, id: \.self) { s in Button(s) { deck.subject = s } } }
                                            .menuStyle(.borderlessButton).fixedSize().foregroundStyle(DockStyle.accent)
                                    }
                                    Divider().frame(height: 16)
                                    TextField("Description (optional)", text: $deck.summary).textFieldStyle(.plain)
                                }.font(.subheadline)
                                if let link = deck.studyDock {
                                    Divider()
                                    HStack { LinkBadge(link: link); Spacer(); Text("Linked from StudyDock").font(.caption).foregroundStyle(DockStyle.muted) }
                                }
                            }
                        }
                        HStack {
                            SectionLabel("Cards · \(filled)")
                            Spacer()
                            Hint("Tab moves between boxes. ⌘Return adds a card.")
                        }
                        ForEach(Array(deck.cards.enumerated()), id: \.element.id) { index, card in
                            row(index: index, card: card).id(card.id)
                        }
                        Button { addCard(proxy) } label: { Label("Add a card", systemImage: "plus").frame(maxWidth: .infinity) }
                            .buttonStyle(SecondaryButtonStyle()).keyboardShortcut(.return, modifiers: .command)
                    }
                    .padding(.horizontal, 22)
                    // Room to scroll the last cards out from under the floating pictures.
                    .padding(.bottom, pictures.isEmpty ? 16 : shelfFolded ? 56 : ReferenceShelf.pictureHeight + 110)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !pictures.isEmpty {
                    ReferenceShelf(images: pictures, url: store.referenceURL, index: $shelfIndex, folded: $shelfFolded,
                                   enlarge: { enlarged = $0 }, remove: removePicture, add: { choosingPictures = true })
                        .padding(.trailing, 18).padding(.bottom, 14)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            Divider()
            HStack {
                if let pictureNote { Text(pictureNote).font(.caption).foregroundStyle(DockStyle.warning) }
                else { Text(filled == 0 ? "Add at least one card." : "\(filled) \(filled == 1 ? "card" : "cards")").font(.caption).foregroundStyle(DockStyle.muted) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(enlarged == nil ? .cancelAction : nil).buttonStyle(SecondaryButtonStyle())
                Button(request.isNew ? "Create Deck" : "Save") { save() }.keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(PrimaryButtonStyle()).disabled(deck.title.trimmed.isEmpty)
            }.padding(.horizontal, 22).padding(.vertical, 14)
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 14).stroke(DockStyle.accent, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(DockStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(Label("Drop pictures to keep them beside your cards", systemImage: "photo.on.rectangle.angled")
                        .font(.headline).padding(14).background(DockStyle.card, in: Capsule()).foregroundStyle(DockStyle.accent))
                    .padding(8).allowsHitTesting(false)
            }
        }
        .overlay {
            if enlarged != nil { ReferenceViewer(images: pictures, url: store.referenceURL, index: $enlarged) }
        }
        .animation(.easeOut(duration: 0.18), value: enlarged == nil)
        .animation(.easeOut(duration: 0.2), value: pictures.count)
        .onDrop(of: [.fileURL, .image], isTargeted: $dropping, perform: drop)
        .fileImporter(isPresented: $choosingPictures, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            for url in urls { addPicture(url) }
        }
        .onDisappear { if !saved { store.discardReferences(added) } }
        .dockSheet(width: 760, height: 720, minWidth: 700, minHeight: 600)
        .sheet(isPresented: $importing) {
            ImportSheet(onImport: add) { link in
                // A link pasted where a list goes: read the page instead.
                importing = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { linking = LinkStart(link: link) }
            }
        }
        .sheet(item: $linking) { start in
            LinkImportSheet(initialLink: start.link, startNow: !start.link.trimmed.isEmpty) { cards, title in
                add(cards)
                if deck.title.trimmed.isEmpty { deck.title = title }
            }
        }
        .onAppear {
            if deck.title.isEmpty && !importing && linking == nil { focused = .title }
            if app.previewVariant == "enlarge" { enlarged = 0; app.previewVariant = "" }
        }
    }

    private func row(index: Int, card: Card) -> some View {
        let binding = Binding(get: { deck.cards.first { $0.id == card.id } ?? card }, set: { value in
            if let i = deck.cards.firstIndex(where: { $0.id == card.id }) { deck.cards[i] = value }
        })
        return HStack(alignment: .top, spacing: 12) {
            Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(DockStyle.muted).frame(width: 22, alignment: .trailing).padding(.top, 9)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Term", text: binding.term, axis: .vertical).textFieldStyle(.plain).focused($focused, equals: .term(card.id))
                    .padding(8).background(DockStyle.paper, in: RoundedRectangle(cornerRadius: 8))
                Text("TERM").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(DockStyle.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Definition", text: binding.definition, axis: .vertical).textFieldStyle(.plain).focused($focused, equals: .definition(card.id))
                    .padding(8).background(DockStyle.paper, in: RoundedRectangle(cornerRadius: 8))
                Text("DEFINITION").font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(DockStyle.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 6) {
                Button { binding.wrappedValue.starred.toggle() } label: { Image(systemName: card.starred ? "star.fill" : "star") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(card.starred ? DockStyle.warning : DockStyle.muted).help("Star")
                Button { deck.cards.removeAll { $0.id == card.id } } label: { Image(systemName: "trash") }
                    .buttonStyle(ResponsiveButtonStyle(radius: 6)).foregroundStyle(DockStyle.muted).help("Delete this card")
            }.padding(.top, 6)
        }
        .padding(12)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 0.8))
    }

    private func add(_ cards: [Card]) {
        deck.cards.removeAll { $0.isBlank }
        deck.cards += cards
        if deck.cards.isEmpty { deck.cards = [Card(term: "", definition: "")] }
    }

    private func addCard(_ proxy: ScrollViewProxy) {
        let card = Card(term: "", definition: "")
        deck.cards.append(card)
        DispatchQueue.main.async {
            withAnimation { proxy.scrollTo(card.id, anchor: .bottom) }
            focused = .term(card.id)
        }
    }

    private func swapSides() {
        for i in deck.cards.indices {
            let term = deck.cards[i].term
            deck.cards[i].term = deck.cards[i].definition
            deck.cards[i].definition = term
        }
    }

    // MARK: Pictures

    private func drop(_ providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                accepted = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in addPicture(url) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                accepted = true
                let name = provider.suggestedName ?? "Picture"
                provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in addPicture(data: data, name: name) }
                }
            }
        }
        return accepted
    }

    private func addPicture(_ url: URL) {
        guard let picture = store.importReference(from: url) else { pictureNote = "“\(url.lastPathComponent)” isn't a picture CardDock can show."; return }
        keep(picture)
    }

    private func addPicture(data: Data, name: String) {
        guard let picture = store.importReference(data: data, name: name) else { pictureNote = "That picture couldn't be read."; return }
        keep(picture)
    }

    private func keep(_ picture: ReferenceImage) {
        added.append(picture)
        deck.references = pictures + [picture]
        shelfIndex = pictures.count - 1; shelfFolded = false; pictureNote = nil
    }

    private func removePicture(_ picture: ReferenceImage) {
        deck.references = pictures.filter { $0.id != picture.id }
        if deck.references?.isEmpty == true { deck.references = nil }
    }

    private func save() {
        let before = (store.deck(deck.id)?.references ?? []) + added
        guard store.save(deck) else { return }
        saved = true
        // Pictures taken off the shelf are deleted once the deck no longer uses them.
        store.discardReferences(before.filter { old in !pictures.contains { $0.id == old.id } })
        if request.isNew { app.open(deck.id) }
        app.flash(request.isNew ? "Made “\(deck.title.trimmed)”" : "Saved")
        dismiss()
    }
}

/// Paste or open a list and preview the cards it makes before adding them.
struct ImportSheet: View {
    var initialText = ""
    var onImport: ([Card]) -> Void
    /// Called when what's pasted is a link, to read the page instead.
    var onLink: ((String) -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var term: TermSeparator = .automatic
    @State private var card: CardSeparator = .newline
    @State private var custom = ""
    @State private var choosingFile = false
    @State private var csvCards: [Card]?
    @State private var fileName: String?

    private var result: ImportResult {
        if let csvCards { return ImportResult(cards: csvCards, skipped: [], separator: .comma) }
        // "https://…" would otherwise split at its colon into one odd card.
        if onLink != nil && LinkReader.isOnlyLink(text) { return ImportResult(cards: [], skipped: [], separator: .automatic) }
        return CardImporter.parse(text, term: custom.isEmpty ? term : .custom(custom), card: card)
    }

    var body: some View {
        let result = result
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Paste a list").font(.system(size: 22, weight: .semibold, design: .rounded))
                Hint("One card per line, with the term and definition split by a tab, a dash, a colon, or an equals sign. Lists copied from a spreadsheet, or exported from another flashcard app as text, paste straight in.")
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    if let fileName, csvCards != nil {
                        DockCard(padding: 12) {
                            HStack { Image(systemName: "tablecells"); Text(fileName).lineLimit(1); Spacer(); Button("Clear") { csvCards = nil; self.fileName = nil }.buttonStyle(.plain).foregroundStyle(DockStyle.accent) }
                        }
                    } else {
                        TextEditor(text: $text)
                            .font(.system(size: 13, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 1))
                            .overlay(alignment: .topLeading) {
                                if text.isEmpty {
                                    Text("mitochondria - makes energy for the cell\nnucleus: holds the DNA\nribosome\tbuilds proteins").font(.system(size: 13, design: .monospaced))
                                        .foregroundStyle(DockStyle.muted.opacity(0.7)).padding(13).allowsHitTesting(false)
                                }
                            }
                        SectionLabel("Between term and definition")
                        FlowChips(options: TermSeparator.choices, selected: custom.isEmpty ? term : nil, title: { option in
                            option == .automatic && custom.isEmpty && !text.isEmpty ? "Detect (\(result.separator.title))" : option.title
                        }) { term = $0; custom = "" }
                        HStack { Text("Or type your own:").font(.caption).foregroundStyle(DockStyle.muted); TextField("e.g. ::", text: $custom).textFieldStyle(.roundedBorder).frame(width: 90) }
                        SectionLabel("Between cards")
                        FlowChips(options: CardSeparator.choices, selected: card, title: { $0.title }) { card = $0 }
                    }
                    Button { choosingFile = true } label: { Label("Open a Text or CSV File…", systemImage: "folder") }.buttonStyle(SecondaryButtonStyle())
                }.frame(width: 330)
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel("Preview · \(result.cards.count) \(result.cards.count == 1 ? "card" : "cards")")
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(result.cards.prefix(200).enumerated()), id: \.offset) { _, card in
                                HStack(alignment: .top) {
                                    Text(card.term).font(.subheadline.weight(.semibold)).frame(width: 140, alignment: .leading)
                                    Text(card.definition).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                                }.padding(8).background(DockStyle.card, in: RoundedRectangle(cornerRadius: 8))
                            }
                            if result.cards.count > 200 { Hint("…and \(result.cards.count - 200) more.") }
                            if result.cards.isEmpty { Hint(text.isEmpty ? "Cards appear here as you paste." : "No cards found. Try a different separator.") }
                        }
                    }
                    if let onLink, csvCards == nil, LinkReader.isOnlyLink(text) {
                        DockCard(padding: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("That’s a link", systemImage: "link").font(.subheadline.weight(.semibold))
                                Hint("CardDock can open it and get the cards from the page, like a Quizlet set or a Gizmos lesson.")
                                Button { onLink(text.trimmed) } label: { Label("Get Cards from This Link", systemImage: "arrow.down.doc") }.buttonStyle(PrimaryButtonStyle())
                            }
                        }
                    } else if !result.skipped.isEmpty {
                        Label("\(result.skipped.count) \(result.skipped.count == 1 ? "line has" : "lines have") no separator and will be left out, like “\(result.skipped[0].prefix(40))”.", systemImage: "info.circle")
                            .font(.caption).foregroundStyle(DockStyle.muted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.padding(.horizontal, 22)
            Spacer(minLength: 12)
            Divider()
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                Button("Add \(result.cards.count) \(result.cards.count == 1 ? "Card" : "Cards")") { onImport(result.cards); dismiss() }
                    .keyboardShortcut(.defaultAction).buttonStyle(PrimaryButtonStyle()).disabled(result.cards.isEmpty)
            }.padding(.horizontal, 22).padding(.vertical, 14)
        }
        .dockSheet(width: 820, height: 620, minWidth: 780, minHeight: 560)
        .onAppear { if text.isEmpty { text = initialText } }
        .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.plainText, .commaSeparatedText, .tabSeparatedText, .text]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let contents = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .isoLatin1)) else { return }
            if url.pathExtension.lowercased() == "csv" { csvCards = CardImporter.parseCSV(contents); fileName = url.lastPathComponent }
            else { text = contents; csvCards = nil }
        }
    }
}

struct FlowChips<Option: Hashable>: View {
    var options: [Option]
    var selected: Option?
    var title: (Option) -> String
    var choose: (Option) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(options, id: \.self) { option in
                Chip(title: title(option), symbol: nil, selected: option == selected, tint: nil) { choose(option) }
            }
        }
    }
}
