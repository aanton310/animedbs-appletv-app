import SwiftUI

struct AnimeDBSSearchView: View {
    let onOpenAnime: (ADBSAnimeCard) -> Void
    let resetTrigger: Int

    @ObservedObject private var favorites = ADBSFavoritesStore.shared
    @AppStorage("animedbs_recent_searches_v1") private var recentSearchesData: Data = Data()

    @State private var query = ""
    @State private var activeQuery = ""
    @State private var results: [ADBSAnimeCard] = []
    @State private var suggestions: [ADBSAnimeCard] = []
    @State private var page = 1
    @State private var hasNextPage = false
    @State private var isSearching = false
    @State private var isLoadingMore = false
    @State private var didSearch = false
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?
    @State private var pendingFocusID: String?
    @FocusState private var focusedItemID: String?

    private let columns = [
        GridItem(.adaptive(minimum: 250, maximum: 290), spacing: 34)
    ]

    private var normalizedQuery: String {
        AnimeDBSClient.normalizeSearchQuery(query)
    }

    private var recentQueries: [String] {
        (try? JSONDecoder().decode([String].self, from: recentSearchesData)) ?? []
    }

    private let popularTerms = ["Naruto", "Bleach", "One Piece", "Dragon Ball", "Psyren", "Solo Leveling"]

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                if isSearching && results.isEmpty {
                    VStack(spacing: 16) {
                        ProgressView().scaleEffect(1.4)
                        Text("Buscando «\(normalizedQuery)» en Anime DBS…")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else if let errorMessage, results.isEmpty {
                    VStack(spacing: 16) {
                        Text(errorMessage)
                            .font(.headline)
                            .foregroundStyle(.orange)
                        Button("Reintentar") {
                            triggerSearch(immediate: true)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 70)
                } else if normalizedQuery.isEmpty {
                    suggestionsContent
                } else if didSearch && results.isEmpty {
                    VStack(spacing: 18) {
                        Image(systemName: "magnifyingglass.circle")
                            .font(.system(size: 56))
                            .foregroundStyle(.secondary)
                        Text("No se encontraron animes para «\(activeQuery)».")
                            .font(.title3.weight(.semibold))
                        Text("Prueba con otro título o elige una sugerencia rápida.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button {
                            clearSearch()
                        } label: {
                            Label("Limpiar búsqueda", systemImage: "xmark.circle")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 60)
                } else if !results.isEmpty {
                    HStack(spacing: 12) {
                        Text("Resultados para «\(activeQuery)»")
                            .font(.title3.weight(.bold))
                        Text("\(results.count) títulos")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.10), in: Capsule())
                    }
                    .padding(.horizontal, 60)

                    let rows = stride(from: 0, to: results.count, by: 5).map {
                        Array(results[$0..<min($0 + 5, results.count)])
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
                                    .accessibilityIdentifier("search_result_card")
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
                                guard !isLoadingMore else { return }
                                Task { await loadMore() }
                            } label: {
                                HStack(spacing: 12) {
                                    ZStack {
                                        if isLoadingMore {
                                            ProgressView()
                                        } else {
                                            Image(systemName: "plus.circle")
                                        }
                                    }
                                    .frame(width: 28, height: 28)
                                    Text(isLoadingMore ? "Cargando página \(page + 1)…" : "Cargar más (Pág. \(page + 1))")
                                }
                                .frame(minWidth: 460)
                            }
                            .buttonStyle(.borderedProminent)
                            .id("adbs_search_load_more")
                            .focused($focusedItemID, equals: "adbs_search_load_more")
                            .accessibilityIdentifier("adbs_search_load_more")
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 16)
                        .focusSection()
                    }
                }
            }
            .padding(.top, 28)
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
        .searchable(text: $query, prompt: "Buscar anime en Anime DBS")
        .onSubmit(of: .search) {
            triggerSearch(immediate: true)
        }
        .onChange(of: query) { _, newValue in
            let trimmed = AnimeDBSClient.normalizeSearchQuery(newValue)
            if trimmed.isEmpty {
                clearSearchStateOnly()
            } else if trimmed.count >= 2 {
                triggerSearch(immediate: false)
            }
        }
        .onChange(of: resetTrigger) { _, _ in
            clearSearch()
        }
        .task {
            if suggestions.isEmpty {
                suggestions = (try? await AnimeDBSClient.shared.fetchCatalog(order: "update", page: 1).items) ?? []
            }
        }
    }

    @ViewBuilder
    private var suggestionsContent: some View {
        VStack(alignment: .leading, spacing: 26) {
            if !recentQueries.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Búsquedas recientes")
                            .font(.title3.weight(.bold))
                        Spacer()
                        Button("Limpiar historial") {
                            recentSearchesData = Data()
                        }
                        .buttonStyle(.bordered)
                    }
                    .padding(.horizontal, 60)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 14) {
                            ForEach(recentQueries, id: \.self) { term in
                                Button {
                                    query = term
                                    triggerSearch(immediate: true)
                                } label: {
                                    Label(term, systemImage: "clock.arrow.circlepath")
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color.white.opacity(0.18))
                            }
                        }
                        .padding(.horizontal, 60)
                        .padding(.vertical, 8)
                    }
                    .scrollClipDisabled()
                }
                .focusSection()
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Búsquedas populares")
                    .font(.title3.weight(.bold))
                    .padding(.horizontal, 60)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(popularTerms, id: \.self) { term in
                            Button {
                                query = term
                                triggerSearch(immediate: true)
                            } label: {
                                Label(term, systemImage: "magnifyingglass")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(Color.accentColor.opacity(0.32))
                            .accessibilityIdentifier("quick_term_\(term)")
                        }
                    }
                    .padding(.horizontal, 60)
                    .padding(.vertical, 8)
                }
                .scrollClipDisabled()
            }
            .focusSection()

            if !suggestions.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Sugerencias para explorar")
                        .font(.title3.weight(.bold))
                        .padding(.horizontal, 60)

                    LazyVGrid(columns: columns, spacing: 42) {
                        ForEach(suggestions.prefix(12)) { card in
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
    }

    private func triggerSearch(immediate: Bool) {
        searchTask?.cancel()
        let q = normalizedQuery
        guard !q.isEmpty else {
            clearSearchStateOnly()
            return
        }
        searchTask = Task {
            if !immediate {
                try? await Task.sleep(for: .milliseconds(420))
            }
            guard !Task.isCancelled else { return }
            await executeSearch(q: q)
        }
    }

    private func executeSearch(q: String) async {
        isSearching = true
        errorMessage = nil
        page = 1
        defer { isSearching = false }
        do {
            let res = try await AnimeDBSClient.shared.fetchSearch(query: q, page: 1)
            results = res.items
            hasNextPage = res.hasNextPage
            activeQuery = q
            didSearch = true
            saveRecentQuery(q)
        } catch {
            if error is CancellationError { return }
            errorMessage = error.localizedDescription
        }
    }

    private func loadMore() async {
        guard !isLoadingMore, hasNextPage, !activeQuery.isEmpty else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let nextPage = page + 1
        if let res = try? await AnimeDBSClient.shared.fetchSearch(query: activeQuery, page: nextPage), !res.items.isEmpty {
            let seen = Set(results.map(\.id))
            let newItems = res.items.filter { !seen.contains($0.id) }
            results.append(contentsOf: newItems)
            hasNextPage = res.hasNextPage && !newItems.isEmpty
            page = nextPage
            pendingFocusID = newItems.first?.id ?? results.last?.id
        } else {
            hasNextPage = false
            pendingFocusID = results.last?.id
        }
    }

    private func saveRecentQuery(_ q: String) {
        var list = recentQueries.filter { $0.caseInsensitiveCompare(q) != .orderedSame }
        list.insert(q, at: 0)
        if list.count > 8 { list = Array(list.prefix(8)) }
        if let encoded = try? JSONEncoder().encode(list) {
            recentSearchesData = encoded
        }
    }

    private func clearSearchStateOnly() {
        searchTask?.cancel()
        results = []
        activeQuery = ""
        didSearch = false
        errorMessage = nil
        page = 1
        hasNextPage = false
    }

    private func clearSearch() {
        query = ""
        clearSearchStateOnly()
    }
}
