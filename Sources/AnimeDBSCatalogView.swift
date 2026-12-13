import SwiftUI

struct AnimeDBSCatalogView: View {
    enum Mode: String, CaseIterable {
        case catalog = "Directorio"
        case schedule = "Calendario"
    }

    let onOpenAnime: (ADBSAnimeCard) -> Void

    @ObservedObject private var favorites = ADBSFavoritesStore.shared

    @State private var mode: Mode = .catalog
    @State private var filters: ADBSCatalogFilters = .empty
    @State private var selectedSub: String = ""
    @State private var selectedGenre: String = ""
    @State private var selectedOrder: String = "update"
    @State private var items: [ADBSAnimeCard] = []
    @State private var scheduleDays: [ADBSScheduleDay] = []
    @State private var selectedScheduleKey: String = ""
    @State private var page = 1
    @State private var hasNextPage = false
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var pendingFocusID: String?
    @FocusState private var focusedItemID: String?

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 34)
    ]

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 16) {
                    Text(mode == .catalog ? "Catálogo de Anime DBS" : "Calendario Semanal")
                        .font(.title2.weight(.bold))

                    Spacer()

                    Picker("Sección", selection: $mode) {
                        ForEach(Mode.allCases, id: \.self) { m in
                            Text(m.rawValue).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 420)
                }
                .padding(.horizontal, 60)

                if mode == .catalog {
                    catalogSection
                } else {
                    scheduleSection
                }
            }
            .padding(.top, 52)
            .padding(.bottom, 90)
        }
        .scrollClipDisabled()
        .onChange(of: pendingFocusID) { _, targetID in
            guard let targetID else { return }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(60))
                proxy.scrollTo(targetID, anchor: .center)
                try? await Task.sleep(for: .milliseconds(150))
                focusedItemID = targetID
                try? await Task.sleep(for: .milliseconds(80))
                if focusedItemID != targetID {
                    proxy.scrollTo(targetID, anchor: .center)
                    focusedItemID = targetID
                }
                pendingFocusID = nil
            }
        }
        }
        .task {
            if items.isEmpty {
                await reloadCatalog()
            }
            if scheduleDays.isEmpty {
                scheduleDays = (try? await AnimeDBSClient.shared.fetchSchedule()) ?? []
                if selectedScheduleKey.isEmpty {
                    selectedScheduleKey = scheduleDays.first?.key ?? ""
                }
            }
        }
    }

    @ViewBuilder
    private var catalogSection: some View {
        if !filters.subs.isEmpty || !filters.genres.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !filters.subs.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(filters.subs) { opt in
                                Button(opt.label) {
                                    selectedSub = opt.value
                                    Task { await reloadCatalog() }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedSub == opt.value ? Color.accentColor : Color.white.opacity(0.14))
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 6)
                    }
                    .scrollClipDisabled()
                    .focusSection()
                }

                if !filters.genres.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(filters.genres) { opt in
                                Button(opt.label) {
                                    selectedGenre = opt.value
                                    Task { await reloadCatalog() }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(selectedGenre == opt.value ? Color.accentColor : Color.white.opacity(0.14))
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 6)
                    }
                    .scrollClipDisabled()
                    .focusSection()
                }
            }
        }

        if isLoading && items.isEmpty {
            VStack(spacing: 16) {
                ProgressView().scaleEffect(1.4)
                Text("Cargando directorio…")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 90)
        } else if let errorMessage, items.isEmpty {
            VStack(spacing: 16) {
                Text(errorMessage).font(.headline).foregroundStyle(.orange)
                Button("Reintentar") { Task { await reloadCatalog() } }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 90)
        } else if items.isEmpty {
            Text("No hay animes para esta combinación de filtros.")
                .font(.headline)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 60)
                .padding(.top, 60)
        } else {
            let rows = stride(from: 0, to: items.count, by: 5).map {
                Array(items[$0..<min($0 + 5, items.count)])
            }
            LazyVStack(alignment: .leading, spacing: 42) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, rowItems in
                    HStack(spacing: 40) {
                        ForEach(rowItems) { card in
                            let isFav = favorites.contains(url: card.url)
                            Button {
                                onOpenAnime(card)
                            } label: {
                                ADBSAnimePosterTile(
                                    card: card,
                                    isFavorite: isFav,
                                    width: 250,
                                    height: 350
                                )
                            }
                            .buttonStyle(.card)
                            .id(card.id)
                            .focused($focusedItemID, equals: card.id)
                            .accessibilityIdentifier("catalog_anime_card")
                            .contextMenu {
                                Button {
                                    favorites.toggle(card)
                                } label: {
                                    Label(isFav ? "Quitar de Favoritos" : "Añadir a Favoritos", systemImage: isFav ? "heart.slash" : "heart.fill")
                                }
                            }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(.horizontal, 60)

            if hasNextPage {
                HStack {
                    Spacer()
                    Button {
                        guard !isLoading else { return }
                        Task { await loadMore() }
                    } label: {
                        HStack(spacing: 12) {
                            ZStack {
                                if isLoading {
                                    ProgressView()
                                } else {
                                    Image(systemName: "plus.circle")
                                }
                            }
                            .frame(width: 28, height: 28)
                            Text(isLoading ? "Cargando página \(page + 1)…" : "Cargar más (Pág. \(page + 1))")
                        }
                        .frame(minWidth: 460)
                    }
                    .buttonStyle(.borderedProminent)
                    .id("adbs_cat_load_more")
                    .focused($focusedItemID, equals: "adbs_cat_load_more")
                    .accessibilityIdentifier("adbs_cat_load_more")
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
                .focusSection()
            }
        }
    }

    @ViewBuilder
    private var scheduleSection: some View {
        if scheduleDays.isEmpty {
            VStack(spacing: 14) {
                ProgressView().scaleEffect(1.3)
                Text("Cargando calendario semanal…")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 90)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(scheduleDays) { day in
                        Button("\(day.title) (\(day.items.count))") {
                            selectedScheduleKey = day.key
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(selectedScheduleKey == day.key ? Color.accentColor : Color.white.opacity(0.14))
                    }
                }
                .padding(.horizontal, 60)
                .padding(.vertical, 8)
            }
            .scrollClipDisabled()
            .focusSection()

            let activeDay = scheduleDays.first(where: { $0.key == selectedScheduleKey }) ?? scheduleDays.first
            if let activeDay {
                LazyVGrid(columns: columns, spacing: 42) {
                    ForEach(activeDay.items) { entry in
                        let card = ADBSAnimeCard(
                            slug: entry.slug,
                            title: entry.title,
                            url: entry.url,
                            posterURL: entry.posterURL,
                            episodeLabel: [entry.episodeLabel, entry.timeLabel].compactMap { $0 }.joined(separator: " · "),
                            mediaType: entry.mediaType,
                            isEpisodeItem: false
                        )
                        Button {
                            onOpenAnime(card)
                        } label: {
                            ADBSAnimePosterTile(
                                card: card,
                                isFavorite: favorites.contains(url: card.url),
                                width: 250,
                                height: 350
                            )
                        }
                        .buttonStyle(.card)
                    }
                }
                .padding(.horizontal, 60)
            }
        }
    }

    private func reloadCatalog() async {
        isLoading = true
        errorMessage = nil
        page = 1
        defer { isLoading = false }
        do {
            let res = try await AnimeDBSClient.shared.fetchCatalog(
                genre: selectedGenre,
                status: nil,
                type: nil,
                sub: selectedSub,
                order: selectedOrder,
                page: 1
            )
            items = res.items
            if filters.genres.isEmpty && !res.filters.genres.isEmpty {
                filters = res.filters
            }
            hasNextPage = res.hasNextPage
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoading, hasNextPage else { return }
        isLoading = true
        defer { isLoading = false }
        let nextPage = page + 1
        if let res = try? await AnimeDBSClient.shared.fetchCatalog(
            genre: selectedGenre,
            status: nil,
            type: nil,
            sub: selectedSub,
            order: selectedOrder,
            page: nextPage
        ), !res.items.isEmpty {
            let seen = Set(items.map(\.id))
            let newItems = res.items.filter { !seen.contains($0.id) }
            items.append(contentsOf: newItems)
            hasNextPage = res.hasNextPage && !newItems.isEmpty
            page = nextPage
            pendingFocusID = newItems.first?.id ?? items.last?.id
        } else {
            hasNextPage = false
            pendingFocusID = items.last?.id
        }
    }
}
