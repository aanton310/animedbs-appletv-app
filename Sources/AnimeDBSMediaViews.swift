import AVFoundation
import AVKit
import SwiftUI
import UIKit

actor ADBSImageLoader {
    static let shared = ADBSImageLoader()

    private let cache = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let session: URLSession

    private init() {
        cache.countLimit = 350
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.urlCache = URLCache(memoryCapacity: 64 * 1024 * 1024, diskCapacity: 256 * 1024 * 1024)
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Referer": "https://www.animedbs.online/",
            "Origin": "https://www.animedbs.online",
            "Accept": "image/avif,image/webp,image/apng,image/*,*/*;q=0.8"
        ]
        self.session = URLSession(configuration: cfg)
    }

    func cachedImage(for urls: [URL]) -> (URL, UIImage)? {
        for url in urls {
            if let hit = cache.object(forKey: url as NSURL) {
                return (url, hit)
            }
        }
        return nil
    }

    func image(for urls: [URL]) async -> (URL, UIImage)? {
        for url in urls {
            if let hit = cache.object(forKey: url as NSURL) {
                return (url, hit)
            }
            if let loaded = await fetchSingle(url: url) {
                return (url, loaded)
            }
        }
        return nil
    }

    private func fetchSingle(url: URL) async -> UIImage? {
        if let existing = inFlight[url] {
            return await existing.value
        }

        let task = Task<UIImage?, Never> {
            var req = URLRequest(url: url)
            req.setValue("https://www.animedbs.online/", forHTTPHeaderField: "Referer")
            req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse,
                  (200...299).contains(http.statusCode),
                  let uiImage = UIImage(data: data) else {
                return nil
            }
            return uiImage
        }

        inFlight[url] = task
        let loaded = await task.value
        inFlight[url] = nil
        if let loaded {
            cache.setObject(loaded, forKey: url as NSURL)
        }
        return loaded
    }
}

struct ADBSRemoteImage<Placeholder: View>: View {
    let url: URL?
    let fallbackURL: URL?
    @ViewBuilder let placeholder: () -> Placeholder

    @State private var image: UIImage?
    @State private var loadedURL: URL?

    init(
        url: URL?,
        fallbackURL: URL? = nil,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.fallbackURL = fallbackURL
        self.placeholder = placeholder
    }

    private var candidateURLs: [URL] {
        var list: [URL] = []
        if let url { list.append(url) }
        if let fallbackURL, !list.contains(fallbackURL) { list.append(fallbackURL) }
        return list
    }

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                placeholder()
            }
        }
        .task(id: "\(url?.absoluteString ?? "")|\(fallbackURL?.absoluteString ?? "")") {
            let candidates = candidateURLs
            guard !candidates.isEmpty else {
                image = nil
                loadedURL = nil
                return
            }
            if let loadedURL, candidates.contains(loadedURL), image != nil { return }
            if let (hitURL, hitImg) = await ADBSImageLoader.shared.cachedImage(for: candidates) {
                image = hitImg
                loadedURL = hitURL
                return
            }
            image = nil
            if let (fetchedURL, fetchedImg) = await ADBSImageLoader.shared.image(for: candidates) {
                guard !Task.isCancelled else { return }
                image = fetchedImg
                loadedURL = fetchedURL
            }
        }
    }
}

struct ADBSAnimePosterTile: View {
    let card: ADBSAnimeCard
    var isFavorite: Bool = false
    var isWatched: Bool = false
    var width: CGFloat = 250
    var height: CGFloat = 360

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .topTrailing) {
                ADBSRemoteImage(url: card.posterURL, fallbackURL: card.fallbackPosterURL) {
                    ZStack {
                        LinearGradient(
                            colors: [Color(red: 0.08, green: 0.14, blue: 0.25), Color(red: 0.04, green: 0.07, blue: 0.14)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "tv.fill")
                            .font(.system(size: 38))
                            .foregroundStyle(Color.accentColor.opacity(0.6))
                    }
                }
                .frame(width: width, height: height)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.75)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack {
                    HStack(spacing: 6) {
                        if let mediaType = card.mediaType, !mediaType.isEmpty {
                            Text(mediaType)
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.accentColor, in: Capsule())
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        if isFavorite {
                            Image(systemName: "heart.fill")
                                .font(.caption)
                                .foregroundStyle(.red)
                                .padding(6)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                        if isWatched {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.green)
                                .padding(6)
                                .background(.black.opacity(0.65), in: Circle())
                        }
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        if let epLabel = card.episodeLabel, !epLabel.isEmpty {
                            Text(epLabel)
                                .font(.caption2.weight(.bold))
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .foregroundStyle(.white)
                        }
                        Spacer(minLength: 4)
                        ForEach(card.languageBadges.prefix(2), id: \.self) { badge in
                            Text(badge)
                                .font(.caption2.weight(.black))
                                .lineLimit(1)
                                .fixedSize()
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(badge == "LAT" ? Color.orange : Color.white.opacity(0.22), in: Capsule())
                                .foregroundStyle(.white)
                        }
                    }
                }
                .padding(12)
            }
            .frame(width: width, height: height)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.14), lineWidth: 1)
            }

            Text(card.title)
                .font(.callout.weight(.semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .frame(width: width, height: 50, alignment: .topLeading)
                .foregroundStyle(.primary)
        }
    }
}

struct ADBSNativePlayerController: UIViewControllerRepresentable {
    let stream: ADBSPlayableStream
    let onPlaybackError: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPlaybackError: onPlaybackError)
    }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        let options: [String: Any] = stream.headers.isEmpty
            ? [:]
            : ["AVURLAssetHTTPHeaderFieldsKey": stream.headers]
        let asset = AVURLAsset(url: stream.streamURL, options: options)
        let item = AVPlayerItem(asset: asset)

        let titleMeta = AVMutableMetadataItem()
        titleMeta.identifier = .commonIdentifierTitle
        titleMeta.value = stream.title as NSString
        let subMeta = AVMutableMetadataItem()
        subMeta.identifier = .commonIdentifierDescription
        subMeta.value = stream.subtitle as NSString
        item.externalMetadata = [titleMeta, subMeta]

        let player = AVPlayer(playerItem: item)
        context.coordinator.observe(item: item)
        controller.player = player
        controller.showsPlaybackControls = true
        player.play()
        return controller
    }

    func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.invalidate()
        uiViewController.player?.pause()
        uiViewController.player = nil
    }

    final class Coordinator: NSObject {
        private let onPlaybackError: (String) -> Void
        private var statusObs: NSKeyValueObservation?
        private var didNotifyError = false

        init(onPlaybackError: @escaping (String) -> Void) {
            self.onPlaybackError = onPlaybackError
        }

        func observe(item: AVPlayerItem) {
            statusObs = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
                guard let self, !self.didNotifyError else { return }
                if observedItem.status == .failed {
                    self.didNotifyError = true
                    let message = observedItem.error?.localizedDescription ?? "No se pudo cargar el video."
                    DispatchQueue.main.async {
                        self.onPlaybackError(message)
                    }
                }
            }
        }

        func invalidate() {
            statusObs?.invalidate()
            statusObs = nil
        }
    }
}

struct ADBSFullScreenPlayerView: View {
    let stream: ADBSPlayableStream
    @Environment(\.dismiss) private var dismiss
    @State private var playerError: String?

    var body: some View {
        ZStack {
            ADBSNativePlayerController(stream: stream) { err in
                playerError = err
            }
            .ignoresSafeArea()

            if let playerError {
                ZStack {
                    Color.black.opacity(0.88).ignoresSafeArea()
                    VStack(spacing: 20) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 52))
                            .foregroundStyle(.orange)
                        Text("No se pudo reproducir este servidor")
                            .font(.title3.weight(.bold))
                        Text(playerError)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 640)
                        Button("Cerrar reproductor") {
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding(36)
                }
            }
        }
    }
}
