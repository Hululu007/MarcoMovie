// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// V27 (0.8.8 / 115) Core Regression Suite:
// - ClearLogo schema v5 + short/ambiguous title ("Fjord" / "峡湾") anti-corporate-brand Bing hijack protection
//   + `.marcoClearLogoDidRefresh` + `invalidateLogoCachesForManualScrape` + `SeriesScrapeOverride.originalTitle`
// - Actor-solo / character-poster purity filter (`BookCoverArtworkFilter`)
// - TMDB official main `poster_path` protection + anti-0-vote fan poster gate + `TmdbImageSize.adaptive`
// - TMDB reverse-proxy URL normalization + custom mirror 5xx fallback + one-tap `testConnectivity` diagnostic
// - Manual scrape TMDB + Douban `subject_suggest` candidate search & cross-hydration (`疾风劲草` poster + backdrop + ClearLogo)
// - Version 0.8.8 propagation across client headers & user agents

import Foundation
import XCTest
@testable import MarcoIOSCore

// MARK: - Thread-Safe Mock Transport Helpers

private final class V27LockedBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: Value

    init(_ initial: Value) {
        self.storage = initial
    }

    var value: Value {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storage = newValue
        }
    }

    @discardableResult
    func withLock<R>(_ body: (inout Value) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&storage)
    }
}

private struct V27MockHTTPResponse: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data

    static func json(_ obj: Any, statusCode: Int = 200) -> V27MockHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return V27MockHTTPResponse(
            statusCode: statusCode,
            headers: ["Content-Type": "application/json; charset=utf-8"],
            body: data
        )
    }

    static func binary(_ data: Data, contentType: String = "image/png", statusCode: Int = 200) -> V27MockHTTPResponse {
        V27MockHTTPResponse(
            statusCode: statusCode,
            headers: ["Content-Type": contentType],
            body: data
        )
    }
}

private final class V27MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let handlerBox = V27LockedBox<(@Sendable (URLRequest) -> V27MockHTTPResponse)?>(nil)
    private let stateLock = NSLock()
    private var isStopped = false

    static func setHandler(_ handler: (@Sendable (URLRequest) -> V27MockHTTPResponse)?) {
        handlerBox.value = handler
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        stateLock.lock()
        let stoppedNow = isStopped
        stateLock.unlock()
        if stoppedNow { return }

        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let spec = Self.handlerBox.value?(request) ?? V27MockHTTPResponse(
            statusCode: 404,
            headers: [:],
            body: Data()
        )
        stateLock.lock()
        let cancelledAfterHandler = isStopped
        stateLock.unlock()
        if cancelledAfterHandler { return }

        let http = HTTPURLResponse(
            url: url,
            statusCode: spec.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: spec.headers
        )!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        if !spec.body.isEmpty {
            client?.urlProtocol(self, didLoad: spec.body)
        }
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        stateLock.lock()
        isStopped = true
        stateLock.unlock()
    }
}

private func makeV27MockSession() -> URLSession {
    let cfg = URLSessionConfiguration.ephemeral
    cfg.protocolClasses = [V27MockURLProtocol.self]
    cfg.timeoutIntervalForRequest = 10
    cfg.timeoutIntervalForResource = 20
    return URLSession(configuration: cfg)
}

private func makeV27IsolatedStorage() throws -> (IOSStorageManager, URL) {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("marco_v27_tests_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let storage = IOSStorageManager(storageDirectory: dir, keychain: InMemoryKeychainStore())
    return (storage, dir)
}

final class V27ArtworkScrapeNavBarAndTmdbTests: XCTestCase {

    override func setUp() {
        super.setUp()
        V27MockURLProtocol.setHandler(nil)
        TmdbNetworkCoordinator.shared.clearMirrorOverrides()
        TmdbNetworkCoordinator.shared.resetCircuitBreakers()
    }

    override func tearDown() {
        V27MockURLProtocol.setHandler(nil)
        TmdbNetworkCoordinator.shared.clearMirrorOverrides()
        TmdbNetworkCoordinator.shared.resetCircuitBreakers()
        super.tearDown()
    }

    // MARK: - 1. ClearLogo Schema v5, Fjord/峡湾 Anti-Corporate Hijack & SeriesScrapeOverride.originalTitle

    func test01_ClearLogoSchemaV5FjordAntiCorporateHijackAndOriginalTitlePersistence() throws {
        XCTAssertEqual(StylizedTitleLogoService.currentCacheSchemaVersion, 5)
        XCTAssertEqual(Notification.Name.marcoClearLogoDidRefresh.rawValue, "marco.clearlogo.didRefresh")

        // Short ambiguous title "峡湾" / "Fjord" must block corporate brand vector directories (Accenture Fjord, Fjord Line ferry, seeklogo, worldvectorlogo)
        // while keeping legitimate entertainment ClearLogo candidates.
        let bingHtml = """
        <a class="iusc" m="{&quot;murl&quot;:&quot;https://seeklogo.example/logo-png/35/2/fjord-accenture-logo-png_seeklogo-350011.png&quot;,&quot;turl&quot;:&quot;https://bing-thumb.example/th?id=OIP.accentureFjord&amp;w=300&amp;h=120&quot;,&quot;t&quot;:&quot;Fjord Accenture Design Logo PNG Vector&quot;}"></a>
        <a class="iusc" m="{&quot;murl&quot;:&quot;https://worldvectorlogo.example/logos/fjord-line-ferry.png&quot;,&quot;turl&quot;:&quot;https://bing-thumb.example/th?id=OIP.fjordLineFerry&amp;w=300&amp;h=120&quot;,&quot;t&quot;:&quot;Fjord Line Ferry Boat Brand Logo&quot;}"></a>
        <a class="iusc" m="{&quot;murl&quot;:&quot;https://generic.example/generic-fjord-logo.png&quot;,&quot;turl&quot;:&quot;https://bing-thumb.example/th?id=OIP.genericFjord&amp;w=300&amp;h=120&quot;,&quot;t&quot;:&quot;Fjord Transparent PNG&quot;}"></a>
        <a class="iusc" m="{&quot;murl&quot;:&quot;https://fanart.example/fanart/movies/99881/hdmovielogo/fjord-movie-clearlogo.png&quot;,&quot;turl&quot;:&quot;https://bing-thumb.example/th?id=OIP.fjordMovieClearlogo&amp;w=300&amp;h=120&quot;,&quot;t&quot;:&quot;峡湾 Fjord 电影 官方片名 clearlogo 透明&quot;}"></a>
        """

        let cjkCandidates = StylizedTitleLogoService.parseBingTransparentLogoCandidates(
            html: bingHtml,
            targetTitle: "峡湾"
        )
        XCTAssertFalse(
            cjkCandidates.contains(where: { $0.contains("seeklogo") || $0.contains("worldvectorlogo") || $0.contains("generic-fjord") }),
            "Short title '峡湾' must reject corporate brand logo directories and uncued generic hits; got \(cjkCandidates)"
        )
        XCTAssertTrue(
            cjkCandidates.contains(where: { $0.contains("fjord-movie-clearlogo") || $0.contains("OIP.fjordMovieClearlogo") }),
            "Legitimate film ClearLogo with entertainment cue must survive filtering; got \(cjkCandidates)"
        )

        let latinCandidates = StylizedTitleLogoService.parseBingTransparentLogoCandidates(
            html: bingHtml,
            targetTitle: "Fjord"
        )
        XCTAssertFalse(
            latinCandidates.contains(where: { $0.contains("seeklogo") || $0.contains("worldvectorlogo") || $0.contains("generic-fjord") }),
            "Short Latin title 'Fjord' must reject corporate brand logos and uncued generic hits; got \(latinCandidates)"
        )
        XCTAssertTrue(
            latinCandidates.contains(where: { $0.contains("fjord-movie-clearlogo") || $0.contains("OIP.fjordMovieClearlogo") }),
            "Legitimate film ClearLogo for 'Fjord' must be accepted; got \(latinCandidates)"
        )

        // SeriesScrapeOverride.originalTitle Codable & Dictionary backward-compatible round-trip
        let override = SeriesScrapeOverride(
            matchedTitle: "峡湾",
            originalTitle: "Fjord",
            matchedYear: "2026",
            source: "tmdb",
            subjectId: "movie:99881",
            isTv: false,
            posterUrl: "https://image.tmdb.org/t/p/original/fjord_poster.jpg",
            backdropUrl: "https://image.tmdb.org/t/p/original/fjord_backdrop.jpg",
            logoUrl: "https://image.tmdb.org/t/p/original/fjord_logo_zh.png"
        )
        XCTAssertFalse(override.isEmpty)
        let encoded = try JSONEncoder().encode(override)
        let decoded = try JSONDecoder().decode(SeriesScrapeOverride.self, from: encoded)
        XCTAssertEqual(decoded.originalTitle, "Fjord")
        XCTAssertEqual(decoded.logoUrl, "https://image.tmdb.org/t/p/original/fjord_logo_zh.png")

        // Legacy payload missing `originalTitle` must still decode cleanly with `""`
        let legacyJson = Data("""
        {"matchedTitle":"疾风劲草","matchedYear":"2026","source":"douban","subjectId":"36991234"}
        """.utf8)
        let decodedLegacy = try JSONDecoder().decode(SeriesScrapeOverride.self, from: legacyJson)
        XCTAssertEqual(decodedLegacy.matchedTitle, "疾风劲草")
        XCTAssertEqual(decodedLegacy.originalTitle, "")

        let fromDict = SeriesScrapeOverride.fromDictionary([
            "matchedTitle": "峡湾",
            "original_title": "Fjord",
            "logoUrl": "https://image.tmdb.org/t/p/original/fjord_logo.png",
        ])
        XCTAssertEqual(fromDict.originalTitle, "Fjord")

        // Targeted manual-scrape invalidation must clear matching cached ClearLogo without crashing
        let logoCacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco_v27_logo_cache_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: logoCacheDir) }
        let logoService = StylizedTitleLogoService(cacheDirectory: logoCacheDir)
        logoService.invalidateLogoCachesForManualScrape(
            titles: ["峡湾", "Fjord", "疾风劲草"],
            years: ["2026"],
            directUrls: ["https://image.tmdb.org/t/p/original/fjord_logo.png"]
        )
    }

    // MARK: - 2. Actor-Solo & Character-Poster Purity Filter

    func test02_ActorSoloAndCharacterPosterPurityFilter() {
        // Must detect Chinese & English actor-solo / character-poster markers
        XCTAssertTrue(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "疾风劲草 郭京飞 单人海报 人物海报"))
        XCTAssertTrue(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "主角 个人剧照 角色定妆照"))
        XCTAssertTrue(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "Character Poster Solo Promo Still"))
        XCTAssertTrue(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "主演写真 明星写真 路透"))

        // Official work poster descriptions must NOT be false-positived
        XCTAssertFalse(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "疾风劲草 官方主海报 高清无字 4K"))
        XCTAssertFalse(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "Fjord 2026 Official Theatrical Key Art Poster"))

        // URL detection
        XCTAssertTrue(BookCoverArtworkFilter.isActorSoloOrCharacterPosterUrl("https://img9.douban.example/view/celebrity/raw/public/p12345.jpg"))
        XCTAssertTrue(BookCoverArtworkFilter.isActorSoloOrCharacterPosterUrl("https://cdn.example/drama/actor_pic_01.jpg"))
        XCTAssertTrue(BookCoverArtworkFilter.isActorSoloOrCharacterPosterUrl("https://cdn.example/posters/character_poster_hero.jpg"))
        XCTAssertFalse(BookCoverArtworkFilter.isActorSoloOrCharacterPosterUrl("https://image.tmdb.org/t/p/original/official_main_keyart.jpg"))

        // Context detection (cast list / role caption)
        XCTAssertTrue(BookCoverArtworkFilter.isActorSoloPosterContext("<span>演员表</span> 郭京飞 饰 林默", targetTitle: "疾风劲草"))
        XCTAssertFalse(BookCoverArtworkFilter.isActorSoloPosterContext("《疾风劲草》官方定档全阵容主海报 高清无水印", targetTitle: "疾风劲草"))

        // Target-title awareness: if the show's actual title contains "个人" or "明星", don't self-block on that token
        XCTAssertFalse(BookCoverArtworkFilter.containsActorSoloOrCharacterPosterMarker(in: "明星大侦探 官方主海报", targetTitle: "明星大侦探"))
    }

    // MARK: - 3. TMDB Official Main Poster Protection & Screen-Aspect-Adaptive Image Sizing

    func test03_TmdbOfficialMainPosterProtectionAndAdaptiveScreenSizing() {
        // 3A. TmdbImageSize.adaptive across card, iPhone, Duo unfolded/folded, and iPad
        XCTAssertEqual(
            TmdbImageSize.adaptive(stagePixelWidth: 360, stagePixelHeight: 540, aspectBucket: .portrait),
            .card,
            "Small portrait card should select w500 (.card)"
        )
        XCTAssertEqual(
            TmdbImageSize.adaptive(stagePixelWidth: 720, stagePixelHeight: 1080, aspectBucket: .portrait),
            .still,
            "Medium portrait stage should select w780 (.still)"
        )
        XCTAssertEqual(
            TmdbImageSize.adaptive(stagePixelWidth: 1179, stagePixelHeight: 1768, aspectBucket: .portrait),
            .hero,
            "iPhone portrait hero (1179px wide) should select w1280 (.hero)"
        )
        XCTAssertEqual(
            TmdbImageSize.adaptive(stagePixelWidth: 2732, stagePixelHeight: 1536, aspectBucket: .landscape),
            .heroOriginal,
            "iPad Pro / Duo unfolded UHD landscape hero must select original (.heroOriginal)"
        )
        XCTAssertEqual(
            TmdbImageSize.adaptive(stagePixelWidth: 1800, stagePixelHeight: 1920, aspectBucket: .nearSquare),
            .heroOriginal,
            "iPhone Duo near-square unfolded stage (1800px) must select original (.heroOriginal)"
        )

        // 3B. Anti-0-vote fan/character poster protection:
        // When ALL textless posters have vote_count == 0 and are NOT the official main poster,
        // while a verified official main poster exists in `posters[]`, prefer the verified official main poster.
        let imagesWithUnvotedFanTextless: [String: Any] = [
            "_marco_official_poster_path": "/official_main_series_poster.jpg",
            "posters": [
                [
                    "file_path": "/fan_actor_solo_textless.jpg",
                    "iso_639_1": NSNull(),
                    "width": 2000,
                    "height": 3000,
                    "vote_average": 0.0,
                    "vote_count": 0,
                ],
                [
                    "file_path": "/official_main_series_poster.jpg",
                    "iso_639_1": "zh",
                    "width": 1600,
                    "height": 2400,
                    "vote_average": 8.4,
                    "vote_count": 12,
                ],
            ],
            "backdrops": [],
        ]
        let pickedForSeries = TmdbNetworkCoordinator.selectBestTextlessKeyArtPath(
            fromImagesJson: imagesWithUnvotedFanTextless,
            preferPortrait: true,
            requirePureTextlessPortrait: false
        )
        XCTAssertEqual(
            pickedForSeries,
            "/official_main_series_poster.jpg",
            "Must prefer verified official main poster over 0-vote unverified textless fan/actor upload"
        )

        // When `requirePureTextlessPortrait: true`, still strictly honor pure textless contract
        let pickedPureOnly = TmdbNetworkCoordinator.selectBestTextlessKeyArtPath(
            fromImagesJson: imagesWithUnvotedFanTextless,
            preferPortrait: true,
            requirePureTextlessPortrait: true
        )
        XCTAssertEqual(pickedPureOnly, "/fan_actor_solo_textless.jpg")

        // When a textless poster IS voted (vote_count > 0), keep preferring verified textless key-art
        let imagesWithVotedTextless: [String: Any] = [
            "_marco_official_poster_path": "/official_main_tagged.jpg",
            "posters": [
                [
                    "file_path": "/verified_textless_keyart.jpg",
                    "iso_639_1": NSNull(),
                    "width": 2000,
                    "height": 3000,
                    "vote_average": 8.8,
                    "vote_count": 9,
                ],
                [
                    "file_path": "/official_main_tagged.jpg",
                    "iso_639_1": "zh",
                    "width": 1600,
                    "height": 2400,
                    "vote_average": 8.1,
                    "vote_count": 10,
                ],
            ],
            "backdrops": [],
        ]
        let pickedVotedTextless = TmdbNetworkCoordinator.selectBestTextlessKeyArtPath(
            fromImagesJson: imagesWithVotedTextless,
            preferPortrait: true,
            requirePureTextlessPortrait: false
        )
        XCTAssertEqual(pickedVotedTextless, "/verified_textless_keyart.jpg")
    }

    // MARK: - 4. TMDB Reverse-Proxy URL Normalization, Mirror 5xx Fallback & Connectivity Diagnostic

    func test04_TmdbReverseProxyNormalizationMirrorFallbackAndConnectivityDiagnostic() async throws {
        // 4A. normalizeMirrorBaseUrl(_:for:)
        XCTAssertEqual(
            TmdbNetworkCoordinator.normalizeMirrorBaseUrl("tmdb-api.example/3/", for: .api),
            "https://tmdb-api.example"
        )
        XCTAssertEqual(
            TmdbNetworkCoordinator.normalizeMirrorBaseUrl("https://proxy.example/tmdb/3", for: .api),
            "https://proxy.example/tmdb"
        )
        XCTAssertEqual(
            TmdbNetworkCoordinator.normalizeMirrorBaseUrl("tmdb-img.example/t/p/original/", for: .image),
            "https://tmdb-img.example"
        )
        XCTAssertEqual(
            TmdbNetworkCoordinator.normalizeMirrorBaseUrl("https://cdn.example/mirror/t/p/w1280", for: .image),
            "https://cdn.example/mirror"
        )
        XCTAssertEqual(
            TmdbNetworkCoordinator.normalizeMirrorBaseUrl("https://api.themoviedb.org/3", for: .api),
            "",
            "Official TMDB API host must normalize to empty string (direct mode)"
        )
        XCTAssertEqual(
            TmdbNetworkCoordinator.normalizeMirrorBaseUrl("https://image.tmdb.org/t/p/original", for: .image),
            "",
            "Official TMDB Image host must normalize to empty string (direct mode)"
        )

        // 4B. Custom mirror returning 502 must gracefully fall back to official TMDB route instead of dead-ending
        let (storage, tempDir) = try makeV27IsolatedStorage()
        defer { try? FileManager.default.removeItem(at: tempDir) }
        storage.setTmdbMirrors(
            apiMirror: "https://broken-mirror.example.test",
            imageMirror: "https://good-img-mirror.example.test"
        )
        storage.saveTmdbApiKey("v27_test_api_key")
        TmdbNetworkCoordinator.shared.resetCircuitBreakers()

        let requestedHosts = V27LockedBox<[String]>([])
        V27MockURLProtocol.setHandler { request in
            let host = request.url?.host?.lowercased() ?? ""
            requestedHosts.withLock { $0.append(host) }
            if host == "broken-mirror.example.test" {
                return V27MockHTTPResponse(statusCode: 502, headers: [:], body: Data("Bad Gateway".utf8))
            }
            if host == "api.themoviedb.org" {
                return .json(["images": ["secure_base_url": "https://image.tmdb.org/t/p/"]], statusCode: 200)
            }
            if host == "good-img-mirror.example.test" {
                return .binary(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]), statusCode: 200)
            }
            return V27MockHTTPResponse(statusCode: 404, headers: [:], body: Data())
        }

        let session = makeV27MockSession()
        defer { session.invalidateAndCancel() }
        let fallbackData = await TmdbNetworkCoordinator.shared.fetchApiData(
            urlString: "https://api.themoviedb.org/3/configuration?api_key=v27_test_api_key",
            session: session,
            storage: storage,
            overrideTimeoutSeconds: 2.0
        )
        XCTAssertNotNil(fallbackData, "Custom API mirror 502 must automatically fall back to official TMDB API")
        XCTAssertTrue(requestedHosts.value.contains("broken-mirror.example.test"))
        XCTAssertTrue(requestedHosts.value.contains("api.themoviedb.org"))

        // 4C. One-tap connectivity diagnostic
        storage.setTmdbMirrors(
            apiMirror: "https://good-api-mirror.example.test",
            imageMirror: "https://good-img-mirror.example.test"
        )
        V27MockURLProtocol.setHandler { request in
            let host = request.url?.host?.lowercased() ?? ""
            if host == "good-api-mirror.example.test" {
                return .json(["images": ["base_url": "https://image.tmdb.org/t/p/"]], statusCode: 200)
            }
            if host == "good-img-mirror.example.test" {
                return .binary(Data([0x89, 0x50, 0x4E, 0x47]), statusCode: 200)
            }
            return V27MockHTTPResponse(statusCode: 404, headers: [:], body: Data())
        }

        let report = await TmdbNetworkCoordinator.shared.testConnectivity(
            apiKey: "v27_test_api_key",
            session: session,
            storage: storage
        )
        XCTAssertTrue(report.apiReachable)
        XCTAssertTrue(report.apiAuthValid)
        XCTAssertTrue(report.imageReachable)
        XCTAssertTrue(report.apiRouteLabel.contains("good-api-mirror.example.test"))
        XCTAssertTrue(report.imageRouteLabel.contains("good-img-mirror.example.test"))
        XCTAssertFalse(report.summaryText.isEmpty)
    }

    // MARK: - 5. Manual Scrape Candidates (TMDB + Douban subject_suggest) & ClearLogo Hydration ("疾风劲草")

    func test05_ManualScrapeTmdbDoubanCandidatesAndHydrationWithClearLogo() async throws {
        TmdbNetworkCoordinator.shared.setMirrorOverrides(apiMirror: "", imageMirror: "")
        defer { TmdbNetworkCoordinator.shared.clearMirrorOverrides() }
        TmdbNetworkCoordinator.shared.resetCircuitBreakers()
        TmdbNetworkCoordinator.shared.invalidateSharedImagesCache(titles: ["疾风劲草", "Against the Wind"])

        V27MockURLProtocol.setHandler { request in
            let urlStr = request.url?.absoluteString ?? ""
            if urlStr.contains("/3/search/multi") {
                return .json([
                    "results": [
                        [
                            "id": 258901,
                            "media_type": "tv",
                            "name": "疾风劲草",
                            "original_name": "疾风劲草",
                            "first_air_date": "2026-04-12",
                            "overview": "一部围绕职场与悬疑博弈展开的当代都市剧。",
                            "vote_average": 8.2,
                            "poster_path": "/jfjc_official_poster.jpg",
                            "backdrop_path": "/jfjc_official_backdrop.jpg",
                            "original_language": "zh",
                            "origin_country": ["CN"],
                            "genre_ids": [18],
                        ],
                    ],
                ])
            }
            if urlStr.contains("/3/tv/258901/images") {
                return .json([
                    "id": 258901,
                    "posters": [
                        [
                            "file_path": "/jfjc_official_poster.jpg",
                            "iso_639_1": "zh",
                            "width": 2000,
                            "height": 3000,
                            "vote_average": 8.6,
                            "vote_count": 15,
                        ],
                    ],
                    "backdrops": [
                        [
                            "file_path": "/jfjc_official_backdrop.jpg",
                            "iso_639_1": NSNull(),
                            "width": 3840,
                            "height": 2160,
                            "vote_average": 8.9,
                            "vote_count": 11,
                        ],
                    ],
                    "logos": [
                        [
                            "file_path": "/jfjc_clearlogo_zh.png",
                            "iso_639_1": "zh",
                            "width": 1200,
                            "height": 420,
                            "vote_average": 9.0,
                            "vote_count": 8,
                        ],
                        [
                            "file_path": "/jfjc_clearlogo_en.png",
                            "iso_639_1": "en",
                            "width": 1100,
                            "height": 380,
                            "vote_average": 7.5,
                            "vote_count": 3,
                        ],
                    ],
                ])
            }
            if urlStr.contains("/3/tv/258901") {
                return .json([
                    "id": 258901,
                    "name": "疾风劲草",
                    "original_name": "疾风劲草",
                    "first_air_date": "2026-04-12",
                    "overview": "一部围绕职场与悬疑博弈展开的当代都市剧。",
                    "vote_average": 8.2,
                    "poster_path": "/jfjc_official_poster.jpg",
                    "backdrop_path": "/jfjc_official_backdrop.jpg",
                    "number_of_episodes": 24,
                    "original_language": "zh",
                    "origin_country": ["CN"],
                ])
            }
            if urlStr.contains("movie.douban.com/j/subject_suggest") {
                return .json([
                    [
                        "id": "36991234",
                        "title": "疾风劲草",
                        "sub_title": "Against the Wind",
                        "year": "2026",
                        "type": "tv",
                        "img": "https://img9.douban.example/view/photo/s_ratio_poster/public/p2912345678.jpg",
                    ],
                ])
            }
            return V27MockHTTPResponse(statusCode: 404, headers: [:], body: Data())
        }

        let session = makeV27MockSession()
        defer { session.invalidateAndCancel() }
        let candidates = await EpisodeScraperService.fetchSeriesCandidates(
            title: "疾风劲草",
            year: "2026",
            tmdbApiKey: "v27_test_api_key",
            session: session
        )
        XCTAssertTrue(
            candidates.contains(where: { $0.source == "tmdb" && $0.title == "疾风劲草" }),
            "Manual scrape candidate search must include TMDB candidate for '疾风劲草'; got \(candidates.map { "\($0.source):\($0.title)" })"
        )
        XCTAssertTrue(
            candidates.contains(where: { $0.source == "douban" && $0.title == "疾风劲草" }),
            "Douban subject_suggest fallback must surface '疾风劲草' even when Rexxar search returns 404"
        )

        // Direct TMDB candidate hydration must fill official HD poster, UHD backdrop, and Simplified-Chinese ClearLogo
        let tmdbCand = try XCTUnwrap(candidates.first(where: { $0.source == "tmdb" }))
        let hydratedTmdb = await EpisodeScraperService.hydrateCandidate(
            tmdbCand,
            tmdbApiKey: "v27_test_api_key",
            session: session
        )
        XCTAssertTrue(hydratedTmdb.posterUrl.contains("jfjc_official_poster.jpg"), "Got posterUrl: \(hydratedTmdb.posterUrl)")
        XCTAssertTrue(hydratedTmdb.backdropUrl.contains("jfjc_official_backdrop.jpg"), "Got backdropUrl: \(hydratedTmdb.backdropUrl)")
        XCTAssertTrue(hydratedTmdb.logoUrl.contains("jfjc_clearlogo_zh.png"), "Must pick Simplified-Chinese ClearLogo; got \(hydratedTmdb.logoUrl)")
        XCTAssertEqual(hydratedTmdb.episodeCount, 24)

        // Douban candidate cross-hydration must ALSO pull TMDB ClearLogo + UHD backdrop so choosing Douban fixes artwork & logo too
        let doubanCand = try XCTUnwrap(candidates.first(where: { $0.source == "douban" }))
        let hydratedDouban = await EpisodeScraperService.hydrateCandidate(
            doubanCand,
            tmdbApiKey: "v27_test_api_key",
            session: session
        )
        XCTAssertFalse(hydratedDouban.posterUrl.isEmpty)
        XCTAssertTrue(hydratedDouban.backdropUrl.contains("jfjc_official_backdrop.jpg"), "Douban candidate must cross-hydrate TMDB UHD backdrop; got \(hydratedDouban.backdropUrl)")
        XCTAssertTrue(hydratedDouban.logoUrl.contains("jfjc_clearlogo_zh.png"), "Douban candidate must cross-hydrate Simplified-Chinese ClearLogo; got \(hydratedDouban.logoUrl)")
    }

    // MARK: - 6. Version 0.8.8 Propagation

    func test06_Version088PropagationAcrossClientHeadersAndUserAgents() {
        let bundled = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expectedClientVersion = bundled.isEmpty ? "0.8.8" : bundled
        XCTAssertEqual(ExternalMediaLibraryDispatcher.clientAppVersion, expectedClientVersion)
        let copilot = AiOAuthCoordinator.copilotHeaders()
        XCTAssertEqual(copilot["Editor-Version"], "MarcoMovie/0.8.8")
        XCTAssertEqual(copilot["Editor-Plugin-Version"], "MarcoMovie/0.8.8")
    }
}
