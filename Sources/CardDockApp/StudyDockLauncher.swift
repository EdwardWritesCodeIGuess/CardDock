import AppKit
import CardDockCore

/// Why a StudyDock link couldn't be sent.
enum StudyDockProblem: Identifiable {
    case missing
    /// StudyDock is installed but predates CardDock (version 2.0), so it would ignore the link.
    case outdated(version: String)
    var id: String { if case .outdated = self { return "outdated" } else { return "missing" } }
}

/// Opens StudyDock links. Both apps stay separate: they only talk through URLs, and each keeps its
/// own library. See INTEGRATION.md for the full contract.
@MainActor
enum StudyDockLauncher {
    static let downloadPage = URL(string: "https://github.com/EdwardWritesCodeIGuess/StudyDock")!

    static var app: URL? { NSWorkspace.shared.urlForApplication(toOpen: URL(string: "studydock://")!) }
    static var isInstalled: Bool { app != nil }

    /// The installed StudyDock's `CardDockLinkVersion` from its Info.plist, or 0 for StudyDock 2.0,
    /// which opens `studydock://task` links but ignores `add` and `pick`. Read fresh every time
    /// so updating StudyDock while CardDock is open takes effect right away.
    static var linkVersion: Int {
        guard let app, let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { return 0 }
        return info["CardDockLinkVersion"] as? Int ?? 0
    }
    static var version: String {
        guard let app, let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist")) else { return "" }
        return info["CFBundleShortVersionString"] as? String ?? ""
    }

    /// What stands in the way of a link, or nil when StudyDock can take it. `task` links work with
    /// every StudyDock; `add` and `pick` need one that knows CardDock.
    static func problem(for action: String) -> StudyDockProblem? {
        guard isInstalled else { return .missing }
        if linkVersion < StudyDockBridge.minimumVersion(for: action) { return .outdated(version: version) }
        return nil
    }

    /// Opens the link in StudyDock, or returns what's in the way so the caller can explain it.
    /// `quietly` leaves CardDock in front, for links StudyDock answers without showing anything.
    static func open(_ url: URL, quietly: Bool = false) -> StudyDockProblem? {
        if let problem = problem(for: url.host ?? "") { return problem }
        if quietly, let app {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = false
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: configuration)
        } else { NSWorkspace.shared.open(url) }
        return nil
    }
}
