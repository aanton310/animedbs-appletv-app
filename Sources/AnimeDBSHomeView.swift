import SwiftUI

struct AnimeDBSHomeView: View {
    let onOpenAnime: (ADBSAnimeCard) -> Void
    let onWatchEpisode: (ADBSEpisodeWatchRequest) -> Void

    @ObservedObject private var favorites = ADBSFavoritesStore.shared
    @ObservedObject private var history = ADBSHistoryStore.shared

    @State private var heroes: [ADBSBannerSlide] = []
    @State private var latestEpisodes: [ADBSAnimeCard] = []
    @State private var recentAnime: [ADBSAnimeCard] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 36) {
                HStack(spacing: 14) {
                    Text("Anime DBS")
                        .font(.title2.weight(.bold))
                    Text("animedbs.online")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Color.white.opacity(0.08), in: Capsule())
                    Spacer()
                    Button {
                        Task { await loadHome(force: true) }
                    } label: {
                        Label("Actualizar", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.horizontal, 60)

                if isLoading && heroes.isEmpty && latestEpisodes.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Cargando estrenos de Anime DBS…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 110)
                } else if let errorMessage, heroes.isEmpty && latestEpisodes.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 52))
                            .foregroundStyle(.orange)
                        Text(errorMessage)
                            .font(.headline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 680)
                        Button("Reintentar") {
                            Task { await loadHome(force: true) }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    if !heroes.isEmpty {
                        heroShelf
                    }

                    if !history.items.isEmpty {
                        continueWatchingShelf
                    }

                    if !latestEpisodes.isEmpty {
                        animeShelf(title: "Últimos episodios", cards: latestEpisodes)
                    }

                    if !recentAnime.isEmpty {
                        animeShelf(title: "Animes Recientes", cards: recentAnime)
                    }
                }
            }
            .padding(.top, 52)
            .padding(.bottom, 90)
        }
        .scrollClipDisabled()
        .task {
            if heroes.isEmpty && latestEpisodes.isEmpty {
                await loadHome(force: false)
            }
        }
    }

    private var heroShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Destacados")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 34) {
                    ForEach(heroes) { slide in
                        Button {
                            onOpenAnime(ADBSAnimeCard(
                                slug: slide.slug,
                                title: slide.title,
                                url: slide.url,
                                posterURL: slide.backdropURL,
                                fallbackPosterURL: nil,
                                episodeLabel: nil,
                                mediaType: slide.mediaType,
                                languageBadges: slide.languageBadges,
                                rating: slide.rating,
                                isEpisodeItem: false
                            ))
                        } label: {
                            ZStack(alignment: .bottomLeading) {
                                ADBSRemoteImage(url: slide.backdropURL) {
                                    LinearGradient(
                                        colors: [Color(red: 0.05, green: 0.14, blue: 0.30), Color(red: 0.03, green: 0.06, blue: 0.12)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                }
                                .frame(width: 920, height: 400)
                                .clipped()

                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.45), .black.opacity(0.9)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )

                                VStack(alignment: .leading, spacing: 10) {
                                    HStack(spacing: 8) {
                                        if let mt = slide.mediaType {
                                            Text(mt)
                                                .font(.caption.weight(.bold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background(Color.accentColor, in: Capsule())
                                        }
                                        if let rating = slide.rating {
                                            Label(rating, systemImage: "star.fill")
                                                .font(.caption.weight(.bold))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 4)
                                                .background(.black.opacity(0.65), in: Capsule())
                                                .foregroundStyle(.yellow)
                                        }
                                        ForEach(slide.languageBadges, id: \.self) { b in
                                            Text(b)
                                                .font(.caption.weight(.black))
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(.white.opacity(0.22), in: Capsule())
                                        }
                                    }

                                    Text(slide.title)
                                        .font(.title2.weight(.heavy))
                                        .lineLimit(1)
                                        .foregroundStyle(.white)

                                    if !slide.synopsis.isEmpty {
                                        Text(slide.synopsis)
                                            .font(.callout)
                                            .lineLimit(2)
                                            .foregroundStyle(.white.opacity(0.84))
                                            .frame(maxWidth: 780, alignment: .leading)
                                    }
                                }
                                .padding(28)
                            }
                            .frame(width: 920, height: 400)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }
                        .buttonStyle(.card)
                        .accessibilityIdentifier("hero_slide_card")
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 16)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private var continueWatchingShelf: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Continuar viendo")
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 30) {
                    ForEach(history.items.prefix(15)) { entry in
                        Button {
                            openContinueWatchingEntry(entry)
                        } label: {
                            let card = ADBSAnimeCard(
                                slug: entry.episodeURL.lastPathComponent,
                                title: entry.episodeTitle,
                                url: entry.episodeURL,
                                posterURL: entry.posterURL,
                                episodeLabel: entry.seriesTitle,
                                mediaType: "HISTORIAL",
                                isEpisodeItem: true
                            )
                            ADBSAnimePosterTile(
                                card: card,
                                isFavorite: false,
                                isWatched: true,
                                width: 250,
                                height: 350
                            )
                        }
                        .buttonStyle(.card)
                        .contextMenu {
                            Button(role: .destructive) {
                                history.remove(entry)
                            } label: {
                                Label("Quitar de Continuar viendo", systemImage: "trash")
                            }
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 18)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func animeShelf(title: String, cards: [ADBSAnimeCard]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title)
                .font(.title3.weight(.bold))
                .padding(.horizontal, 60)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 30) {
                    ForEach(cards) { card in
                        let isFav = favorites.contains(url: card.url)
                        Button {
                            handleCardTap(card)
                        } label: {
                            ADBSAnimePosterTile(
                                card: card,
                                isFavorite: isFav,
                                isWatched: card.isEpisodeItem && history.isWatched(episodeURL: card.url),
                                width: 250,
                                height: 350
                            )
                        }
                        .buttonStyle(.card)
                        .accessibilityIdentifier("home_anime_card")
                        .contextMenu {
                            if !card.isEpisodeItem {
                                Button {
                                    favorites.toggle(card)
                                } label: {
                                    Label(isFav ? "Quitar de Favoritos" : "Añadir a Favoritos", systemImage: isFav ? "heart.slash" : "heart.fill")
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 18)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func openContinueWatchingEntry(_ entry: ADBSWatchHistoryItem) {
        if let seriesURL = entry.seriesURL {
            onOpenAnime(ADBSAnimeCard(
                slug: seriesURL.lastPathComponent,
                title: entry.seriesTitle,
                url: seriesURL,
                posterURL: entry.posterURL,
                isEpisodeItem: false
            ))
            return
        }
        Task {
            if let ctx = try? await AnimeDBSClient.shared.fetchEpisodeContext(
                episodeURL: entry.episodeURL,
                knownSeriesPoster: entry.posterURL,
                knownSeriesTitle: entry.seriesTitle
            ), let seriesURL = ctx.seriesURL {
                onOpenAnime(ADBSAnimeCard(
                    slug: seriesURL.lastPathComponent,
                    title: ctx.seriesTitle,
                    url: seriesURL,
                    posterURL: ctx.posterURL ?? entry.posterURL,
                    isEpisodeItem: false
                ))
            } else {
                onWatchEpisode(ADBSEpisodeWatchRequest(
                    episodeTitle: entry.episodeTitle,
                    episodeURL: entry.episodeURL,
                    seriesTitle: entry.seriesTitle,
                    seriesURL: entry.seriesURL,
                    posterURL: entry.posterURL
                ))
            }
        }
    }

    private func handleCardTap(_ card: ADBSAnimeCard) {
        if card.isEpisodeItem {
            Task {
                if let ctx = try? await AnimeDBSClient.shared.fetchEpisodeContext(
                    episodeURL: card.url,
                    knownSeriesPoster: card.posterURL,
                    knownSeriesTitle: card.title
                ), let seriesURL = ctx.seriesURL {
                    onOpenAnime(ADBSAnimeCard(
                        slug: seriesURL.lastPathComponent,
                        title: ctx.seriesTitle,
                        url: seriesURL,
                        posterURL: card.posterURL,
                        fallbackPosterURL: card.fallbackPosterURL,
                        episodeLabel: nil,
                        mediaType: card.mediaType,
                        languageBadges: card.languageBadges,
                        rating: card.rating,
                        isEpisodeItem: false
                    ))
                } else {
                    onWatchEpisode(ADBSEpisodeWatchRequest(
                        episodeTitle: card.title,
                        episodeURL: card.url,
                        seriesTitle: card.title,
                        seriesURL: nil,
                        posterURL: card.posterURL
                    ))
                }
            }
        } else {
            onOpenAnime(card)
        }
    }

    private func loadHome(force: Bool) async {
        if isLoading && !force { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        for attempt in 0..<2 {
            do {
                let payload = try await AnimeDBSClient.shared.fetchHome()
                heroes = payload.heroes
                latestEpisodes = payload.latestEpisodes
                recentAnime = payload.recentAnime
                return
            } catch {
                if attempt == 0 {
                    try? await Task.sleep(for: .milliseconds(1200))
                    continue
                }
                errorMessage = error.localizedDescription
            }
        }
    }
}
