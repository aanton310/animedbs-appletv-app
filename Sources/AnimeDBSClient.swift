import CryptoKit
import Foundation

enum ADBSClientError: LocalizedError {
    case invalidURL
    case networkFailure(String)
    case noPlayableStream
    case authFailure(String)
    case unauthorizedSession

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "URL no válida."
        case .networkFailure(let detail):
            return detail
        case .noPlayableStream:
            return "No se encontró un servidor compatible para reproducir este episodio en Apple TV."
        case .authFailure(let detail):
            return detail
        case .unauthorizedSession:
            return "La sesión de Anime DBS no es válida o expiró."
        }
    }
}

private final class ADBSRedirectCookieDelegate: NSObject, URLSessionTaskDelegate {
    private var jar: [String: String]

    init(initialJar: [String: String] = [:]) {
        self.jar = initialJar
    }

    func mergeCookies(into target: inout [String: String]) {
        for (k, v) in jar {
            target[k] = v
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        if let url = response.url {
            var fields: [String: String] = [:]
            for (k, v) in response.allHeaderFields {
                if let ks = k as? String, let vs = v as? String {
                    fields[ks] = vs
                }
            }
            for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
                jar[cookie.name] = cookie.value
            }
        }
        var redirected = request
        if let host = redirected.url?.host?.lowercased(), host.contains("animedbs.online"), !jar.isEmpty {
            redirected.setValue(jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        }
        completionHandler(redirected)
    }
}

private struct ByseVideoAPIResponse: Decodable {
    struct Playback: Decodable {
        let algorithm: String?
        let iv: String
        let payload: String
        let key_parts: [String]
        let version: String
    }
    let title: String?
    let playback: Playback?
}

private struct ByseDecryptedPlayback: Decodable {
    struct Source: Decodable {
        let label: String?
        let mime_type: String?
        let url: String
        let height: Int?
    }
    let sources: [Source]
}

actor AnimeDBSClient {
    static let shared = AnimeDBSClient()

    private let baseURL = URL(string: "https://www.animedbs.online")!
    private let browserUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"
    private let session: URLSession
    private let protocolClasses: [AnyClass]

    init(protocolClasses: [AnyClass] = []) {
        self.protocolClasses = protocolClasses
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 25
        cfg.timeoutIntervalForResource = 45
        cfg.httpCookieAcceptPolicy = .never
        cfg.httpShouldSetCookies = false
        if !protocolClasses.isEmpty {
            cfg.protocolClasses = protocolClasses + (cfg.protocolClasses ?? [])
        }
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15",
            "Accept-Language": "es-ES,es;q=0.9,en;q=0.8"
        ]
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - Authentication (Laravel + Livewire /login)

    func login(identifier: String, password: String) async throws -> ADBSUserProfile {
        let cleanID = identifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanID.isEmpty, !password.isEmpty else {
            throw ADBSClientError.authFailure("Ingresa tu usuario o correo y contraseña.")
        }

        let loginURL = URL(string: "https://www.animedbs.online/login")!
        var cookieJar: [String: String] = [:]

        var getReq = URLRequest(url: loginURL)
        getReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        getReq.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        getReq.setValue("https://www.animedbs.online/", forHTTPHeaderField: "Referer")

        let (getData, getResp) = try await session.data(for: getReq)
        guard let httpGet = getResp as? HTTPURLResponse else {
            throw ADBSClientError.authFailure("Sin respuesta de animedbs.online.")
        }
        absorbCookies(from: httpGet, for: loginURL, into: &cookieJar)
        let getHTML = String(data: getData, encoding: .utf8) ?? ""

        let csrfToken = extractCSRFToken(from: getHTML) ?? ""
        guard !csrfToken.isEmpty, !csrfToken.contains("__LSCACHE") else {
            throw ADBSClientError.authFailure("No se pudo obtener el token CSRF de Anime DBS.")
        }

        var postReq = URLRequest(url: loginURL)
        postReq.httpMethod = "POST"
        postReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        postReq.setValue("application/x-www-form-urlencoded; charset=utf-8", forHTTPHeaderField: "Content-Type")
        postReq.setValue(loginURL.absoluteString, forHTTPHeaderField: "Referer")
        postReq.setValue("https://www.animedbs.online", forHTTPHeaderField: "Origin")
        if !cookieJar.isEmpty {
            postReq.setValue(cookieHeaderString(from: cookieJar), forHTTPHeaderField: "Cookie")
        }
        postReq.httpBody = formEncodedBody([
            ("_token", csrfToken),
            ("login", cleanID),
            ("password", password)
        ])

        let redirectDelegate = ADBSRedirectCookieDelegate(initialJar: cookieJar)
        let authCfg = URLSessionConfiguration.ephemeral
        authCfg.timeoutIntervalForRequest = 30
        authCfg.httpCookieAcceptPolicy = .never
        authCfg.httpShouldSetCookies = false
        if !protocolClasses.isEmpty {
            authCfg.protocolClasses = protocolClasses + (authCfg.protocolClasses ?? [])
        }
        let authSession = URLSession(configuration: authCfg, delegate: redirectDelegate, delegateQueue: nil)
        defer { authSession.finishTasksAndInvalidate() }

        let (postData, postResp) = try await authSession.data(for: postReq)
        redirectDelegate.mergeCookies(into: &cookieJar)
        if let httpPost = postResp as? HTTPURLResponse {
            absorbCookies(from: httpPost, for: httpPost.url ?? loginURL, into: &cookieJar)
        }

        let finalURL = postResp.url ?? loginURL
        let responseHTML = String(data: postData, encoding: .utf8) ?? ""

        if let errorMsg = parseLoginError(from: responseHTML) {
            throw ADBSClientError.authFailure(errorMsg)
        }

        let isStillLoginPage = finalURL.path.lowercased().hasPrefix("/login")
            && responseHTML.contains("name=\"password\"")
        if isStillLoginPage {
            throw ADBSClientError.authFailure("Usuario/correo o contraseña incorrectos.")
        }

        let header = cookieHeaderString(from: cookieJar)
        let displayName = extractAuthenticatedUserName(from: responseHTML) ?? cleanID
        return ADBSUserProfile(
            displayName: displayName,
            username: cleanID,
            cookieHeader: header,
            lastVerifiedAt: Date()
        )
    }

    func verifySession(cookieHeader: String, fallbackName: String) async throws -> ADBSUserProfile {
        guard !cookieHeader.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ADBSClientError.unauthorizedSession
        }
        let checkURL = URL(string: "https://www.animedbs.online/login")!
        var req = URLRequest(url: checkURL)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")

        let (data, resp) = try await session.data(for: req)
        let finalURL = resp.url ?? checkURL
        let html = String(data: data, encoding: .utf8) ?? ""

        // Guest users stay on /login with password input; authenticated Laravel users redirect to / or show logout
        if finalURL.path.lowercased().hasPrefix("/login") && html.contains("name=\"password\"") {
            throw ADBSClientError.unauthorizedSession
        }

        let displayName = extractAuthenticatedUserName(from: html) ?? fallbackName
        return ADBSUserProfile(
            displayName: displayName,
            username: fallbackName,
            cookieHeader: cookieHeader,
            lastVerifiedAt: Date()
        )
    }

    // MARK: - Home, Search, Catalog, Schedule

    func fetchHome() async throws -> (heroes: [ADBSBannerSlide], latestEpisodes: [ADBSAnimeCard], recentAnime: [ADBSAnimeCard]) {
        let html = try await getString(url: baseURL, referer: baseURL.absoluteString)
        let heroes = parseHeroSlides(from: html)

        let sections = matchAll(in: html, pattern: #"<section[^>]*class="bixbox[^"]*"[^>]*>([\s\S]*?)</section>"#)
        var latestEpisodes: [ADBSAnimeCard] = []
        var recentAnime: [ADBSAnimeCard] = []

        for section in sections {
            if section.localizedCaseInsensitiveContains("Últimos episodios") {
                latestEpisodes = parseCardArticles(in: section, isEpisodeDefault: true)
            } else if section.localizedCaseInsensitiveContains("Animes Recientes") {
                recentAnime = parseCardArticles(in: section, isEpisodeDefault: false)
            }
        }

        if latestEpisodes.isEmpty && recentAnime.isEmpty {
            let fallback = parseCardArticles(in: html, isEpisodeDefault: false)
            recentAnime = fallback
        }
        return (heroes, latestEpisodes, recentAnime)
    }

    static func normalizeSearchQuery(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fetchSearch(query: String, page: Int = 1) async throws -> (items: [ADBSAnimeCard], hasNextPage: Bool) {
        let clean = Self.normalizeSearchQuery(query)
        guard !clean.isEmpty else { return ([], false) }

        var comps = URLComponents(string: "https://www.animedbs.online/")!
        var items = [URLQueryItem(name: "s", value: clean)]
        if page > 1 {
            items.append(URLQueryItem(name: "page", value: "\(page)"))
        }
        comps.queryItems = items
        guard let url = comps.url else { throw ADBSClientError.invalidURL }

        let html = try await getString(url: url, referer: baseURL.absoluteString)
        let parsed = parseCardArticles(in: html, isEpisodeDefault: false)
        let hasNext = hasNextPage(in: html, currentPage: page)
        return (parsed, hasNext)
    }

    func fetchCatalog(
        genre: String? = nil,
        status: String? = nil,
        type: String? = nil,
        sub: String? = nil,
        order: String? = "update",
        page: Int = 1
    ) async throws -> (items: [ADBSAnimeCard], filters: ADBSCatalogFilters, hasNextPage: Bool) {
        var comps = URLComponents(string: "https://www.animedbs.online/anime/")!
        var q: [URLQueryItem] = []
        if let genre, !genre.isEmpty { q.append(URLQueryItem(name: "genre", value: genre)) }
        if let status, !status.isEmpty { q.append(URLQueryItem(name: "status", value: status)) }
        if let type, !type.isEmpty { q.append(URLQueryItem(name: "type", value: type)) }
        if let sub, !sub.isEmpty { q.append(URLQueryItem(name: "sub", value: sub)) }
        if let order, !order.isEmpty { q.append(URLQueryItem(name: "order", value: order)) }
        if page > 1 { q.append(URLQueryItem(name: "page", value: "\(page)")) }
        comps.queryItems = q.isEmpty ? nil : q
        guard let url = comps.url else { throw ADBSClientError.invalidURL }

        let html = try await getString(url: url, referer: baseURL.absoluteString)
        let items = parseCardArticles(in: html, isEpisodeDefault: false)
        let filters = parseCatalogFilters(from: html)
        return (items, filters, hasNextPage(in: html, currentPage: page))
    }

    func fetchSchedule() async throws -> [ADBSScheduleDay] {
        let url = URL(string: "https://www.animedbs.online/calendario/")!
        let html = try await getString(url: url, referer: baseURL.absoluteString)
        return parseScheduleDays(from: html)
    }

    // MARK: - Detail & Episode Playback

    func fetchAnimeDetail(url: URL) async throws -> ADBSAnimeDetail {
        let html = try await getString(url: url, referer: baseURL.absoluteString)
        return parseAnimeDetail(html: html, url: url)
    }

    func fetchEpisodeContext(
        episodeURL: URL,
        knownSeriesPoster: URL? = nil,
        knownSeriesTitle: String? = nil
    ) async throws -> ADBSEpisodePlaybackContext {
        let html = try await getString(url: episodeURL, referer: baseURL.absoluteString)
        return parseEpisodeContext(
            html: html,
            episodeURL: episodeURL,
            knownSeriesPoster: knownSeriesPoster,
            knownSeriesTitle: knownSeriesTitle
        )
    }

    func resolveStream(
        from context: ADBSEpisodePlaybackContext,
        preferredMirrorIndex: Int? = nil
    ) async throws -> ADBSPlayableStream {
        var ordered = context.mirrors.filter(\.isNativelySupported)
        if let preferredMirrorIndex,
           let idx = ordered.firstIndex(where: { $0.index == preferredMirrorIndex }) {
            let chosen = ordered.remove(at: idx)
            ordered.insert(chosen, at: 0)
        }

        var lastError: Error = ADBSClientError.noPlayableStream
        for mirror in ordered {
            do {
                return try await extractStream(from: mirror, context: context)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func extractStream(from mirror: ADBSMirrorSource, context: ADBSEpisodePlaybackContext) async throws -> ADBSPlayableStream {
        let subtitle = "\(context.episodeTitle) · \(mirror.label)"
        if mirror.isDirectVideo {
            guard !isBlockedAdURL(mirror.url) else { throw ADBSClientError.noPlayableStream }
            let headers = [
                "Referer": "https://www.animedbs.online/",
                "User-Agent": browserUA
            ]
            return ADBSPlayableStream(
                streamURL: mirror.url,
                headers: headers,
                serverLabel: mirror.label,
                title: context.seriesTitle,
                subtitle: subtitle
            )
        }

        let host = (mirror.url.host ?? "").lowercased()
        let label = mirror.label.lowercased()

        if host.contains("byse") || (mirror.url.path.hasPrefix("/e/") && (label.contains("filemon") || label.contains("opción") || label.contains("opcion"))) {
            if let stream = try? await resolveByse(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle) {
                return stream
            }
        }
        if host.contains("ok.ru") {
            return try await resolveOKRu(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("rumble.com") {
            return try await resolveRumble(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("voe") || label.contains("voe") {
            return try await resolveVoe(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("yourupload") {
            return try await resolveYourUpload(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle)
        }
        if host.contains("mp4upload") {
            return try await resolveMP4Upload(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle)
        }
        return try await resolvePackedHLS(mirror.url, label: mirror.label, title: context.seriesTitle, subtitle: subtitle)
    }

    // MARK: - Byse AES-256-GCM Extractor (bysetayico / bysebuho / clones)

    func decryptBysePlaybackJSON(from jsonData: Data) throws -> URL {
        let api = try JSONDecoder().decode(ByseVideoAPIResponse.self, from: jsonData)
        guard let pb = api.playback,
              let ver = Int(pb.version.trimmingCharacters(in: .whitespacesAndNewlines)),
              ver >= 1, ver <= 20,
              ver <= pb.key_parts.count,
              (31 - ver) >= 1, (31 - ver) <= pb.key_parts.count,
              let part1 = decodeBase64URL(pb.key_parts[ver - 1]),
              let part2 = decodeBase64URL(pb.key_parts[(31 - ver) - 1]),
              let ivData = decodeBase64URL(pb.iv),
              let payloadData = decodeBase64URL(pb.payload),
              payloadData.count > 16 else {
            throw ADBSClientError.noPlayableStream
        }

        let keyData = part1 + part2
        let ciphertext = payloadData.dropLast(16)
        let tag = payloadData.suffix(16)
        let nonce = try AES.GCM.Nonce(data: ivData)
        let sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ciphertext, tag: tag)
        let decrypted = try AES.GCM.open(sealedBox, using: SymmetricKey(data: keyData))
        let playbackObj = try JSONDecoder().decode(ByseDecryptedPlayback.self, from: decrypted)

        let sortedSources = playbackObj.sources.sorted { ($0.height ?? 0) > ($1.height ?? 0) }
        for source in sortedSources {
            if let u = URL(string: source.url), !isBlockedAdURL(u) {
                return u
            }
        }
        throw ADBSClientError.noPlayableStream
    }

    private func resolveByse(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        let comps = embedURL.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        guard let eIdx = comps.firstIndex(of: "e"), eIdx + 1 < comps.count,
              let host = embedURL.host,
              let scheme = embedURL.scheme else {
            throw ADBSClientError.noPlayableStream
        }
        let code = comps[eIdx + 1]
        guard let apiURL = URL(string: "\(scheme)://\(host)/api/videos/\(code)") else {
            throw ADBSClientError.noPlayableStream
        }
        let origin = "\(scheme)://\(host)"
        let data = try await getData(url: apiURL, referer: embedURL.absoluteString)
        let streamURL = try decryptBysePlaybackJSON(from: data)
        return ADBSPlayableStream(
            streamURL: streamURL,
            headers: [
                "Referer": origin + "/",
                "Origin": origin,
                "User-Agent": browserUA
            ],
            serverLabel: label,
            title: title,
            subtitle: subtitle
        )
    }

    private func resolveOKRu(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        let html = try await getString(url: embedURL, referer: baseURL.absoluteString)
        let cleaned = html.replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "\\u0026", with: "&").replacingOccurrences(of: "\\/", with: "/")
        if let hlsRaw = firstCapture(in: cleaned, pattern: #"(https?://[^"'\\\s]+\.m3u8[^"'\\\s]*)"#),
           let hlsURL = URL(string: hlsRaw), !isBlockedAdURL(hlsURL) {
            return ADBSPlayableStream(
                streamURL: hlsURL,
                headers: ["Referer": "https://ok.ru/", "User-Agent": browserUA],
                serverLabel: label,
                title: title,
                subtitle: subtitle
            )
        }
        if let mp4Raw = firstCapture(in: cleaned, pattern: #"(https?://[^"'\\\s]+video\?[^"'\\\s]+)"#),
           let mp4URL = URL(string: mp4Raw), !isBlockedAdURL(mp4URL) {
            return ADBSPlayableStream(
                streamURL: mp4URL,
                headers: ["Referer": "https://ok.ru/", "User-Agent": browserUA],
                serverLabel: label,
                title: title,
                subtitle: subtitle
            )
        }
        throw ADBSClientError.noPlayableStream
    }

    private func resolveRumble(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        let html = try await getString(url: embedURL, referer: baseURL.absoluteString)
        guard let jsPath = firstCapture(in: html, pattern: #"((?:https://rumble\.com)?/embedJS/u4/[^"'\s<>]+)"#),
              let jsURL = resolveSiteURL(jsPath) ?? URL(string: jsPath) else {
            throw ADBSClientError.noPlayableStream
        }
        let body = try await getString(url: jsURL, referer: embedURL.absoluteString)
        let unescaped = body.replacingOccurrences(of: "\\/", with: "/")
        if let m3u8Raw = firstCapture(in: unescaped, pattern: #"(https?://[^"'\s\\]+\.m3u8[^"'\s\\]*)"#),
           let url = URL(string: m3u8Raw), !isBlockedAdURL(url) {
            return ADBSPlayableStream(
                streamURL: url,
                headers: ["Referer": "https://rumble.com/", "User-Agent": browserUA],
                serverLabel: label,
                title: title,
                subtitle: subtitle
            )
        }
        if let mp4Raw = firstCapture(in: unescaped, pattern: #"(https?://[^"'\s\\]+\.mp4[^"'\s\\]*)"#),
           let url = URL(string: mp4Raw), !isBlockedAdURL(url) {
            return ADBSPlayableStream(
                streamURL: url,
                headers: ["Referer": "https://rumble.com/", "User-Agent": browserUA],
                serverLabel: label,
                title: title,
                subtitle: subtitle
            )
        }
        throw ADBSClientError.noPlayableStream
    }

    private func resolveVoe(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        var (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        if let redirRaw = firstCapture(in: html, pattern: #"window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]"#),
           let redirURL = URL(string: redirRaw), !isBlockedAdURL(redirURL) {
            (html, finalURL) = try await getStringWithFinalURL(url: redirURL, referer: embedURL.absoluteString)
        }
        if let m3u8 = firstCapture(in: html, pattern: #"['"](https?://[^'"]+\.m3u8[^'"]*)['"]"#),
           let url = URL(string: m3u8), !isBlockedAdURL(url) {
            return ADBSPlayableStream(streamURL: url, headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA], serverLabel: label, title: title, subtitle: subtitle)
        }
        if let b64 = firstCapture(in: html, pattern: #"['"]hls['"]\s*:\s*['"]([A-Za-z0-9+/=]{24,})['"]"#),
           let data = Data(base64Encoded: b64),
           let decoded = String(data: data, encoding: .utf8),
           let url = URL(string: decoded), !isBlockedAdURL(url) {
            return ADBSPlayableStream(streamURL: url, headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA], serverLabel: label, title: title, subtitle: subtitle)
        }
        throw ADBSClientError.noPlayableStream
    }

    private func resolveYourUpload(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        guard let raw = firstCapture(in: html, pattern: #"file\s*:\s*['"](https?://[^'"]+\.mp4[^'"]*)['"]"#),
              let url = URL(string: raw), !isBlockedAdURL(url) else {
            throw ADBSClientError.noPlayableStream
        }
        return ADBSPlayableStream(streamURL: url, headers: ["Referer": finalURL.absoluteString, "User-Agent": browserUA], serverLabel: label, title: title, subtitle: subtitle)
    }

    private func resolveMP4Upload(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        let corpus = html + "\n" + extractAndDecodePackedScripts(from: html)
        guard let raw = firstCapture(in: corpus, pattern: #"(?:src\s*:\s*|file\s*:\s*|player\.src\()\s*['"](https?://[^'"]+\.mp4[^'"]*)['"]"#),
              let url = URL(string: raw), !isBlockedAdURL(url) else {
            throw ADBSClientError.noPlayableStream
        }
        let origin = originString(for: finalURL) ?? "https://www.mp4upload.com/"
        return ADBSPlayableStream(streamURL: url, headers: ["Referer": origin, "User-Agent": browserUA], serverLabel: label, title: title, subtitle: subtitle)
    }

    private func resolvePackedHLS(_ embedURL: URL, label: String, title: String, subtitle: String) async throws -> ADBSPlayableStream {
        let (html, finalURL) = try await getStringWithFinalURL(url: embedURL, referer: baseURL.absoluteString)
        let corpus = html + "\n" + extractAndDecodePackedScripts(from: html)
        let candidates = matchAll(in: corpus, pattern: #"((?:https?:)?//[^"'`\s<>]+\.m3u8[^"'`\s<>]*|/stream/[^"'`\s<>]+\.m3u8[^"'`\s<>]*)"#)
        let origin = originString(for: finalURL) ?? baseURL.absoluteString
        let headers = ["Referer": origin, "Origin": origin.trimmingCharacters(in: CharacterSet(charactersIn: "/")), "User-Agent": browserUA]
        for raw in candidates {
            if let url = resolveRelativeURL(raw, base: finalURL), !isBlockedAdURL(url) {
                return ADBSPlayableStream(streamURL: url, headers: headers, serverLabel: label, title: title, subtitle: subtitle)
            }
        }
        throw ADBSClientError.noPlayableStream
    }

    // MARK: - HTML Parsers

    func parseHeroSlides(from html: String) -> [ADBSBannerSlide] {
        guard let slider = firstCapture(in: html, pattern: #"<section id="slidertwo"[\s\S]*?</section>"#) else {
            return []
        }
        let blocks = matchAll(in: slider, pattern: #"<article class="swiper-slide[^"]*"[\s\S]*?</article>"#)
        var results: [ADBSBannerSlide] = []
        for block in blocks {
            guard let rawHref = firstCapture(in: block, pattern: #"<h2>\s*<a href="([^"]+)""#),
                  let url = resolveSiteURL(rawHref),
                  let rawTitle = firstCapture(in: block, pattern: #"<h2>\s*<a [^>]+>([^<]+)</a>\s*</h2>"#) else {
                continue
            }
            let title = decodeHTML(rawTitle)
            let rawImg = firstCapture(in: block, pattern: #"<img[^>]*class="hero-image"[^>]*src="([^"]+)""#)
                ?? firstCapture(in: block, pattern: #"<img[^>]*src="([^"]+)""#)
            let imgURL = rawImg.flatMap { resolveSiteURL($0) }
            let synopsis = decodeHTML(firstCapture(in: block, pattern: #"<p>([\s\S]*?)</p>"#) ?? "")
            let rating = firstCapture(in: block, pattern: #"fa-star[^>]*></i>\s*([0-9]+(?:\.[0-9]+)?)"#)
            let mediaType = firstCapture(in: block, pattern: #"<div class="hero-meta"><span>([^<]+)</span>"#).map(decodeHTML)
            let badges = matchAllCaptures(in: block, pattern: #"class="language-badge[^"]*"[^>]*>([^<]+)<"#).map(decodeHTML)
            let slug = url.lastPathComponent
            results.append(ADBSBannerSlide(
                id: url.absoluteString,
                slug: slug,
                title: title,
                synopsis: synopsis,
                url: url,
                backdropURL: imgURL,
                mediaType: mediaType,
                rating: rating,
                languageBadges: badges
            ))
        }
        return results
    }

    func parseCardArticles(in html: String, isEpisodeDefault: Bool) -> [ADBSAnimeCard] {
        let blocks = matchAll(in: html, pattern: #"<article class="bs[^"]*"[\s\S]*?</article>"#)
        var seen: Set<String> = []
        var items: [ADBSAnimeCard] = []
        for block in blocks {
            guard let rawHref = firstCapture(in: block, pattern: #"<a href="([^"]+)""#),
                  let url = resolveSiteURL(rawHref) else { continue }
            guard !seen.contains(url.absoluteString) else { continue }
            seen.insert(url.absoluteString)

            let rawTitle = firstCapture(in: block, pattern: #"<h2>([\s\S]*?)</h2>"#)
                ?? firstCapture(in: block, pattern: #"title="([^"]+)""#)
                ?? url.lastPathComponent
            let title = decodeHTML(stripTags(rawTitle))
            let rawImg = firstCapture(in: block, pattern: #"<img[^>]*src="([^"]+)""#)
                ?? firstCapture(in: block, pattern: #"<img[^>]*data-src="([^"]+)""#)
            let posterURL = rawImg.flatMap { resolveSiteURL($0) }
            let mediaType = firstCapture(in: block, pattern: #"<div class="typez[^"]*">([^<]+)</div>"#).map(decodeHTML)
            let epx = firstCapture(in: block, pattern: #"<span class="epx">([^<]+)</span>"#).map(decodeHTML)
            let badges = matchAllCaptures(in: block, pattern: #"class="language-badge[^"]*"[^>]*>([^<]+)<"#).map(decodeHTML)
            let isEp = isEpisodeDefault || !url.path.hasPrefix("/anime/")
            items.append(ADBSAnimeCard(
                slug: url.lastPathComponent,
                title: title,
                url: url,
                posterURL: posterURL,
                fallbackPosterURL: nil,
                episodeLabel: epx,
                mediaType: mediaType,
                languageBadges: badges,
                rating: nil,
                isEpisodeItem: isEp
            ))
        }
        return items
    }

    func parseCatalogFilters(from html: String) -> ADBSCatalogFilters {
        func extractOptions(selectName: String) -> [ADBSFilterOption] {
            guard let selectHTML = firstCapture(in: html, pattern: #"<select name="\#(selectName)"[^>]*>([\s\S]*?)</select>"#) else {
                return []
            }
            let rawOpts = matchAll(in: selectHTML, pattern: #"<option value="([^"]*)"[^>]*>([^<]+)</option>"#)
            var list: [ADBSFilterOption] = []
            for optTag in rawOpts {
                if let val = firstCapture(in: optTag, pattern: #"value="([^"]*)""#),
                   let labelRaw = firstCapture(in: optTag, pattern: #">([^<]+)</option>"#) {
                    let cleanLabel = cleanFilterLabel(decodeHTML(labelRaw), prefix: selectName)
                    list.append(ADBSFilterOption(id: "\(selectName)-\(val)", value: val, label: cleanLabel))
                }
            }
            return list
        }

        return ADBSCatalogFilters(
            genres: Array(extractOptions(selectName: "genre").prefix(30)),
            statuses: extractOptions(selectName: "status"),
            types: extractOptions(selectName: "type"),
            subs: extractOptions(selectName: "sub"),
            orders: extractOptions(selectName: "order")
        )
    }

    private func cleanFilterLabel(_ raw: String, prefix: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for p in ["Género ", "Estado ", "Tipo ", "Sub ", "Ordenar por "] {
            if text.hasPrefix(p) {
                text = String(text.dropFirst(p.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return text
    }

    func parseScheduleDays(from html: String) -> [ADBSScheduleDay] {
        let tabs = matchAll(in: html, pattern: #"<button[^>]*data-schedule-day="[^"]+"[\s\S]*?</button>"#)
        var days: [ADBSScheduleDay] = []
        for tab in tabs {
            guard let key = firstCapture(in: tab, pattern: #"data-schedule-day="([^"]+)""#) else { continue }
            let dayName = decodeHTML(firstCapture(in: tab, pattern: #"<span class="schedule-day-name">([^<]+)"#) ?? key.uppercased())
            let countLabel = decodeHTML(firstCapture(in: tab, pattern: #"<span class="schedule-day-count">([^<]+)</span>"#) ?? "")
            let dateLabel = decodeHTML(firstCapture(in: tab, pattern: #"<time[^>]*>([^<]+)</time>"#) ?? "")

            var items: [ADBSScheduleEntry] = []
            if let panel = firstCapture(in: html, pattern: #"id="schedule-panel-\#(NSRegularExpression.escapedPattern(for: key))"[\s\S]*?(?=<div[^>]*id="schedule-panel-|</section>)"#) {
                let cards = matchAll(in: panel, pattern: #"<article class="schedule-card"[\s\S]*?</article>"#)
                for card in cards {
                    guard let href = firstCapture(in: card, pattern: #"<a href="([^"]+)""#),
                          let url = resolveSiteURL(href),
                          let titleRaw = firstCapture(in: card, pattern: #"<h3>([^<]+)</h3>"#) else { continue }
                    let img = firstCapture(in: card, pattern: #"<img[^>]*src="([^"]+)""#).flatMap { resolveSiteURL($0) }
                    let ep = firstCapture(in: card, pattern: #"<span class="schedule-episode">([^<]+)</span>"#).map(decodeHTML)
                    let time = firstCapture(in: card, pattern: #"<span class="schedule-time">([^<]+)</span>"#).map(decodeHTML)
                    let type = firstCapture(in: card, pattern: #"<span class="schedule-type">([^<]+)</span>"#).map(decodeHTML)
                    items.append(ADBSScheduleEntry(
                        id: "\(key)-\(url.absoluteString)",
                        slug: url.lastPathComponent,
                        title: decodeHTML(titleRaw),
                        url: url,
                        posterURL: img,
                        episodeLabel: ep,
                        timeLabel: time,
                        mediaType: type
                    ))
                }
            }

            if !items.isEmpty {
                days.append(ADBSScheduleDay(id: key, key: key, title: dayName, dateLabel: dateLabel, countLabel: countLabel, items: items))
            }
        }
        return days
    }

    func parseAnimeDetail(html: String, url: URL) -> ADBSAnimeDetail {
        let title = decodeHTML(firstCapture(in: html, pattern: #"<h1 class="entry-title">([^<]+)</h1>"#) ?? url.lastPathComponent)
        let aliases = firstCapture(in: html, pattern: #"anime-overview-aliases[\s\S]*?<p>([\s\S]*?)</p>"#).map { decodeHTML(stripTags($0)) }
        let posterURL = firstCapture(in: html, pattern: #"class="anime-overview-poster"[^>]*src="([^"]+)""#).flatMap { resolveSiteURL($0) }
        let coverURL = firstCapture(in: html, pattern: #"class="anime-overview-cover">\s*<img[^>]*src="([^"]+)""#).flatMap { resolveSiteURL($0) }
        let rating = firstCapture(in: html, pattern: #"class="anime-overview-score"[\s\S]*?<strong>([^<]+)</strong>"#)
        let rawSynopsis = firstCapture(in: html, pattern: #"id="anime-synopsis"[^>]*>([\s\S]*?)</div>"#) ?? ""
        let synopsis = decodeHTML(stripTags(rawSynopsis))

        func metaField(_ label: String) -> String? {
            let pat = "<dt>\(NSRegularExpression.escapedPattern(for: label))</dt>\\s*<dd>([\\s\\S]*?)</dd>"
            return firstCapture(in: html, pattern: pat).map { decodeHTML(stripTags($0)) }
        }

        let genresHTML = firstCapture(in: html, pattern: #"class="anime-overview-genres">([\s\S]*?)</div>"#) ?? ""
        let genres = matchAll(in: genresHTML, pattern: #">([^<]+)</a>"#).map {
            decodeHTML(firstCapture(in: $0, pattern: #">([^<]+)</a>"#) ?? "")
        }.filter { !$0.isEmpty }

        let epBlock = firstCapture(in: html, pattern: #"id="episode-list"[\s\S]*?</ul>"#) ?? ""
        let epLis = matchAll(in: epBlock, pattern: #"<li[\s\S]*?</li>"#)
        var episodes: [ADBSEpisodeItem] = []
        for li in epLis {
            guard let href = firstCapture(in: li, pattern: #"<a href="([^"]+)""#),
                  let epURL = resolveSiteURL(href) else { continue }
            let num = decodeHTML(firstCapture(in: li, pattern: #"class="epl-num">([^<]+)</div>"#) ?? "")
            let epTitle = decodeHTML(firstCapture(in: li, pattern: #"class="epl-title">([^<]+)</div>"#) ?? epURL.lastPathComponent)
            let date = firstCapture(in: li, pattern: #"class="epl-date">([^<]+)</div>"#).map(decodeHTML)
            episodes.append(ADBSEpisodeItem(
                id: epURL.absoluteString,
                episodeNumber: num.isEmpty ? "EP" : num,
                label: "Ep \(num.isEmpty ? "?" : num)",
                title: epTitle,
                url: epURL,
                releaseDate: date
            ))
        }

        return ADBSAnimeDetail(
            slug: url.lastPathComponent,
            title: title,
            aliases: aliases,
            url: url,
            posterURL: posterURL ?? coverURL,
            coverURL: coverURL,
            synopsis: synopsis.isEmpty ? "Sin sinopsis disponible." : synopsis,
            status: metaField("Estado"),
            mediaType: metaField("Tipo"),
            releaseDate: metaField("Estreno"),
            duration: metaField("Duración"),
            episodeCountText: metaField("Episodios"),
            season: metaField("Temporada"),
            rating: rating,
            genres: genres,
            episodes: episodes
        )
    }

    func parseEpisodeContext(
        html: String,
        episodeURL: URL,
        knownSeriesPoster: URL?,
        knownSeriesTitle: String?
    ) -> ADBSEpisodePlaybackContext {
        let epTitle = decodeHTML(firstCapture(in: html, pattern: #"<h2>([^<]+)</h2>"#) ?? episodeURL.lastPathComponent)
        let seriesHref = firstCapture(in: html, pattern: #"class="year"[\s\S]*?<a href="(/anime/[^"]+)""#)
        let seriesURL = seriesHref.flatMap { resolveSiteURL($0) }
        let extractedSeriesTitle = firstCapture(in: html, pattern: #"class="year"[\s\S]*?<a href="/anime/[^"]+"[^>]*>([^<]+)</a>"#).map(decodeHTML)
        let seriesTitle = extractedSeriesTitle ?? knownSeriesTitle ?? epTitle

        var optionLabels: [String: String] = [:]
        if let selectHTML = firstCapture(in: html, pattern: #"<select id="mirror"[^>]*>([\s\S]*?)</select>"#) {
            let options = matchAll(in: selectHTML, pattern: #"<option value="([^"]+)"[^>]*>([^<]+)</option>"#)
            for opt in options {
                if let val = firstCapture(in: opt, pattern: #"value="([^"]+)""#),
                   let lbl = firstCapture(in: opt, pattern: #">([^<]+)</option>"#) {
                    optionLabels[val] = decodeHTML(lbl)
                }
            }
        }

        let templates = matchAll(in: html, pattern: #"<template data-mirror="([^"]+)">([\s\S]*?)</template>"#)
        var mirrors: [ADBSMirrorSource] = []
        for tpl in templates {
            guard let idxStr = firstCapture(in: tpl, pattern: #"data-mirror="([^"]+)""#),
                  let idx = Int(idxStr) else { continue }
            let rawLabel = optionLabels[idxStr] ?? "Opción \(idx + 1)"

            if let videoSrc = firstCapture(in: tpl, pattern: #"<video[^>]*src="([^"]+)""#),
               let mediaURL = resolveRelativeURL(decodeHTML(videoSrc), base: episodeURL),
               !isBlockedAdURL(mediaURL) {
                mirrors.append(ADBSMirrorSource(id: idx, index: idx, label: rawLabel, url: mediaURL, isDirectVideo: true))
                continue
            }
            if let iframeSrc = firstCapture(in: tpl, pattern: #"<iframe[^>]*src="([^"]+)""#),
               let embedURL = resolveRelativeURL(decodeHTML(iframeSrc), base: episodeURL),
               !isBlockedAdURL(embedURL) {
                mirrors.append(ADBSMirrorSource(id: idx, index: idx, label: rawLabel, url: embedURL, isDirectVideo: false))
            }
        }

        // Fallback if a page puts direct video or iframe directly inside #pembed without <template>
        if mirrors.isEmpty {
            if let pembed = firstCapture(in: html, pattern: #"id="pembed">([\s\S]*?)</div>"#) {
                if let videoSrc = firstCapture(in: pembed, pattern: #"<video[^>]*src="([^"]+)""#),
                   let mediaURL = resolveRelativeURL(decodeHTML(videoSrc), base: episodeURL),
                   !isBlockedAdURL(mediaURL) {
                    mirrors.append(ADBSMirrorSource(id: 0, index: 0, label: "Directo", url: mediaURL, isDirectVideo: true))
                } else if let iframeSrc = firstCapture(in: pembed, pattern: #"<iframe[^>]*src="([^"]+)""#),
                          let embedURL = resolveRelativeURL(decodeHTML(iframeSrc), base: episodeURL),
                          !isBlockedAdURL(embedURL) {
                    mirrors.append(ADBSMirrorSource(id: 0, index: 0, label: "Principal", url: embedURL, isDirectVideo: false))
                }
            }
        }

        let poster = knownSeriesPoster ?? firstCapture(in: html, pattern: #"<meta property="og:image" content="([^"]+)""#).flatMap { resolveSiteURL($0) }

        let nextEpisodeURL = firstCapture(
            in: html,
            pattern: #"<nav class="naveps[^"]*"[\s\S]*?<a href="([^"]+)"[^>]*>\s*Siguiente"#
        ).flatMap { resolveSiteURL($0) }

        let nextEpisodeTitle: String? = nextEpisodeURL.map { nextURL in
            let slug = nextURL.lastPathComponent
            if let num = firstCapture(in: slug, pattern: #"episodio-([0-9]+)"#) {
                return "\(seriesTitle) · Episodio \(num)"
            }
            return "Siguiente episodio"
        }

        return ADBSEpisodePlaybackContext(
            episodeTitle: epTitle,
            episodeURL: episodeURL,
            seriesTitle: seriesTitle,
            seriesURL: seriesURL,
            seriesPosterURL: poster,
            mirrors: mirrors,
            nextEpisodeURL: nextEpisodeURL,
            nextEpisodeTitle: nextEpisodeTitle
        )
    }

    // MARK: - Auth Helpers

    func extractCSRFToken(from html: String) -> String? {
        if let token = firstCapture(in: html, pattern: #"<input[^>]*name="_token"[^>]*value="([^"]+)""#),
           !token.contains("__LSCACHE") {
            return token
        }
        if let token = firstCapture(in: html, pattern: #"livewireScriptConfig\s*=\s*\{[^}]*"csrf"\s*:\s*"([^"]+)""#),
           !token.contains("__LSCACHE") {
            return token
        }
        return firstCapture(in: html, pattern: #"<meta name="csrf-token" content="([^"]+)""#)
    }

    private func parseLoginError(from html: String) -> String? {
        let patterns = [
            #"class="(?:account-error|form-error|invalid-feedback|alert[^"]*)">([\s\S]*?)</(?:p|div|span)>"#,
            #"data-auth-error[^>]*>([\s\S]*?)<"#
        ]
        for pat in patterns {
            if let raw = firstCapture(in: html, pattern: pat) {
                let msg = decodeHTML(stripTags(raw))
                if !msg.isEmpty { return msg }
            }
        }
        if html.localizedCaseInsensitiveContains("These credentials do not match") ||
           html.localizedCaseInsensitiveContains("credenciales no coinciden") {
            return "Usuario/correo o contraseña incorrectos."
        }
        return nil
    }

    private func extractAuthenticatedUserName(from html: String) -> String? {
        let patterns = [
            #"class="account-name"[^>]*>([^<]+)<"#,
            #"aria-label="Perfil de ([^"]+)""#,
            #"data-user-name="([^"]+)""#
        ]
        for pat in patterns {
            if let hit = firstCapture(in: html, pattern: pat) {
                let clean = decodeHTML(hit)
                if !clean.isEmpty { return clean }
            }
        }
        return nil
    }

    // MARK: - Network & Utility Helpers

    private func getData(url: URL, referer: String) async throws -> Data {
        var req = URLRequest(url: url)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw ADBSClientError.networkFailure("HTTP \(http.statusCode) al consultar \(url.host ?? "animedbs.online")")
        }
        return data
    }

    private func getString(url: URL, referer: String) async throws -> String {
        let data = try await getData(url: url, referer: referer)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    private func getStringWithFinalURL(url: URL, referer: String) async throws -> (String, URL) {
        var req = URLRequest(url: url)
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue(referer, forHTTPHeaderField: "Referer")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
            throw ADBSClientError.networkFailure("HTTP \(http.statusCode)")
        }
        let html = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (html, resp.url ?? url)
    }

    private func absorbCookies(from response: HTTPURLResponse, for url: URL, into jar: inout [String: String]) {
        var fields: [String: String] = [:]
        for (k, v) in response.allHeaderFields {
            if let ks = k as? String, let vs = v as? String {
                fields[ks] = vs
            }
        }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
            jar[cookie.name] = cookie.value
        }
    }

    private func cookieHeaderString(from jar: [String: String]) -> String {
        jar.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
    }

    private func formEncodedBody(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = pairs.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    func resolveSiteURL(_ raw: String) -> URL? {
        let decoded = decodeHTML(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !decoded.isEmpty else { return nil }
        if decoded.hasPrefix("//") {
            return URL(string: "https:" + decoded)
        }
        if let abs = URL(string: decoded), abs.scheme != nil {
            return abs
        }
        return URL(string: decoded, relativeTo: baseURL)?.absoluteURL
    }

    private func resolveRelativeURL(_ raw: String, base: URL) -> URL? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasPrefix("//") {
            return URL(string: "https:" + cleaned)
        }
        if let u = URL(string: cleaned), u.scheme != nil {
            return u
        }
        return URL(string: cleaned, relativeTo: base)?.absoluteURL
    }

    private func originString(for url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        return "\(scheme)://\(host)/"
    }

    private func hasNextPage(in html: String, currentPage: Int) -> Bool {
        if html.contains("rel=\"next\"") || html.contains("page=\(currentPage + 1)") {
            return true
        }
        if let countRaw = firstCapture(in: html, pattern: #"class="page-count">([0-9]+)\s*/\s*([0-9]+)</span>"#) {
            let nums = countRaw.split(separator: "/").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
            if nums.count == 2 { return nums[0] < nums[1] }
        }
        return false
    }

    private func isBlockedAdURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let blocked = ["aclib", "llvpn.com", "dd133.com", "adskeeper", "hai8g.com", "jads.co", "betteradsystem", "doubleclick"]
        return blocked.contains { host.contains($0) }
    }

    private func decodeBase64URL(_ str: String) -> Data? {
        var b64 = str.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: b64)
    }

    private func extractAndDecodePackedScripts(from html: String) -> String {
        let pattern = #"eval\(function\(p,a,c,k,e,[dr]\)\{[\s\S]*?\}\('([\s\S]*?)',\s*(\d+),\s*(\d+),\s*'([^']*)'\.split\('\|'\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return "" }
        let ns = html as NSString
        let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
        var out: [String] = []
        for m in matches where m.numberOfRanges >= 5 {
            let p = ns.substring(with: m.range(at: 1))
                .replacingOccurrences(of: "\\'", with: "'")
                .replacingOccurrences(of: "\\\"", with: "\"")
                .replacingOccurrences(of: "\\\\", with: "\\")
            let a = Int(ns.substring(with: m.range(at: 2))) ?? 36
            let k = ns.substring(with: m.range(at: 4)).components(separatedBy: "|")
            out.append(unpackDeanEdwards(payload: p, radix: a, keywords: k))
        }
        return out.joined(separator: "\n")
    }

    private func unpackDeanEdwards(payload: String, radix: Int, keywords: [String]) -> String {
        guard let tokenRegex = try? NSRegularExpression(pattern: #"\b[0-9a-zA-Z]+\b"#) else { return payload }
        let ns = payload as NSString
        let matches = tokenRegex.matches(in: payload, range: NSRange(location: 0, length: ns.length))
        var result = ""
        var cursor = 0
        for m in matches {
            let range = m.range
            if range.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: range.location - cursor))
            }
            let tok = ns.substring(with: range)
            if let idx = Int(tok, radix: radix), idx < keywords.count, !keywords[idx].isEmpty {
                result += keywords[idx]
            } else {
                result += tok
            }
            cursor = range.location + range.length
        }
        if cursor < ns.length {
            result += ns.substring(from: cursor)
        }
        return result
    }

    private func firstCapture(in text: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let ns = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let idx = match.numberOfRanges > 1 ? 1 : 0
        let r = match.range(at: idx)
        guard r.location != NSNotFound else { return nil }
        return ns.substring(with: r)
    }

    private func matchAll(in text: String, pattern: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            ns.substring(with: m.range)
        }
    }

    private func matchAllCaptures(in text: String, pattern: String, group: Int = 1) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return [] }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > group else { return nil }
            let r = m.range(at: group)
            guard r.location != NSNotFound else { return nil }
            return ns.substring(with: r)
        }
    }

    private func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#039;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
