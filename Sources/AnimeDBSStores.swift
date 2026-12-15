import Foundation

@MainActor
final class ADBSFavoritesStore: ObservableObject {
    static let shared = ADBSFavoritesStore()

    @Published private(set) var items: [ADBSAnimeCard] = []

    private let storageKey = "animedbs_favorites_v1"

    private init() {
        load()
    }

    func contains(url: URL) -> Bool {
        items.contains { $0.url == url }
    }

    func toggle(_ card: ADBSAnimeCard) {
        if let idx = items.firstIndex(where: { $0.url == card.url }) {
            items.remove(at: idx)
        } else {
            items.insert(card, at: 0)
        }
        save()
    }

    func remove(_ card: ADBSAnimeCard) {
        items.removeAll { $0.url == card.url }
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([ADBSAnimeCard].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}

@MainActor
final class ADBSHistoryStore: ObservableObject {
    static let shared = ADBSHistoryStore()

    @Published private(set) var items: [ADBSWatchHistoryItem] = []

    private let storageKey = "animedbs_history_v1"
    private let maxItems = 40

    private init() {
        load()
    }

    func isWatched(episodeURL: URL) -> Bool {
        items.contains { $0.episodeURL == episodeURL }
    }

    func record(episodeTitle: String, episodeURL: URL, seriesTitle: String, seriesURL: URL?, posterURL: URL?) {
        let existingPoster = items.first(where: { $0.episodeURL == episodeURL || ($0.seriesURL != nil && $0.seriesURL == seriesURL) })?.posterURL
        let entry = ADBSWatchHistoryItem(
            id: episodeURL.absoluteString,
            episodeTitle: episodeTitle,
            episodeURL: episodeURL,
            seriesTitle: seriesTitle,
            seriesURL: seriesURL,
            posterURL: posterURL ?? existingPoster,
            watchedAt: Date()
        )
        items.removeAll { $0.episodeURL == episodeURL }
        items.insert(entry, at: 0)
        if items.count > maxItems {
            items = Array(items.prefix(maxItems))
        }
        save()
    }

    func remove(_ entry: ADBSWatchHistoryItem) {
        items.removeAll { $0.id == entry.id }
        save()
    }

    func clear() {
        items = []
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([ADBSWatchHistoryItem].self, from: data) else {
            items = []
            return
        }
        items = decoded
    }

    private func save() {
        if let encoded = try? JSONEncoder().encode(items) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}

@MainActor
final class ADBSSessionStore: ObservableObject {
    static let shared = ADBSSessionStore()

    @Published private(set) var profile: ADBSUserProfile?
    @Published private(set) var isChecking = false
    @Published private(set) var lastError: String?

    private let storageKey = "animedbs_user_profile_v1"

    var isSignedIn: Bool {
        profile != nil
    }

    private init() {
        load()
    }

    func signIn(identifier: String, password: String) async throws {
        lastError = nil
        isChecking = true
        defer { isChecking = false }
        let loggedIn = try await AnimeDBSClient.shared.login(identifier: identifier, password: password)
        profile = loggedIn
        save()
    }

    func verifySession() async {
        guard let existing = profile else { return }
        lastError = nil
        isChecking = true
        defer { isChecking = false }
        do {
            let refreshed = try await AnimeDBSClient.shared.verifySession(
                cookieHeader: existing.cookieHeader,
                fallbackName: existing.displayName
            )
            profile = refreshed
            save()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func signOut() {
        profile = nil
        lastError = nil
        UserDefaults.standard.removeObject(forKey: storageKey)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(ADBSUserProfile.self, from: data) else {
            profile = nil
            return
        }
        profile = decoded
    }

    private func save() {
        if let profile, let encoded = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }
}
