import SwiftUI
import Observation
import PlazaCore

enum ViewMode: String, CaseIterable, Identifiable {
    case home = "Home", creators = "Creators", genres = "Genres", length = "By length"
    case random = "Random 10", tonight = "Tonight's bill", oneAtATime = "One at a time"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: return "rectangle.grid.1x2"
        case .creators: return "person.2"
        case .genres: return "square.stack"
        case .length: return "square.grid.3x3.middle.filled"
        case .random: return "dice"
        case .tonight: return "ticket"
        case .oneAtATime: return "rectangle.portrait"
        }
    }
    /// Browse views first, then the "pick for me" views after a divider.
    var isPicker: Bool { self == .random || self == .tonight || self == .oneAtATime }
}

@MainActor @Observable
final class AppModel {
    var mode: ViewMode = .home
    var playing: Item?

    // Toggles (persisted)
    var greyscale: Bool = UserDefaults.standard.bool(forKey: "greyscale") {
        didSet { UserDefaults.standard.set(greyscale, forKey: "greyscale") }
    }
    /// true = Québec content shows in Subscriptions (default); false = hidden there (never in playlists).
    var quebecShown: Bool = UserDefaults.standard.object(forKey: "quebecShown") as? Bool ?? true {
        didSet { UserDefaults.standard.set(quebecShown, forKey: "quebecShown") }
    }
    var cardWidth: Double = UserDefaults.standard.object(forKey: "cardWidth") as? Double ?? 230 {
        didSet { UserDefaults.standard.set(cardWidth, forKey: "cardWidth") }
    }

    // Triage of "New since last open"
    var dismissed: Set<String> = []
    var savedForLater: [Item] = []
    var watched: Set<String> = []

    // Library (demo until Session 0 connects the real sources)
    var subscriptions: [Item] = DemoLibrary.subscriptions
    var watchLater: [Item] = DemoLibrary.watchLater
    var randomTen: [Item] = DemoLibrary.randomTen

    private let quebecNames: Set<String> = ["Radio-Canada Archives", "Radio-Canada Info", "Télé-Québec", "Noovo Info", "TVA Nouvelles"]

    func isQuebecFrench(_ i: Item) -> Bool {
        if quebecNames.contains(i.creator) { return true }
        let (lang, conf) = QuebecFilter.titleLanguage(i.title)
        return lang == "fr" && conf >= 0.8
    }

    /// Subscriptions after the Québec toggle (playlists are never filtered).
    var visibleSubscriptions: [Item] {
        quebecShown ? subscriptions : subscriptions.filter { !isQuebecFrench($0) }
    }
    var hiddenQuebecCount: Int { subscriptions.filter(isQuebecFrench).count }

    /// The newest uploads not yet triaged (top strip).
    var newSinceLastOpen: [Item] {
        Array(visibleSubscriptions.filter { !dismissed.contains($0.id) && !watched.contains($0.id) && !savedForLater.contains($0) }.prefix(6))
    }

    func dismiss(_ i: Item) { withAnimation(.spring(duration: 0.35)) { _ = dismissed.insert(i.id) } }
    func saveForLater(_ i: Item) {
        withAnimation(.spring(duration: 0.35)) {
            if !savedForLater.contains(i) { savedForLater.insert(i, at: 0) }
        }
    }
    func play(_ i: Item) { watched.insert(i.id); playing = i }

    func rerollAll() { withAnimation(.spring(duration: 0.5)) { randomTen.shuffle() } }
}
