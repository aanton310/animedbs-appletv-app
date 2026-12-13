import CryptoKit
import XCTest
@testable import AnimeDBS

private final class ADBSMockURLProtocol: URLProtocol {
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class AnimeDBSAuthAndParserTests: XCTestCase {
    override func tearDown() {
        ADBSMockURLProtocol.handler = nil
        super.tearDown()
    }

    func testLoginSubmitsCSRFFormAndCapturesSessionCookies() async throws {
        let client = AnimeDBSClient(protocolClasses: [ADBSMockURLProtocol.self])
        var capturedBody = ""

        ADBSMockURLProtocol.handler = { req in
            let url = req.url!
            if req.httpMethod == "GET" && url.path == "/login" {
                let html = """
                <form method="post" action="/login" class="account-form">
                    <input type="hidden" name="_token" value="csrf_abc_999">
                    <input name="login" required>
                    <input name="password" type="password" required>
                </form>
                """
                let resp = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Set-Cookie": "animedbs_session=pre_cookie_1; Path=/; HttpOnly"]
                )!
                return (resp, Data(html.utf8))
            }

            if req.httpMethod == "POST" && url.path == "/login" {
                if let stream = req.httpBodyStream {
                    stream.open()
                    var buf = [UInt8](repeating: 0, count: 4096)
                    let n = stream.read(&buf, maxLength: buf.count)
                    stream.close()
                    if n > 0 { capturedBody = String(decoding: buf.prefix(n), as: UTF8.self) }
                } else if let body = req.httpBody {
                    capturedBody = String(data: body, encoding: .utf8) ?? ""
                }
                let resp = HTTPURLResponse(
                    url: URL(string: "https://www.animedbs.online/")!,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Set-Cookie": "animedbs_session=auth_cookie_ok; Path=/; HttpOnly"]
                )!
                let home = #"<html><body><span class="account-name">OtakuUser</span></body></html>"#
                return (resp, Data(home.utf8))
            }

            return (HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!, Data())
        }

        let profile = try await client.login(identifier: "otaku@example.com", password: "secret_pw")
        XCTAssertTrue(capturedBody.contains("_token=csrf_abc_999"))
        XCTAssertTrue(capturedBody.contains("login=otaku%40example.com"))
        XCTAssertTrue(profile.cookieHeader.contains("auth_cookie_ok"))
        XCTAssertEqual(profile.displayName, "OtakuUser")
    }

    func testParsesSearchAndEpisodeTemplatesWithoutAds() async {
        let client = AnimeDBSClient()
        let searchHTML = """
        <section class="bixbox">
        <article class="bs"><div class="bsx"><a href="/anime/psyren/" title="Psyren"><div class="limit"><div class="typez TV">TV</div><div class="bt"><span class="epx">En emisión</span><span class="language-badges"><span class="language-badge">SUB</span></span></div><img src="/wp-content/uploads/2026/psyren.webp"></div><div class="tt"><h2>Psyren</h2></div></a></div></article>
        </section>
        """
        let cards = await client.parseCardArticles(in: searchHTML, isEpisodeDefault: false)
        XCTAssertEqual(cards.count, 1)
        XCTAssertEqual(cards[0].title, "Psyren")
        XCTAssertEqual(cards[0].url.absoluteString, "https://www.animedbs.online/anime/psyren/")
        XCTAssertEqual(cards[0].posterURL?.absoluteString, "https://www.animedbs.online/wp-content/uploads/2026/psyren.webp")

        let epHTML = """
        <span class="year">23/11/2026 · <a href="/anime/psyren/">Psyren</a></span>
        <h2>Psyren Episodio 7</h2>
        <select id="mirror"><option value="0" selected>Opción 1 - SUB</option><option value="1">Opción 2 - SUB</option></select>
        <template data-mirror="0"><video controls src="https://ddl.aysdo.xyz/d/Psyren07.mp4"></video></template>
        <template data-mirror="1"><iframe src="https://bysetayico.com/e/ojqanqhkmhde"></iframe></template>
        <nav class="naveps bignav episode-navigation"><div class="nvs"><a href="/psyren-episodio-6/">Anterior</a></div><div class="nvs"><a href="/psyren-episodio-8/">Siguiente ❯</a></div></nav>
        <script src="https://llvpn.com/tag.min.js"></script>
        """
        let ctx = await client.parseEpisodeContext(
            html: epHTML,
            episodeURL: URL(string: "https://www.animedbs.online/psyren-episodio-7/")!,
            knownSeriesPoster: nil,
            knownSeriesTitle: nil
        )
        XCTAssertEqual(ctx.seriesTitle, "Psyren")
        XCTAssertEqual(ctx.nextEpisodeURL?.absoluteString, "https://www.animedbs.online/psyren-episodio-8/")
        XCTAssertEqual(ctx.nextEpisodeTitle, "Psyren · Episodio 8")
        XCTAssertEqual(ctx.mirrors.count, 2)
        XCTAssertTrue(ctx.mirrors[0].isDirectVideo)
        XCTAssertEqual(ctx.mirrors[0].url.absoluteString, "https://ddl.aysdo.xyz/d/Psyren07.mp4")
        XCTAssertFalse(ctx.mirrors[1].isDirectVideo)
        XCTAssertEqual(ctx.mirrors[1].url.absoluteString, "https://bysetayico.com/e/ojqanqhkmhde")
    }

    func testDecryptsByseAESGCMPlaybackJSON() async throws {
        let client = AnimeDBSClient()
        let key1 = Data(repeating: 0x11, count: 16)
        let key2 = Data(repeating: 0x22, count: 16)
        let fullKey = SymmetricKey(data: key1 + key2)
        let nonce = try AES.GCM.Nonce(data: Data(repeating: 0x33, count: 12))
        let innerJSON = #"{"sources":[{"label":"1080p","height":1080,"url":"https://edge1.r66nv9ed.com/hls2/master.m3u8"}]}"#
        let sealed = try AES.GCM.seal(Data(innerJSON.utf8), using: fullKey, nonce: nonce)
        let combinedPayload = sealed.ciphertext + sealed.tag

        func b64u(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        }

        // version = 5 -> indices (1-based) 5 and (31 - 5) = 26 -> 0-based 4 and 25
        var parts = Array(repeating: b64u(Data(repeating: 0xAA, count: 16)), count: 30)
        parts[4] = b64u(key1)
        parts[25] = b64u(key2)

        let envelope: [String: Any] = [
            "playback": [
                "algorithm": "AES-256-GCM",
                "iv": b64u(Data(nonce)),
                "payload": b64u(combinedPayload),
                "key_parts": parts,
                "version": "5"
            ]
        ]
        let raw = try JSONSerialization.data(withJSONObject: envelope)
        let resolvedURL = try await client.decryptBysePlaybackJSON(from: raw)
        XCTAssertEqual(resolvedURL.absoluteString, "https://edge1.r66nv9ed.com/hls2/master.m3u8")
    }
}
