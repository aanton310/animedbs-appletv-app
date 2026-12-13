import Foundation

struct ADBSAnimeCard: Identifiable, Hashable, Codable {
    let id: String
    let slug: String
    let title: String
    let url: URL
    let posterURL: URL?
    let fallbackPosterURL: URL?
    let episodeLabel: String?
    let mediaType: String?
    let languageBadges: [String]
    let rating: String?
    let isEpisodeItem: Bool

    init(
        slug: String,
        title: String,
        url: URL,
        posterURL: URL?,
        fallbackPosterURL: URL? = nil,
        episodeLabel: String? = nil,
        mediaType: String? = nil,
        languageBadges: [String] = [],
        rating: String? = nil,
        isEpisodeItem: Bool = false
    ) {
        self.id = url.absoluteString
        self.slug = slug
        self.title = title
        self.url = url
        self.posterURL = posterURL
        self.fallbackPosterURL = fallbackPosterURL
        self.episodeLabel = episodeLabel
        self.mediaType = mediaType
        self.languageBadges = languageBadges
        self.rating = rating
        self.isEpisodeItem = isEpisodeItem
    }
}

struct ADBSBannerSlide: Identifiable, Hashable {
    let id: String
    let slug: String
    let title: String
    let synopsis: String
    let url: URL
    let backdropURL: URL?
    let mediaType: String?
    let rating: String?
    let languageBadges: [String]
}

struct ADBSFilterOption: Identifiable, Hashable {
    let id: String
    let value: String
    let label: String
}

struct ADBSCatalogFilters: Hashable {
    let genres: [ADBSFilterOption]
    let statuses: [ADBSFilterOption]
    let types: [ADBSFilterOption]
    let subs: [ADBSFilterOption]
    let orders: [ADBSFilterOption]

    static let empty = ADBSCatalogFilters(genres: [], statuses: [], types: [], subs: [], orders: [])
}

struct ADBSScheduleEntry: Identifiable, Hashable {
    let id: String
    let slug: String
    let title: String
    let url: URL
    let posterURL: URL?
    let episodeLabel: String?
    let timeLabel: String?
    let mediaType: String?
}

struct ADBSScheduleDay: Identifiable, Hashable {
    let id: String
    let key: String
    let title: String
    let dateLabel: String
    let countLabel: String
    let items: [ADBSScheduleEntry]
}

struct ADBSEpisodeItem: Identifiable, Hashable, Codable {
    let id: String
    let episodeNumber: String
    let label: String
    let title: String
    let url: URL
    let releaseDate: String?
}

struct ADBSAnimeDetail: Hashable {
    let slug: String
    let title: String
    let aliases: String?
    let url: URL
    let posterURL: URL?
    let coverURL: URL?
    let synopsis: String
    let status: String?
    let mediaType: String?
    let releaseDate: String?
    let duration: String?
    let episodeCountText: String?
    let season: String?
    let rating: String?
    let genres: [String]
    let episodes: [ADBSEpisodeItem]

    func toCard() -> ADBSAnimeCard {
        ADBSAnimeCard(
            slug: slug,
            title: title,
            url: url,
            posterURL: posterURL ?? coverURL,
            fallbackPosterURL: coverURL,
            episodeLabel: status,
            mediaType: mediaType,
            languageBadges: [],
            rating: rating,
            isEpisodeItem: false
        )
    }
}

struct ADBSMirrorSource: Identifiable, Hashable {
    let id: Int
    let index: Int
    let label: String
    let url: URL
    let isDirectVideo: Bool

    var isNativelySupported: Bool {
        if isDirectVideo { return true }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if path.hasPrefix("/e/") || path.hasPrefix("/embed") || host.contains("byse") || host.contains("ok.ru") || host.contains("rumble.com") || host.contains("voe") || host.contains("streamwish") || host.contains("vidhide") || host.contains("filemoon") || host.contains("yourupload") || host.contains("mp4upload") {
            return true
        }
        return !host.contains("mega.nz")
    }
}

struct ADBSEpisodePlaybackContext: Hashable {
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let seriesPosterURL: URL?
    let mirrors: [ADBSMirrorSource]
    let nextEpisodeURL: URL?
    let nextEpisodeTitle: String?
}

struct ADBSNextEpisodeInfo: Hashable {
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let posterURL: URL?
}

struct ADBSPlayableStream: Identifiable, Hashable {
    let id: String
    let streamURL: URL
    let headers: [String: String]
    let serverLabel: String
    let title: String
    let subtitle: String
    var episodeURL: URL?
    var seriesURL: URL?
    var posterURL: URL?
    var nextEpisode: ADBSNextEpisodeInfo?

    init(
        streamURL: URL,
        headers: [String: String],
        serverLabel: String,
        title: String,
        subtitle: String,
        episodeURL: URL? = nil,
        seriesURL: URL? = nil,
        posterURL: URL? = nil,
        nextEpisode: ADBSNextEpisodeInfo? = nil
    ) {
        self.id = "\(streamURL.absoluteString)|\(subtitle)"
        self.streamURL = streamURL
        self.headers = headers
        self.serverLabel = serverLabel
        self.title = title
        self.subtitle = subtitle
        self.episodeURL = episodeURL
        self.seriesURL = seriesURL
        self.posterURL = posterURL
        self.nextEpisode = nextEpisode
    }
}

struct ADBSUserProfile: Codable, Hashable {
    let displayName: String
    let username: String
    let cookieHeader: String
    let lastVerifiedAt: Date
}

struct ADBSWatchHistoryItem: Identifiable, Codable, Hashable {
    let id: String
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let posterURL: URL?
    let watchedAt: Date
}

enum ADBSAppDestination: Hashable {
    case anime(ADBSAnimeCard)
    case episode(ADBSEpisodeWatchRequest)
}

struct ADBSEpisodeWatchRequest: Hashable {
    let episodeTitle: String
    let episodeURL: URL
    let seriesTitle: String
    let seriesURL: URL?
    let posterURL: URL?
}
