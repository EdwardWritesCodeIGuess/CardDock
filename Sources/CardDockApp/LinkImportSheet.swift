import SwiftUI
import WebKit
import PDFKit
import CardDockCore

/// Opens a link and reads the cards on it. Pages open in a real web view, kept out of sight
/// unless the site needs you: to sign in, or to show it you're a person. Files (Google Docs and
/// Sheets, Kahoot quizzes, Word, PDF, text) are downloaded directly.
@MainActor
final class LinkLoader: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    enum Phase: Equatable {
        case idle
        case working(String)
        /// The page is on screen because the site wants something from you first.
        case needsYou(String)
        case failed(String)
        case done(LinkResult)
    }

    @Published private(set) var phase: Phase = .idle
    /// The page is on screen: because it needs you, or because you asked to see it.
    @Published var pageShown = false
    /// A page was opened, so there's one to show.
    @Published private(set) var hasPage = false
    let webView: WKWebView
    private var site: LinkSite = .web
    private var run = 0
    private var watcher: Task<Void, Never>?
    private var lastCount = -1
    /// The page finished loading, so finding nothing on it means there's nothing to find.
    private var loaded = false
    private var traced = 0

    override init() {
        let configuration = WKWebViewConfiguration()
        // Saved like a browser's, so a Quizlet sign-in or check is remembered next time.
        configuration.websiteDataStore = .default()
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 720), configuration: configuration)
        super.init()
        webView.navigationDelegate = self
        webView.uiDelegate = self
    }

    var isWorking: Bool { if case .working = phase { return true }; return false }

    func start(_ text: String) {
        stop()
        run += 1
        lastCount = -1
        pageShown = false
        guard let url = LinkReader.link(in: text) else {
            fail("That doesn’t look like a link. Copy the address from your browser’s address bar, then paste it here.")
            return
        }
        trace("start \(url.absoluteString)")
        switch LinkReader.route(for: url) {
        case .download(let file, let kind, let source):
            hasPage = false
            phase = .working("Downloading from \(source)…")
            let run = run
            Task { await download(file, kind: kind, source: source, run: run) }
        case .page(let page, let site):
            self.site = site
            phase = .working("Opening \(LinkReader.sourceName(page))…")
            hasPage = true
            loaded = false
            webView.load(URLRequest(url: page))
            // Read while it loads: Quizlet's cards arrive with the page itself, long before its ads.
            watch()
        }
    }

    func stop() {
        run += 1   // Anything still downloading is ignored when it arrives.
        watcher?.cancel(); watcher = nil
        if webView.isLoading { webView.stopLoading() }
    }

    /// Sample mode: shows a finished import without going online.
    func show(_ result: LinkResult) { phase = .done(result) }

    /// Shows or hides the page. While it's on screen CardDock keeps reading it, in case you sign
    /// in or move to the set.
    func togglePage() {
        pageShown.toggle()
        if pageShown && watcher == nil { if case .done = phase {} else { watch() } }
    }

    // MARK: Reading the page

    /// Reads the page a few times while it settles. It only gives up once the page has finished
    /// loading (or after 45 seconds), and never while the page is on screen.
    private func watch() {
        watcher?.cancel()
        let run = run, started = Date()
        watcher = Task { [weak self] in
            let waits: [Double] = [0.4, 0.6, 0.8, 1, 1.5, 2, 3]
            var attempt = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(attempt < waits.count ? waits[attempt] : 1.5))
                guard let self, !Task.isCancelled, run == self.run else { return }
                let last = (attempt >= waits.count - 1 && self.loaded) || Date().timeIntervalSince(started) > 45
                if await self.read(last: last) { self.watcher = nil; return }
                attempt += 1
                if last && !self.pageShown { self.watcher = nil; return }
            }
        }
    }

    /// One look at the page. True when it's finished, with cards or for good.
    private func read(last: Bool) async -> Bool {
        let run = run
        guard let page = await snapshot(), run == self.run else {
            if last && !pageShown { fail("CardDock couldn’t read this page.") }
            return false
        }
        if site == .gizmos {
            if let lesson = LinkReader.gizmosLesson(page), !lesson.sheets.isEmpty {
                await readSheets(of: lesson, run: run)
                return true
            }
            // The lesson page draws its materials after it loads; wait for them.
            if !last { return false }
        }
        if let result = LinkReader.read(page, site: site) {
            // Quizlet's page data is complete when it arrives. Other pages may still be drawing
            // cards, so wait until two looks in a row agree.
            if site == .quizlet || result.cards.count == lastCount || last {
                finish(result)
                return true
            }
            lastCount = result.cards.count
            phase = .working("Reading the cards…")
            return false
        }
        if let blocked = LinkReader.blocker(page) {
            if case .needsYou = phase {} else { trace("needs you: \(page.title)") }
            phase = .needsYou(blocked + " Do it here, and CardDock carries on by itself.")
            pageShown = true
            return false
        }
        if last, !pageShown {
            if site == .gizmos, let lesson = LinkReader.gizmosLesson(page), !lesson.terms.isEmpty {
                fail("This Gizmo lists its vocabulary (\(lesson.terms.joined(separator: ", "))), but CardDock couldn’t find its vocabulary sheet with the definitions.")
            } else {
                fail(noCards(page))
            }
        }
        return false
    }

    private func noCards(_ page: PageSnapshot) -> String {
        switch site {
        case .quizlet: return "CardDock didn’t find any cards on this Quizlet page. Use the link to the set itself (it has a number in it, like quizlet.com/123456789/…). If the set is private or your class’s, click Show Page and sign in."
        case .knowt: return "CardDock didn’t find any cards on this Knowt page. Use the link to the flashcard set itself, or click Show Page to sign in."
        default: return "CardDock didn’t find a list of terms and definitions on this page. Click Show Page to see what it found, or copy the list and use Paste a List."
        }
    }

    private func snapshot() async -> PageSnapshot? {
        guard let value = try? await webView.evaluateJavaScript(Self.script) as? String, let data = value.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(PageSnapshot.self, from: data)
    }

    private func readSheets(of lesson: GizmosLesson, run: Int) async {
        phase = .working("Downloading the vocabulary sheet…")
        for sheet in lesson.sheets {
            guard let (data, response) = try? await URLSession.shared.data(from: sheet), run == self.run else { continue }
            guard ((response as? HTTPURLResponse)?.statusCode ?? 200) < 400,
                  let text = Self.text(data, kind: sheet.pathExtension.lowercased() == "pdf" ? .pdf : .word) else { continue }
            if let result = LinkReader.gizmos(lesson, sheet: text) { finish(result); return }
        }
        if run == self.run { fail("CardDock found this Gizmo’s vocabulary sheet but couldn’t read definitions from it.") }
    }

    // MARK: Files

    private func download(_ url: URL, kind: DownloadKind, source: String, run: Int) async {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch {
            if run == self.run { fail("CardDock couldn’t download that: \(error.localizedDescription)") }
            return
        }
        guard run == self.run else { return }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        let mime = response.mimeType?.lowercased() ?? ""
        if kind == .kahoot {
            guard status < 400, let result = LinkReader.kahoot(data) else {
                fail("Kahoot didn’t share this quiz. Only public kahoots can be read. Use the link from the kahoot’s own page (create.kahoot.it/details/…).")
                return
            }
            finish(result)
            return
        }
        guard status < 400 else { fail("\(source) answered “\(HTTPURLResponse.localizedString(forStatusCode: status))”. Check that the link works in your browser."); return }
        if mime == "text/html" {
            // Google sends a sign-in page instead of the file when it isn't shared publicly.
            fail(source.hasPrefix("Google")
                 ? "This file isn’t shared with everyone who has the link. In Google, click Share and choose “Anyone with the link”, or copy the text and use Paste a List."
                 : "That link opened a web page instead of a file.")
            return
        }
        let actual: DownloadKind = kind == .sniff && mime.contains("csv") ? .csv : kind
        guard let text = Self.text(data, kind: actual) else { fail("CardDock couldn’t read that file."); return }
        let cards = LinkReader.fileCards(text, kind: actual)
        guard !cards.isEmpty else {
            fail("CardDock didn’t find terms and definitions in that file. It looks for one card per line, like “mitosis – cell division”, or a table with terms in the first column.")
            return
        }
        finish(LinkResult(title: LinkReader.title(fileName: response.suggestedFilename ?? ""), cards: cards, source: source))
    }

    /// A file's text. Word files are read with macOS's own converter, PDFs with PDFKit.
    static func text(_ data: Data, kind: DownloadKind) -> String? {
        var kind = kind
        if kind == .sniff {
            kind = data.starts(with: [0x50, 0x4B, 0x03, 0x04]) ? .word : data.starts(with: Array("%PDF".utf8)) ? .pdf : .text
        }
        switch kind {
        case .word:
            return (try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.officeOpenXML], documentAttributes: nil))?.string
        case .pdf: return PDFDocument(data: data)?.string
        default: return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        }
    }

    private func finish(_ result: LinkResult) {
        watcher?.cancel(); watcher = nil
        // Done with the page; no need to keep loading its ads.
        if webView.isLoading { webView.stopLoading() }
        phase = .done(result)
        pageShown = false
        trace("done \(result.source) “\(result.title)” \(result.cards.count) cards; first: \(result.cards.prefix(3).map { "\($0.term) = \($0.definition)" }.joined(separator: " | "))\(result.notes.isEmpty ? "" : "; notes: " + result.notes.joined(separator: " "))")
    }

    private func fail(_ message: String) {
        phase = .failed(message)
        trace("failed: \(message)")
    }

    /// Trace mode only: a line per import in link.log, for checking imports from scripts, and a
    /// picture of the windows a moment later.
    private func trace(_ line: String) {
        guard let folder = Preview.traceFolder else { return }
        traced += 1
        let name = String(format: "link-%02d-%@", traced, String(line.prefix(while: { $0 != " " && $0 != ":" })))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { Preview.snapWindows(name) }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = folder.appendingPathComponent("link.log"), data = Data((line + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: log) { handle.seekToEndOfFile(); handle.write(data); try? handle.close() }
        else { try? data.write(to: log) }
    }

    // MARK: Web view

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        if case .done = phase { return }
        if case .failed = phase, !pageShown { return }
        watch()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(error) }

    private func failed(_ error: Error) {
        let code = (error as NSError).code
        // Cancelled loads and "frame load interrupted" happen when a page redirects; not a failure.
        guard code != NSURLErrorCancelled, code != 102 else { return }
        if case .done = phase { return }
        if pageShown { return }
        watcher?.cancel(); watcher = nil
        fail("CardDock couldn’t open the page: \(error.localizedDescription)")
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        // A link that turns out to be a file (a .docx with no extension in its address, say).
        guard navigationResponse.isForMainFrame, !navigationResponse.canShowMIMEType, let url = navigationResponse.response.url else { return .allow }
        watcher?.cancel(); watcher = nil
        phase = .working("Downloading…")
        let run = run
        Task { await download(url, kind: .sniff, source: LinkReader.sourceName(url), run: run) }
        return .cancel
    }

    /// Links that open a new window open here instead.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil { webView.load(navigationAction.request) }
        return nil
    }

    /// Collects what a page shows, for LinkReader. Site-specific card boxes: Quizlet's term list
    /// and Knowt's card editors (the ones outside the big flipping card).
    static let script = #"""
    (() => {
      const clean = s => (s || '').replace(/ /g, ' ').replace(/[ \t]+\n/g, '\n').trim();
      const text = el => clean(el ? el.innerText : '');
      const host = location.hostname;
      let sides = [];
      if (/(^|\.)quizlet\.com$/.test(host)) {
        sides = [...document.querySelectorAll('[data-testid="set-page-term-card-side"]')].map(text);
      } else if (/(^|\.)knowt\.com$/.test(host)) {
        sides = [...document.querySelectorAll('.ProseMirror')].filter(e => !e.closest('.flippy-container')).map(text);
      }
      const lists = [...document.querySelectorAll('dl')].slice(0, 40).map(dl => {
        const pairs = []; let term = null;
        for (const child of dl.children) {
          if (child.tagName === 'DT') term = text(child);
          else if (child.tagName === 'DD' && term !== null) { pairs.push([term, text(child)]); term = null; }
          else if (child.tagName === 'DIV') {
            const dt = child.querySelector('dt'), dd = child.querySelector('dd');
            if (dt && dd) pairs.push([text(dt), text(dd)]);
          }
        }
        return pairs;
      });
      const next = document.getElementById('__NEXT_DATA__');
      const share = document.querySelector('meta[property="og:title"]');
      return JSON.stringify({
        url: location.href,
        title: document.title || '',
        heading: text(document.querySelector('h1')),
        shareTitle: share ? (share.content || '') : '',
        nextData: next ? next.textContent : '',
        jsonLD: [...document.querySelectorAll('script[type="application/ld+json"]')].slice(0, 30).map(s => s.textContent),
        tables: [...document.querySelectorAll('table')].slice(0, 40).map(t => [...t.rows].slice(0, 2000).map(r => [...r.cells].slice(0, 6).map(text))),
        definitionLists: lists,
        sides: sides,
        links: [...document.querySelectorAll('a[href]')].slice(0, 3000).map(a => ({ text: text(a).slice(0, 200), href: a.href })),
        text: (document.body ? document.body.innerText : '').slice(0, 400000)
      });
    })()
    """#
}

struct WebPageView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// Paste a link and preview the cards on it before adding them.
struct LinkImportSheet: View {
    var initialLink = ""
    /// Start reading the link as soon as the sheet opens.
    var startNow = false
    var onImport: (_ cards: [Card], _ title: String) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var loader = LinkLoader()
    @State private var link = ""
    @State private var title = ""
    @State private var leftOut: Set<UUID> = []
    @FocusState private var linkFocused: Bool

    private var result: LinkResult? { if case .done(let result) = loader.phase { return result }; return nil }
    private var kept: [Card] { result?.cards.filter { !leftOut.contains($0.id) } ?? [] }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Import from a link").font(.system(size: 22, weight: .semibold, design: .rounded))
                Hint("Paste a link to a Quizlet set, a Gizmos lesson, a Knowt or Kahoot set, a Google Doc or Sheet, or any page with a list of terms and definitions.")
            }.padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)

            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "link").foregroundStyle(DockStyle.muted)
                    TextField("Paste a link, like quizlet.com/123456789/…", text: $link)
                        .textFieldStyle(.plain).focused($linkFocused).onSubmit(go)
                    if !link.isEmpty {
                        Button { link = ""; linkFocused = true } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).foregroundStyle(DockStyle.muted).help("Clear")
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(linkFocused ? DockStyle.accent.opacity(0.6) : DockStyle.line, lineWidth: 1))
                Button(loader.isWorking ? "Getting Cards…" : "Get Cards", action: go)
                    .buttonStyle(PrimaryButtonStyle()).disabled(link.trimmed.isEmpty || loader.isWorking)
            }.padding(.horizontal, 22)

            VStack(alignment: .leading, spacing: 10) {
                if loader.pageShown {
                    if case .needsYou(let message) = loader.phase {
                        Label(message, systemImage: "hand.raised.fill").font(.subheadline.weight(.medium)).foregroundStyle(DockStyle.warning)
                    } else {
                        Hint("This is the page CardDock is reading. Sign in or open the set here if you need to; CardDock reads it again by itself.")
                    }
                }
                ZStack {
                    if loader.hasPage {
                        // Always laid out at full size, so the page draws the same whether or not it's showing.
                        WebPageView(webView: loader.webView)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 1))
                            .opacity(loader.pageShown ? 1 : 0)
                            .allowsHitTesting(loader.pageShown)
                            .accessibilityHidden(!loader.pageShown)
                    }
                    if !loader.pageShown { content.background(DockStyle.paper) }
                }
            }
            .frame(maxHeight: .infinity)
            .padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 12)

            Divider()
            HStack {
                if loader.hasPage {
                    Button { loader.togglePage() } label: { Label(loader.pageShown ? "Hide Page" : "Show Page", systemImage: loader.pageShown ? "eye.slash" : "globe") }
                        .buttonStyle(SecondaryButtonStyle())
                }
                Spacer()
                Button("Cancel") { loader.stop(); dismiss() }.keyboardShortcut(.cancelAction).buttonStyle(SecondaryButtonStyle())
                Button(result == nil ? "Add Cards" : "Add \(kept.count) \(kept.count == 1 ? "Card" : "Cards")") {
                    loader.stop()
                    onImport(kept.map { Card(term: $0.term, definition: $0.definition) }, title.trimmed)
                    dismiss()
                }
                .keyboardShortcut(result != nil && !linkFocused ? .defaultAction : nil)
                .buttonStyle(PrimaryButtonStyle()).disabled(kept.isEmpty)
            }.padding(.horizontal, 22).padding(.vertical, 14)
        }
        .dockSheet(width: 860, height: 660, minWidth: 780, minHeight: 580)
        .animation(.easeOut(duration: 0.2), value: loader.pageShown)
        .onChange(of: loader.phase) { _, phase in
            guard case .done(let result) = phase else { return }
            leftOut = []
            if title.trimmed.isEmpty || title == previousTitle { title = result.title }
            previousTitle = result.title
            linkFocused = false
        }
        .onAppear {
            link = initialLink
            if let sample = Preview.linkSample { link = sample.link; loader.show(sample.result); return }
            if startNow && !link.trimmed.isEmpty { go() } else { linkFocused = true }
        }
        .onDisappear { loader.stop() }
    }

    @State private var previousTitle = ""

    private func go() {
        guard !link.trimmed.isEmpty else { return }
        loader.start(link)
    }

    @ViewBuilder private var content: some View {
        switch loader.phase {
        case .idle: welcome
        case .working(let message):
            VStack(spacing: 12) {
                ProgressView().controlSize(.regular)
                Text(message).font(.subheadline).foregroundStyle(DockStyle.muted)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        case .needsYou(let message):
            // Only seen if you hide the page while it still needs you.
            notice(symbol: "hand.raised", title: "Waiting for you", message: message)
        case .failed(let message):
            notice(symbol: "magnifyingglass", title: "No cards yet", message: message)
        case .done(let result): preview(result)
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionLabel("Works with")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 10, alignment: .leading)], alignment: .leading, spacing: 10) {
                source("rectangle.on.rectangle", "Quizlet", "Public sets, or ones you can see when signed in")
                source("atom", "Gizmos", "A Gizmo’s vocabulary, with definitions")
                source("square.stack.3d.up", "Knowt", "Flashcard sets")
                source("gamecontroller", "Kahoot", "Public kahoots: each question and its right answer")
                source("doc.text", "Google Docs and Sheets", "Shared with anyone who has the link")
                source("globe", "Any other page", "Tables, glossaries, or “term – definition” lines")
            }
            Hint("CardDock opens the page on your Mac and reads the cards from it. Nothing is uploaded. If a site wants you to sign in or show it you’re a person, the page appears here so you can do it.")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func source(_ symbol: String, _ name: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(DockStyle.accent).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(DockStyle.muted).lineLimit(2, reservesSpace: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(DockStyle.line, lineWidth: 0.8))
    }

    private func notice(symbol: String, title: String, message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(DockStyle.muted)
            Text(title).font(.headline)
            Text(message).font(.subheadline).foregroundStyle(DockStyle.muted).multilineTextAlignment(.center)
                .frame(maxWidth: 460).fixedSize(horizontal: false, vertical: true)
            Button("Try Again", action: go).buttonStyle(SecondaryButtonStyle()).padding(.top, 4)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func preview(_ result: LinkResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                TextField("Deck title", text: $title).textFieldStyle(.plain).font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 12).padding(.vertical, 9)
                    .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(DockStyle.line, lineWidth: 1))
                Label("From \(result.source)", systemImage: "checkmark.seal.fill").font(.caption.weight(.semibold))
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .foregroundStyle(DockStyle.accent).background(DockStyle.soft, in: Capsule())
            }
            ForEach(result.notes, id: \.self) { note in
                Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(DockStyle.muted).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                SectionLabel("Preview · \(kept.count) of \(result.cards.count) \(result.cards.count == 1 ? "card" : "cards")")
                Spacer()
                Hint(leftOut.isEmpty ? "Click a card to leave it out." : "Click a card again to put it back.")
                if !leftOut.isEmpty { Button("Keep All") { leftOut = [] }.buttonStyle(.plain).font(.caption).foregroundStyle(DockStyle.accent) }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(result.cards.enumerated()), id: \.element.id) { index, card in
                        let out = leftOut.contains(card.id)
                        Button {
                            if out { leftOut.remove(card.id) } else { leftOut.insert(card.id) }
                        } label: {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: out ? "circle" : "checkmark.circle.fill")
                                    .foregroundStyle(out ? DockStyle.muted : DockStyle.accent).padding(.top, 1)
                                Text(card.term).font(.subheadline.weight(.semibold)).frame(width: 180, alignment: .leading)
                                Text(card.definition).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .strikethrough(out).opacity(out ? 0.45 : 1)
                            .multilineTextAlignment(.leading)
                            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(DockStyle.card, in: RoundedRectangle(cornerRadius: 8))
                            .contentShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .buttonStyle(ResponsiveButtonStyle(radius: 8))
                        .accessibilityLabel("\(card.term): \(card.definition)")
                        .accessibilityValue(out ? "Left out" : "Included")
                        .help(index == 0 && leftOut.isEmpty ? "Click to leave this card out" : "")
                    }
                }
            }
        }
    }
}

/// What the "From a link" sheet opens with.
struct LinkStart: Identifiable {
    let id = UUID()
    var link: String
}
