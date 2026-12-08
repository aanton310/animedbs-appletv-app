import SwiftUI

struct AnimeDBSLibraryView: View {
    enum TabSection: String, CaseIterable {
        case favorites = "Favoritos"
        case history = "Historial"
    }

    let onOpenAnime: (ADBSAnimeCard) -> Void
    let onWatchEpisode: (ADBSEpisodeWatchRequest) -> Void

    @ObservedObject private var favorites = ADBSFavoritesStore.shared
    @ObservedObject private var history = ADBSHistoryStore.shared

    @State private var section: TabSection = .favorites

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 34)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                HStack(spacing: 16) {
                    Text(section == .favorites ? "Mis Favoritos" : "Historial de Reproducción")
                        .font(.title2.weight(.bold))

                    Spacer()

                    Picker("Biblioteca", selection: $section) {
                        ForEach(TabSection.allCases, id: \.self) { sec in
                            Text(sec.rawValue).tag(sec)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 400)

                    if section == .history && !history.items.isEmpty {
                        Button(role: .destructive) {
                            history.clear()
                        } label: {
                            Label("Limpiar", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                    }
                }
                .padding(.horizontal, 60)

                if section == .favorites {
                    if favorites.items.isEmpty {
                        emptyView(
                            icon: "heart.slash",
                            title: "Aún no tienes favoritos",
                            subtitle: "Mantén pulsado sobre un anime o usa el botón Favorito en la ficha del anime."
                        )
                    } else {
                        LazyVGrid(columns: columns, spacing: 42) {
                            ForEach(favorites.items) { card in
                                Button {
                                    onOpenAnime(card)
                                } label: {
                                    ADBSAnimePosterTile(card: card, isFavorite: true, width: 250, height: 350)
                                }
                                .buttonStyle(.card)
                                .contextMenu {
                                    Button(role: .destructive) {
                                        favorites.remove(card)
                                    } label: {
                                        Label("Quitar de Favoritos", systemImage: "heart.slash")
                                    }
                                }
                            }
                        }
                        .padding(.horizontal, 60)
                    }
                } else {
                    if history.items.isEmpty {
                        emptyView(
                            icon: "clock",
                            title: "Tu historial está vacío",
                            subtitle: "Los episodios que reproduzcas en Anime DBS aparecerán aquí con su miniatura."
                        )
                    } else {
                        LazyVGrid(columns: columns, spacing: 42) {
                            ForEach(history.items) { entry in
                                Button {
                                    onWatchEpisode(ADBSEpisodeWatchRequest(
                                        episodeTitle: entry.episodeTitle,
                                        episodeURL: entry.episodeURL,
                                        seriesTitle: entry.seriesTitle,
                                        seriesURL: entry.seriesURL,
                                        posterURL: entry.posterURL
                                    ))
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
                                    ADBSAnimePosterTile(card: card, isFavorite: false, isWatched: true, width: 250, height: 350)
                                }
                                .buttonStyle(.card)
                            }
                        }
                        .padding(.horizontal, 60)
                    }
                }
            }
            .padding(.top, 52)
            .padding(.bottom, 90)
        }
        .scrollClipDisabled()
    }

    private func emptyView(icon: String, title: String, subtitle: String) -> some View {
        VStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 54))
                .foregroundStyle(.secondary)
            Text(title)
                .font(.title3.weight(.semibold))
            Text(subtitle)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 640)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 110)
    }
}
