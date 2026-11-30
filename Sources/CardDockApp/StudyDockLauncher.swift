import AppKit
import CardDockCore

/// Opens StudyDock links. Both apps stay separate: they only talk through URLs, and each keeps its
/// own library. See INTEGRATION.md for the full contract.
@MainActor
enum StudyDockLauncher {
    static let downloadPage = URL(string: "https://github.com/EdwardWritesCodeIGuess/StudyDock2")!

    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "studydock://")!) != nil
    }

    /// Returns false when StudyDock isn't installed, so the caller can offer to get it.
    @discardableResult
    static func open(_ url: URL) -> Bool {
        guard isInstalled else { return false }
        NSWorkspace.shared.open(url)
        return true
    }
}
