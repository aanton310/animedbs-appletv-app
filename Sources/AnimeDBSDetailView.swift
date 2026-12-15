import SwiftUI

struct AnimeDBSDetailView: View {
    let seedCard: ADBSAnimeCard

    @ObservedObject private var favorites = ADBSFavoritesStore.shared
    @ObservedObject private var history = ADBSHistoryStore.shared

    @State private var detail: ADBSAnimeDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var isResolvingStream = false
    @State private var activeStream: ADBSPlayableStream?
    @State private var streamError: String?
    @State private var activeContext: ADBSEpisodePlaybackContext?
    @FocusState private var isPrimaryButtonFocused: Bool

    private let episodeColumns = [
        GridItem(.adaptive(minimum: 290, maximum: 350), spacing: 26)
    ]

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    headerBanner
                        .padding(.horizontal, 60)

                    if let streamError {
                        Text(streamError)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.orange)
                            .padding(.horizontal, 60)
                    }

                    if isLoading && detail == nil {
                        HStack(spacing: 14) {
                            ProgressView()
                            Text("Cargando episodios…")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 60)
                    } else if let errorMessage, detail == nil {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(errorMessage).foregroundStyle(.orange)
                            Button("Reintentar") { Task { await loadDetail() } }
                                .buttonStyle(.borderedProminent)
                        }
                        .padding(.horizontal, 60)
                    } else if let detail {
                        if !detail.episodes.isEmpty {
                            episodesSection(detail)
                        } else {
                            Text("No se encontraron episodios publicados todavía.")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 60)
                        }
                    }
                }
                .padding(.top, 46)
                .padding(.bottom, 90)
            }
            .scrollClipDisabled()

            if isResolvingStream {
                ZStack {
                    Color.black.opacity(0.76).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Extrayendo video sin anuncios…")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(40)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .task {
            await loadDetail()
        }
        .fullScreenCover(item: $activeStream) { stream in
            ADBSFullScreenPlayerView(stream: stream, episodeList: detail?.episodes ?? [])
        }
        .onChange(of: activeStream == nil) { _, isNil in
            if isNil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    isPrimaryButtonFocused = true
                }
            }
        }
    }

    private func resumeEpisode(in detail: ADBSAnimeDetail?) -> ADBSEpisodeItem? {
        guard let detail else { return nil }
        if let entry = history.items.first(where: { $0.seriesURL == detail.url }) {
            if let match = detail.episodes.first(where: { $0.url == entry.episodeURL }) {
                return match
            }
        }
        return detail.episodes.first(where: { history.isWatched(episodeURL: $0.url) })
    }

    private var headerBanner: some View {
        let posterURL = detail?.posterURL ?? seedCard.posterURL
        let title = detail?.title ?? seedCard.title
        let isFav = favorites.contains(url: seedCard.url)

        return HStack(alignment: .top, spacing: 36) {
            ADBSRemoteImage(url: posterURL, fallbackURL: detail?.coverURL) {
                ZStack {
                    Color(red: 0.08, green: 0.14, blue: 0.25)
                    Image(systemName: "film")
                        .font(.system(size: 46))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .frame(width: 260, height: 375)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 1)
            }

            VStack(alignment: .leading, spacing: 14) {
                Text(title)
                    .font(.largeTitle.weight(.bold))
                    .lineLimit(2)

                HStack(spacing: 10) {
                    if let status = detail?.status, !status.isEmpty {
                        pill(status, color: Color.accentColor)
                    }
                    if let mt = detail?.mediaType ?? seedCard.mediaType, !mt.isEmpty {
                        pill(mt, color: .white.opacity(0.16))
                    }
                    if let rating = detail?.rating ?? seedCard.rating, !rating.isEmpty {
                        pill("★ \(rating)", color: .orange.opacity(0.85))
                    }
                    if let epCount = detail?.episodeCountText, !epCount.isEmpty {
                        pill("\(epCount) eps", color: .white.opacity(0.14))
                    }
                }

                if let genres = detail?.genres, !genres.isEmpty {
                    Text(genres.joined(separator: " · "))
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }

                if let synopsis = detail?.synopsis {
                    Text(synopsis)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(5)
                        .frame(maxWidth: 860, alignment: .leading)
                }

                HStack(spacing: 16) {
                    if let resumeEp = resumeEpisode(in: detail) {
                        Button {
                            Task { await playEpisode(resumeEp) }
                        } label: {
                            Label("Continuar \(resumeEp.label)", systemImage: "play.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .focused($isPrimaryButtonFocused)
                    }

                    if let firstPlayable = detail?.episodes.last ?? detail?.episodes.first {
                        Button {
                            Task { await playEpisode(firstPlayable) }
                        } label: {
                            Label("Ver \(firstPlayable.label)", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(resumeEpisode(in: detail) == nil ? Color.accentColor : Color.white.opacity(0.18))
                        .focused($isPrimaryButtonFocused, equals: resumeEpisode(in: detail) == nil)
                        .accessibilityIdentifier("detail_quick_play_button")
                    }

                    Button {
                        favorites.toggle(detail?.toCard() ?? seedCard)
                    } label: {
                        Label(isFav ? "En Favoritos" : "Guardar Favorito", systemImage: isFav ? "heart.fill" : "heart")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(.top, 6)
            }

            Spacer()
        }
        .focusSection()
    }

    private func episodesSection(_ detail: ADBSAnimeDetail) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Episodios (\(detail.episodes.count))")
                    .font(.title3.weight(.bold))
                Spacer()
            }
            .padding(.horizontal, 60)

            LazyVGrid(columns: episodeColumns, spacing: 22) {
                ForEach(detail.episodes) { ep in
                    let watched = history.isWatched(episodeURL: ep.url)
                    Button {
                        Task { await playEpisode(ep) }
                    } label: {
                        HStack(spacing: 14) {
                            Image(systemName: watched ? "checkmark.circle.fill" : "play.circle.fill")
                                .font(.title2)
                                .foregroundStyle(watched ? .green : Color.accentColor)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(ep.label)
                                    .font(.headline.weight(.bold))
                                    .foregroundStyle(.primary)
                                Text(ep.releaseDate ?? ep.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                        }
                        .padding(18)
                        .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.card)
                    .accessibilityIdentifier("detail_episode_button")
                }
            }
            .padding(.horizontal, 60)
        }
    }

    private func pill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption.weight(.bold))
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(color, in: Capsule())
            .foregroundStyle(.white)
    }

    private func loadDetail() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            detail = try await AnimeDBSClient.shared.fetchAnimeDetail(url: seedCard.url)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func playEpisode(_ ep: ADBSEpisodeItem) async {
        isResolvingStream = true
        streamError = nil
        defer { isResolvingStream = false }
        let poster = detail?.posterURL ?? seedCard.posterURL
        let seriesTitle = detail?.title ?? seedCard.title
        do {
            let ctx = try await AnimeDBSClient.shared.fetchEpisodeContext(
                episodeURL: ep.url,
                knownSeriesPoster: poster,
                knownSeriesTitle: seriesTitle
            )
            activeContext = ctx
            var stream = try await AnimeDBSClient.shared.resolveStream(from: ctx, preferredMirrorIndex: nil)
            stream.episodeURL = ep.url
            stream.seriesURL = detail?.url ?? seedCard.url
            stream.posterURL = poster
            if let htmlNextURL = ctx.nextEpisodeURL {
                stream.nextEpisode = ADBSNextEpisodeInfo(
                    episodeTitle: ctx.nextEpisodeTitle ?? "Siguiente episodio",
                    episodeURL: htmlNextURL,
                    seriesTitle: seriesTitle,
                    seriesURL: detail?.url ?? seedCard.url,
                    posterURL: poster
                )
            } else if let list = detail?.episodes {
                stream.nextEpisode = ADBSFullScreenPlayerView.resolveNextFromList(
                    currentEpisodeURL: ep.url,
                    in: list,
                    seriesTitle: seriesTitle,
                    seriesURL: detail?.url ?? seedCard.url,
                    posterURL: poster
                )
            }
            history.record(
                episodeTitle: ctx.episodeTitle,
                episodeURL: ep.url,
                seriesTitle: seriesTitle,
                seriesURL: detail?.url ?? seedCard.url,
                posterURL: poster
            )
            activeStream = stream
        } catch {
            streamError = error.localizedDescription
        }
    }
}

struct AnimeDBSEpisodePlayerEntryView: View {
    let request: ADBSEpisodeWatchRequest
    let onOpenSeries: (ADBSAnimeCard) -> Void

    @ObservedObject private var history = ADBSHistoryStore.shared

    @State private var context: ADBSEpisodePlaybackContext?
    @State private var isLoading = true
    @State private var isResolving = false
    @State private var activeStream: ADBSPlayableStream?
    @State private var errorMessage: String?

    var body: some View {
        ZStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    if let context {
                        HStack(alignment: .top, spacing: 34) {
                            ADBSRemoteImage(url: context.seriesPosterURL ?? request.posterURL) {
                                ZStack {
                                    Color(red: 0.08, green: 0.14, blue: 0.25)
                                    Image(systemName: "play.tv").font(.system(size: 46))
                                }
                            }
                            .frame(width: 250, height: 355)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                            VStack(alignment: .leading, spacing: 14) {
                                Text(context.seriesTitle)
                                    .font(.headline)
                                    .foregroundStyle(Color.accentColor)
                                Text(context.episodeTitle)
                                    .font(.largeTitle.weight(.bold))

                                Text("Selecciona un servidor para reproducir sin anuncios:")
                                    .font(.callout)
                                    .foregroundStyle(.secondary)

                                HStack(spacing: 14) {
                                    ForEach(context.mirrors.filter(\.isNativelySupported)) { mirror in
                                        Button {
                                            Task { await playMirror(mirror.index) }
                                        } label: {
                                            Label(mirror.label, systemImage: "play.fill")
                                        }
                                        .buttonStyle(.borderedProminent)
                                    }
                                }

                                if let seriesURL = context.seriesURL {
                                    Button {
                                        onOpenSeries(ADBSAnimeCard(
                                            slug: seriesURL.lastPathComponent,
                                            title: context.seriesTitle,
                                            url: seriesURL,
                                            posterURL: context.seriesPosterURL ?? request.posterURL,
                                            isEpisodeItem: false
                                        ))
                                    } label: {
                                        Label("Ver todos los episodios de la serie", systemImage: "list.bullet")
                                    }
                                    .buttonStyle(.bordered)
                                    .padding(.top, 8)
                                }
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 60)
                    } else if isLoading {
                        VStack(spacing: 16) {
                            ProgressView().scaleEffect(1.4)
                            Text("Cargando opciones del episodio…")
                                .font(.headline)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 110)
                    } else if let errorMessage {
                        VStack(spacing: 16) {
                            Text(errorMessage).font(.headline).foregroundStyle(.orange)
                            Button("Reintentar") { Task { await loadAndAutoPlay() } }
                                .buttonStyle(.borderedProminent)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 100)
                    }
                }
                .padding(.top, 52)
                .padding(.bottom, 90)
            }

            if isResolving {
                ZStack {
                    Color.black.opacity(0.75).ignoresSafeArea()
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Conectando con el servidor…")
                            .font(.headline)
                            .foregroundStyle(.white)
                    }
                    .padding(40)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
        }
        .task {
            await loadAndAutoPlay()
        }
        .fullScreenCover(item: $activeStream) { stream in
            ADBSFullScreenPlayerView(stream: stream, episodeList: [])
        }
    }

    private func loadAndAutoPlay() async {
        isLoading = true
        errorMessage = nil
        do {
            let ctx = try await AnimeDBSClient.shared.fetchEpisodeContext(
                episodeURL: request.episodeURL,
                knownSeriesPoster: request.posterURL,
                knownSeriesTitle: request.seriesTitle
            )
            context = ctx
            isLoading = false
            await playMirror(nil)
        } catch {
            isLoading = false
            errorMessage = error.localizedDescription
        }
    }

    private func playMirror(_ index: Int?) async {
        guard let ctx = context else { return }
        isResolving = true
        errorMessage = nil
        defer { isResolving = false }
        do {
            var stream = try await AnimeDBSClient.shared.resolveStream(from: ctx, preferredMirrorIndex: index)
            stream.episodeURL = request.episodeURL
            stream.seriesURL = ctx.seriesURL ?? request.seriesURL
            stream.posterURL = ctx.seriesPosterURL ?? request.posterURL
            if let htmlNextURL = ctx.nextEpisodeURL {
                stream.nextEpisode = ADBSNextEpisodeInfo(
                    episodeTitle: ctx.nextEpisodeTitle ?? "Siguiente episodio",
                    episodeURL: htmlNextURL,
                    seriesTitle: ctx.seriesTitle,
                    seriesURL: ctx.seriesURL ?? request.seriesURL,
                    posterURL: ctx.seriesPosterURL ?? request.posterURL
                )
            }
            history.record(
                episodeTitle: ctx.episodeTitle,
                episodeURL: request.episodeURL,
                seriesTitle: ctx.seriesTitle,
                seriesURL: ctx.seriesURL ?? request.seriesURL,
                posterURL: ctx.seriesPosterURL ?? request.posterURL
            )
            activeStream = stream
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
