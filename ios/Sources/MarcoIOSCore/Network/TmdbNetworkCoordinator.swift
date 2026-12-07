// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import Foundation
import Network

/// Preferred TMDB image width buckets, including `.heroOriginal` (`original`) for true Retina iPad / UHD hero canvases.
public enum TmdbImageSize: String, Sendable {
    case card = "w500"
    case still = "w780"
    case hero = "w1280"
    case heroOriginal = "original"

    /// Automatically selects the optimal TMDB CDN image width bucket for the display stage's
    /// actual pixel dimensions and aspect bucket across regular iPhone, iPhone Duo, and iPad.
    public static func adaptive(
        stagePixelWidth: Double,
        stagePixelHeight: Double,
        aspectBucket: HeroArtworkAspectBucket
    ) -> TmdbImageSize {
        let w = (stagePixelWidth.isFinite && stagePixelWidth > 0) ? stagePixelWidth : 0
        let h = (stagePixelHeight.isFinite && stagePixelHeight > 0) ? stagePixelHeight : 0
        let targetWidth: Double
        switch aspectBucket {
        case .landscape:
            targetWidth = max(w, h * 1.45)
        case .nearSquare:
            targetWidth = max(w, h * 0.9)
        case .portrait:
            targetWidth = max(w, h * (2.0 / 3.0))
        }
        if targetWidth <= 0 {
            return aspectBucket == .landscape ? .heroOriginal : .hero
        }
        if targetWidth <= 520 {
            return .card
        }
        if targetWidth <= 820 {
            return .still
        }
        if targetWidth <= 1400 {
            return .hero
        }
        return .heroOriginal
    }
}

/// Official TMDB host kinds tracked with independent reachability circuit breakers.
public enum TmdbHostKind: String, Sendable {
    case api
    case image

    public var officialHost: String {
        switch self {
        case .api:
            return "api.themoviedb.org"
        case .image:
            return "image.tmdb.org"
        }
    }
}

/// Three-way Hero stage aspect bucket driving smart artwork matching, quality gating, and `P/S/L` cache isolation:
/// - `.portrait`:   `aspectRatio < 0.82`   (tall iPhone portrait, Duo Book Home left pane) -> cache key `"P"`
/// - `.nearSquare`: `0.82...1.22`          (Duo outer/inner portrait `0.90–0.99`, Duo Book detail `~1.08–1.10`) -> cache key `"S"`
/// - `.landscape`:  `aspectRatio > 1.22`   (iPad portrait/landscape Hero `1.46–2.06`, Tabletop `1.47–1.49`, Duo landscapes) -> cache key `"L"`
public enum HeroArtworkAspectBucket: String, CaseIterable, Hashable, Sendable {
    case portrait = "P"
    case nearSquare = "S"
    case landscape = "L"

    public static let portraitUpperBound: Double = 0.82
    public static let landscapeLowerBound: Double = 1.22

    /// Short canonical cache-key token (`"P"`, `"S"`, or `"L"`).
    public var cacheKeyToken: String { rawValue }

    /// Canonical fallback aspect ratio for each bucket when an exact stage ratio is unavailable.
    public var canonicalTargetAspectRatio: Double {
        switch self {
        case .portrait:
            return 2.0 / 3.0
        case .nearSquare:
            return 1.0
        case .landscape:
            return 16.0 / 9.0
        }
    }

    public static func classify(aspectRatio: Double) -> HeroArtworkAspectBucket {
        guard aspectRatio.isFinite, aspectRatio > 0.0 else {
            return .portrait
        }
        if aspectRatio < portraitUpperBound {
            return .portrait
        }
        if aspectRatio > landscapeLowerBound {
            return .landscape
        }
        return .nearSquare
    }

    /// Symmetric logarithmic aspect-fill crop loss `abs(log(imageAspect / targetAspect))`.
    /// Zero indicates an exact ratio match; smaller values produce less edge cropping under `.scaleAspectFill`.
    public static func logarithmicCropLoss(imageAspect: Double, targetAspect: Double) -> Double {
        guard imageAspect.isFinite, imageAspect > 0.0,
              targetAspect.isFinite, targetAspect > 0.0
        else {
            return Double.greatestFiniteMagnitude
        }
        return abs(log(imageAspect / targetAspect))
    }
}

/// Real Hero rendering stage aspect specification derived from actual `(stageWidth, stageHeight)`.
public struct HeroArtworkAspectSpec: Equatable, Hashable, Sendable {
    public let stageWidth: Double
    public let stageHeight: Double
    public let targetAspectRatio: Double
    public let bucket: HeroArtworkAspectBucket

    /// Compatibility boolean projection (`true` for `.portrait` or portrait-leaning `.nearSquare`, `false` for `.landscape`).
    public var preferPortrait: Bool {
        switch bucket {
        case .portrait:
            return true
        case .landscape:
            return false
        case .nearSquare:
            return targetAspectRatio <= 1.0
        }
    }

    public init(stageWidth: Double, stageHeight: Double) {
        let w = (stageWidth.isFinite && stageWidth > 0.0) ? stageWidth : 390.0
        let h = (stageHeight.isFinite && stageHeight > 0.0) ? stageHeight : 585.0
        let ratio = min(max(w / h, 0.25), 4.0)
        self.stageWidth = w
        self.stageHeight = h
        self.targetAspectRatio = ratio
        self.bucket = HeroArtworkAspectBucket.classify(aspectRatio: ratio)
    }

    public init(targetAspectRatio: Double) {
        let clamped = (targetAspectRatio.isFinite && targetAspectRatio > 0.0)
            ? min(max(targetAspectRatio, 0.25), 4.0)
            : (2.0 / 3.0)
        self.stageWidth = clamped
        self.stageHeight = 1.0
        self.targetAspectRatio = clamped
        self.bucket = HeroArtworkAspectBucket.classify(aspectRatio: clamped)
    }
}

/// Authoritative non-anime Hero poster channel priority tiers (strictly descending rank):
/// `tmdb (500)` > `doubanOfficial (400)` > `bilibili/tencent/iqiyi (300)` > `baiduBaike (200)` > `doubanStill (100)`.
public enum HeroPosterChannel: String, CaseIterable, Equatable, Hashable, Sendable {
    case tmdb
    case doubanOfficial
    case bilibili
    case tencent
    case iqiyi
    case baiduBaike
    case doubanStill

    public var priorityRank: Int {
        switch self {
        case .tmdb:
            return 500
        case .doubanOfficial:
            return 400
        case .bilibili, .tencent, .iqiyi:
            return 300
        case .baiduBaike:
            return 200
        case .doubanStill:
            return 100
        }
    }
}

/// Concurrent bounded-window priority selector for non-anime Hero posters (UIKit-free, iOS 14+ / macOS 13+):
/// - Launches all channel fetch closures concurrently in a single `TaskGroup`.
/// - Returns immediately with zero extra wait if `.tmdb` succeeds OR once no pending
///   channel has a higher `priorityRank` than the best valid candidate already received.
/// - Otherwise collects valid candidates during the `windowSeconds` (1.4s) priority window,
///   then cancels slower tasks and returns the highest-rank winner.
/// - If nothing arrives before the window expires, keeps awaiting until the first valid candidate
///   arrives (or all channels finish returning `nil`).
public struct HeroPosterSelectionWindow: Sendable {
    public static let defaultWindowSeconds: TimeInterval = 1.4

    public let windowSeconds: TimeInterval

    public init(windowSeconds: TimeInterval = Self.defaultWindowSeconds) {
        self.windowSeconds = windowSeconds.isFinite ? min(max(0.0, windowSeconds), 60.0) : 0.0
    }

    public func selectBest<T: Sendable>(
        channels: [(HeroPosterChannel, @Sendable () async -> T?)]
    ) async -> (channel: HeroPosterChannel, value: T)? {
        await Self.selectBest(windowSeconds: windowSeconds, channels: channels)
    }

    private enum SelectionEvent<Value: Sendable>: Sendable {
        case channel(index: Int, channel: HeroPosterChannel, value: Value?)
        case windowExpired
    }

    public static func selectBest<T: Sendable>(
        windowSeconds: TimeInterval = HeroPosterSelectionWindow.defaultWindowSeconds,
        channels: [(HeroPosterChannel, @Sendable () async -> T?)]
    ) async -> (channel: HeroPosterChannel, value: T)? {
        guard !channels.isEmpty, !Task.isCancelled else { return nil }
        let clampedWindow = windowSeconds.isFinite ? min(max(0.0, windowSeconds), 60.0) : 0.0

        return await withTaskGroup(of: SelectionEvent<T>.self) { group in
            for (index, entry) in channels.enumerated() {
                let channel = entry.0
                let fetcher = entry.1
                group.addTask {
                    let result = await fetcher()
                    return .channel(index: index, channel: channel, value: result)
                }
            }

            if clampedWindow > 0.0 {
                let windowNanos = UInt64(clampedWindow * 1_000_000_000)
                group.addTask {
                    try? await Task.sleep(nanoseconds: windowNanos)
                    return .windowExpired
                }
            }

            var pendingRanksByIndex: [Int: Int] = [:]
            pendingRanksByIndex.reserveCapacity(channels.count)
            for (index, entry) in channels.enumerated() {
                pendingRanksByIndex[index] = entry.0.priorityRank
            }

            var windowHasExpired = (clampedWindow <= 0.0)
            var best: (channel: HeroPosterChannel, value: T)?

            for await event in group {
                if Task.isCancelled {
                    group.cancelAll()
                    return nil
                }

                switch event {
                case .channel(let index, let channel, let value):
                    pendingRanksByIndex.removeValue(forKey: index)

                    if let valid = value {
                        if best == nil || channel.priorityRank > best!.channel.priorityRank {
                            best = (channel, valid)
                        }
                        if channel == .tmdb {
                            group.cancelAll()
                            return (channel, valid)
                        }
                    }

                    if let currentBest = best {
                        let highestRemainingRank = pendingRanksByIndex.values.max() ?? Int.min
                        if windowHasExpired || highestRemainingRank <= currentBest.channel.priorityRank {
                            group.cancelAll()
                            return currentBest
                        }
                    }

                    if pendingRanksByIndex.isEmpty {
                        group.cancelAll()
                        return best
                    }

                case .windowExpired:
                    windowHasExpired = true
                    if let currentBest = best {
                        group.cancelAll()
                        return currentBest
                    }
                    if pendingRanksByIndex.isEmpty {
                        group.cancelAll()
                        return nil
                    }
                }
            }

            group.cancelAll()
            return best
        }
    }
}

/// Structured TMDB multi-search candidate surfaced to manual scraping sheets and metadata hydration.
public struct TmdbSearchCandidate: Equatable, Sendable {
    public let id: Int
    public let mediaType: String
    public let title: String
    public let originalTitle: String
    public let year: String
    public let overview: String
    public let voteAverage: Double
    public let posterUrl: String
    public let backdropUrl: String
    public let originalLanguage: String
    public let originCountries: [String]
    public let genreIds: [Int]

    public init(
        id: Int,
        mediaType: String,
        title: String,
        originalTitle: String = "",
        year: String = "",
        overview: String = "",
        voteAverage: Double = 0,
        posterUrl: String = "",
        backdropUrl: String = "",
        originalLanguage: String = "",
        originCountries: [String] = [],
        genreIds: [Int] = []
    ) {
        self.id = id
        self.mediaType = mediaType
        self.title = title
        self.originalTitle = originalTitle
        self.year = year
        self.overview = overview
        self.voteAverage = voteAverage
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.originalLanguage = originalLanguage
        self.originCountries = originCountries
        self.genreIds = genreIds
    }
}

/// Structured TMDB detail metadata summary fetched by TMDB ID during manual scrape hydration.
public struct TmdbDetailSummary: Equatable, Sendable {
    public let id: Int
    public let mediaType: String
    public let title: String
    public let originalTitle: String
    public let year: String
    public let overview: String
    public let voteAverage: Double
    public let episodeCount: Int
    public let posterUrl: String
    public let backdropUrl: String
    public let originalLanguage: String
    public let originCountries: [String]

    public init(
        id: Int,
        mediaType: String,
        title: String,
        originalTitle: String = "",
        year: String = "",
        overview: String = "",
        voteAverage: Double = 0,
        episodeCount: Int = 0,
        posterUrl: String = "",
        backdropUrl: String = "",
        originalLanguage: String = "",
        originCountries: [String] = []
    ) {
        self.id = id
        self.mediaType = mediaType
        self.title = title
        self.originalTitle = originalTitle
        self.year = year
        self.overview = overview
        self.voteAverage = voteAverage
        self.episodeCount = episodeCount
        self.posterUrl = posterUrl
        self.backdropUrl = backdropUrl
        self.originalLanguage = originalLanguage
        self.originCountries = originCountries
    }
}

/// Result of one-tap TMDB API + Image CDN / reverse-proxy connectivity diagnostic in Settings.
public struct TmdbConnectivityReport: Equatable, Sendable {
    public let apiReachable: Bool
    public let apiAuthValid: Bool
    public let apiStatusCode: Int?
    public let apiLatencyMs: Int
    public let apiRouteLabel: String
    public let imageReachable: Bool
    public let imageStatusCode: Int?
    public let imageLatencyMs: Int
    public let imageRouteLabel: String
    public let isVpnOrProxyActive: Bool
    public let summaryText: String

    public init(
        apiReachable: Bool,
        apiAuthValid: Bool,
        apiStatusCode: Int?,
        apiLatencyMs: Int,
        apiRouteLabel: String,
        imageReachable: Bool,
        imageStatusCode: Int?,
        imageLatencyMs: Int,
        imageRouteLabel: String,
        isVpnOrProxyActive: Bool,
        summaryText: String
    ) {
        self.apiReachable = apiReachable
        self.apiAuthValid = apiAuthValid
        self.apiStatusCode = apiStatusCode
        self.apiLatencyMs = apiLatencyMs
        self.apiRouteLabel = apiRouteLabel
        self.imageReachable = imageReachable
        self.imageStatusCode = imageStatusCode
        self.imageLatencyMs = imageLatencyMs
        self.imageRouteLabel = imageRouteLabel
        self.isVpnOrProxyActive = isVpnOrProxyActive
        self.summaryText = summaryText
    }
}

/// Coordinates TMDB API and image requests with:
/// - Optional user-configured reverse-proxy mirrors (`tmdbApiMirror` / `tmdbImageMirror`)
/// - 4.5s direct probe timeout (3.2s keyless no-VPN) + 1.2s no-VPN smart hedge onto backup domains & DoH direct-IP
/// - Independent 3-strike reachability circuit breakers for `api.themoviedb.org` and `image.tmdb.org`
///   (30s cooldown when API key or custom mirror is configured; 120s keyless default; instant reset on any 2xx/4xx)
/// - Automatic circuit-breaker reset on network interface/status transitions via `NWPathMonitor`
public final class TmdbNetworkCoordinator: @unchecked Sendable {
    public static let shared = TmdbNetworkCoordinator()

    public static let coldStartProbeTimeoutSeconds: TimeInterval = 0.8
    public static let noVpnDirectProbeTimeoutSeconds: TimeInterval = 3.2
    public static let noVpnHedgeDelaySeconds: TimeInterval = 1.2
    public static let clearLogoHardTimeoutSeconds: TimeInterval = 1.6
    public static let clearLogoMetadataTimeoutSeconds: TimeInterval = 6.0
    public static let clearLogoImageDownloadTimeoutSeconds: TimeInterval = 6.0
    public static let directProbeTimeoutSeconds: TimeInterval = 4.5
    public static let customMirrorTimeoutSeconds: TimeInterval = 4.5
    public static let circuitBreakerDurationSeconds: TimeInterval = 120.0
    public static let configuredCircuitBreakerDurationSeconds: TimeInterval = 30.0
    public static let circuitBreakerFailureThreshold: Int = 3

    private static let dohFallbackTimeoutSeconds: TimeInterval = 4.5
    private static let recentApiSuccessWindowSeconds: TimeInterval = 300.0
    private static let sharedImagesCacheLimit = 64
    private static let sharedImagesCacheTtlSeconds: TimeInterval = 900.0
    public static let sharedIncludeImageLanguage = "zh,cn,tw,hk,null,en,ja,ko"
    private static let officialApiBaseUrl = "https://api.themoviedb.org"
    private static let officialApiBackupHost = "api.tmdb.org"
    private static let officialImageBaseUrl = "https://image.tmdb.org"
    private static let officialImageBackupHost = "media.themoviedb.org"
    private static let officialWebHost = "www.themoviedb.org"
    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private static let seasonSuffixRegexes: [NSRegularExpression] = [
        try! NSRegularExpression(
            pattern: #"[\s·\-_:：\(\[\（【]*第\s*[一二三四五六七八九十百千万零两0-9]+\s*[季部][\s\)\]\）】]*$"#,
            options: []
        ),
        try! NSRegularExpression(
            pattern: #"[\s·\-_:：\(\[\（【]*(?:Season|Part)\s*0?\d+[\s\)\]\）】]*$"#,
            options: [.caseInsensitive]
        ),
        try! NSRegularExpression(
            pattern: #"[\s·\-_:：\(\[\（【]*S0?[1-9]\d?[\s\)\]\）】]*$"#,
            options: [.caseInsensitive]
        ),
        try! NSRegularExpression(
            pattern: #"(?:[\s·\-_:：\(\[\（【]+|(?<=[\u4e00-\u9fff]))S0?\d+[\s\)\]\）】]*$"#,
            options: [.caseInsensitive]
        ),
    ]

    private static let webSearchLinkRegex = try! NSRegularExpression(
        pattern: #"href\s*=\s*["']/(movie|tv)/(\d+)(?:-[^"'?#]*)?(?:[?#][^"']*)?["']"#,
        options: [.caseInsensitive]
    )
    private static let webTitleHeadingRegex = try! NSRegularExpression(
        pattern: #"<h2[^>]*>(.*?)</h2>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let webOriginalTitleSpanRegex = try! NSRegularExpression(
        pattern: #"<span[^>]*class\s*=\s*["'][^"']*title[^"']*["'][^>]*>\s*\(([^)]+)\)\s*</span>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let webReleaseDateSpanRegex = try! NSRegularExpression(
        pattern: #"<span[^>]*class\s*=\s*["'][^"']*release_date[^"']*["'][^>]*>(.*?)</span>"#,
        options: [.caseInsensitive, .dotMatchesLineSeparators]
    )
    private static let webAttrTitleRegex = try! NSRegularExpression(
        pattern: #"\b(?:title|alt)\s*=\s*["']([^"']{1,120})["']"#,
        options: [.caseInsensitive]
    )
    private static let webImageFilePathRegex = try! NSRegularExpression(
        pattern: #"/t/p/(original|w\d+(?:_and_h\d+_[A-Za-z0-9_]+)?)/([A-Za-z0-9_\-]+\.(?:png|svg|jpg|jpeg|webp))"#,
        options: [.caseInsensitive]
    )
    private static let webCompositeSizeRegex = try! NSRegularExpression(
        pattern: #"^w(\d+)_and_h(\d+)(?:_[A-Za-z0-9_]+)?$"#,
        options: [.caseInsensitive]
    )
    private static let webJsonBackdropPathRegex = try! NSRegularExpression(
        pattern: #""backdrop_path"\s*:\s*"(\/?[A-Za-z0-9_\-]+\.(?:jpg|jpeg|png|webp))""#,
        options: [.caseInsensitive]
    )
    private static let webOgImageMetaRegex = try! NSRegularExpression(
        pattern: #"<meta[^>]+(?:property|name)\s*=\s*["']og:image["'][^>]+content\s*=\s*["']([^"']+)["']|<meta[^>]+content\s*=\s*["']([^"']+)["'][^>]+(?:property|name)\s*=\s*["']og:image["']"#,
        options: [.caseInsensitive]
    )
    private static let webDimensionRegex = try! NSRegularExpression(
        pattern: #"\b(\d{2,4})\s*[x×X]\s*(\d{2,4})\b"#,
        options: []
    )
    private static let webSelectedOptionRegex = try! NSRegularExpression(
        pattern: #"<option[^>]*value\s*=\s*["']([^"']*)["'][^>]*selected|<option[^>]*selected[^>]*value\s*=\s*["']([^"']*)["']"#,
        options: [.caseInsensitive]
    )
    private static let webDataLangAttrRegex = try! NSRegularExpression(
        pattern: #"data-(?:language|iso-639-1)\s*=\s*["']([^"']*)["']"#,
        options: [.caseInsensitive]
    )
    private static let webHtmlTagRegex = try! NSRegularExpression(
        pattern: #"<[^>]+>"#,
        options: []
    )
    private static let webIsoWordTokenRegex = try! NSRegularExpression(
        pattern: #"\b(zh-cn|zh-sg|zh-tw|zh-hk|zh|en-us|en-gb|en|ja|ko)\b"#,
        options: [.caseInsensitive]
    )

    private struct CachedImagesJsonEntry: Sendable {
        let data: Data
        let storedAt: Date
    }

    private final class CoalescedTaskEntry<Value: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var completed = false
        private var abandoned = false
        private var result: Value?
        private var activeCallers = 1
        private var waiters: [(id: UUID, continuation: CheckedContinuation<Value?, Never>)] = []
        private var cancelledWaiterIds: Set<UUID> = []
        private var task: Task<Void, Never>?

        func tryJoin() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard !abandoned else { return false }
            activeCallers += 1
            return true
        }

        func start(_ work: @escaping @Sendable () async -> Value?) {
            let launched = Task<Void, Never> { [weak self] in
                let value = await work()
                self?.finish(with: value)
            }
            lock.lock()
            if completed || abandoned {
                lock.unlock()
                launched.cancel()
            } else {
                task = launched
                lock.unlock()
            }
        }

        func finish(with value: Value?) {
            lock.lock()
            guard !completed else {
                lock.unlock()
                return
            }
            completed = true
            result = value
            let pending = waiters
            waiters.removeAll()
            activeCallers = max(0, activeCallers - pending.count)
            task = nil
            lock.unlock()
            for waiter in pending {
                waiter.continuation.resume(returning: value)
            }
        }

        func cancelAll() {
            lock.lock()
            abandoned = true
            let activeTask = task
            task = nil
            let wasCompleted = completed
            completed = true
            let pending = waiters
            waiters.removeAll()
            activeCallers = 0
            lock.unlock()
            activeTask?.cancel()
            if !wasCompleted {
                for waiter in pending {
                    waiter.continuation.resume(returning: nil)
                }
            }
        }

        func wait() async -> Value? {
            let waiterId = UUID()
            return await withTaskCancellationHandler {
                await withCheckedContinuation { (cont: CheckedContinuation<Value?, Never>) in
                    lock.lock()
                    if completed {
                        let val = result
                        activeCallers = max(0, activeCallers - 1)
                        lock.unlock()
                        cont.resume(returning: val)
                        return
                    }
                    if cancelledWaiterIds.remove(waiterId) != nil || Task.isCancelled {
                        activeCallers = max(0, activeCallers - 1)
                        var taskToCancel: Task<Void, Never>?
                        if activeCallers == 0 {
                            abandoned = true
                            taskToCancel = task
                            task = nil
                        }
                        lock.unlock()
                        taskToCancel?.cancel()
                        cont.resume(returning: nil)
                        return
                    }
                    waiters.append((waiterId, cont))
                    lock.unlock()
                }
            } onCancel: {
                self.cancelWaiter(id: waiterId)
            }
        }

        private func cancelWaiter(id: UUID) {
            lock.lock()
            if let idx = waiters.firstIndex(where: { $0.id == id }) {
                let removed = waiters.remove(at: idx)
                activeCallers = max(0, activeCallers - 1)
                var taskToCancel: Task<Void, Never>?
                if activeCallers == 0 && !completed {
                    abandoned = true
                    taskToCancel = task
                    task = nil
                }
                lock.unlock()
                removed.continuation.resume(returning: nil)
                taskToCancel?.cancel()
                return
            }
            if !completed {
                cancelledWaiterIds.insert(id)
            }
            lock.unlock()
        }
    }

    private let lock = NSLock()
    private var apiCircuitOpenUntil: Date?
    private var imageCircuitOpenUntil: Date?
    private var apiConsecutiveFailures: Int = 0
    private var imageConsecutiveFailures: Int = 0
    private var _failureEventCount: UInt64 = 0
    private var lastApiSuccessAt: Date?
    private var _overrideApiMirror: String?
    private var _overrideImageMirror: String?
    private var _supportsReadOnlyFallback: Bool = true
    private var imagesJsonCache: [String: CachedImagesJsonEntry] = [:]
    private var imagesJsonCacheOrder: [String] = []
    private var inFlightImagesTasks: [String: CoalescedTaskEntry<Data>] = [:]

    private let dohResolver: DohResolver
    private let allowDohFallbackWithCustomProtocol: Bool
    private let enablePathMonitor: Bool
    private let networkCoordinator: NetworkPathTransitionCoordinator
    private var networkTransitionToken: UUID?
    private var pathMonitor: NWPathMonitor?
    private var pathMonitorStarted = false
    private var lastPathFingerprint: String?
    private let pathMonitorQueue = DispatchQueue(
        label: "com.pilipala.marcomovie.tmdb.pathmonitor",
        qos: .utility
    )

    public init(
        dohResolver: DohResolver = .shared,
        enablePathMonitor: Bool = true,
        allowDohFallbackWithCustomProtocol: Bool = false,
        networkCoordinator: NetworkPathTransitionCoordinator = .shared
    ) {
        self.dohResolver = dohResolver
        self.enablePathMonitor = enablePathMonitor
        self.allowDohFallbackWithCustomProtocol = allowDohFallbackWithCustomProtocol
        self.networkCoordinator = networkCoordinator
        self.networkTransitionToken = networkCoordinator.registerTransitionHandler { [weak self] _ in
            self?.resetCircuitBreakers()
        }
    }

    deinit {
        if let token = networkTransitionToken {
            networkCoordinator.unregisterTransitionHandler(token)
        }
        lock.lock()
        let monitor = pathMonitor
        pathMonitor = nil
        let imageEntries = Array(inFlightImagesTasks.values)
        inFlightImagesTasks.removeAll()
        lock.unlock()
        monitor?.cancel()
        for entry in imageEntries {
            entry.cancelAll()
        }
    }

    // MARK: - Runtime / Testing Mirror Overrides

    public var overrideApiMirror: String? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _overrideApiMirror
        }
        set {
            let entriesToCancel: [CoalescedTaskEntry<Data>]
            lock.lock()
            _overrideApiMirror = newValue
            imagesJsonCache.removeAll()
            imagesJsonCacheOrder.removeAll()
            entriesToCancel = Array(inFlightImagesTasks.values)
            inFlightImagesTasks.removeAll()
            lock.unlock()
            for entry in entriesToCancel {
                entry.cancelAll()
            }
        }
    }

    public var overrideImageMirror: String? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _overrideImageMirror
        }
        set {
            let entriesToCancel: [CoalescedTaskEntry<Data>]
            lock.lock()
            _overrideImageMirror = newValue
            imagesJsonCache.removeAll()
            imagesJsonCacheOrder.removeAll()
            entriesToCancel = Array(inFlightImagesTasks.values)
            inFlightImagesTasks.removeAll()
            lock.unlock()
            for entry in entriesToCancel {
                entry.cancelAll()
            }
        }
    }

    public func setMirrorOverrides(apiMirror: String? = nil, imageMirror: String? = nil) {
        let entriesToCancel: [CoalescedTaskEntry<Data>]
        lock.lock()
        _overrideApiMirror = apiMirror
        _overrideImageMirror = imageMirror
        imagesJsonCache.removeAll()
        imagesJsonCacheOrder.removeAll()
        entriesToCancel = Array(inFlightImagesTasks.values)
        inFlightImagesTasks.removeAll()
        lock.unlock()
        for entry in entriesToCancel {
            entry.cancelAll()
        }
    }

    public func clearMirrorOverrides() {
        let entriesToCancel: [CoalescedTaskEntry<Data>]
        lock.lock()
        _overrideApiMirror = nil
        _overrideImageMirror = nil
        imagesJsonCache.removeAll()
        imagesJsonCacheOrder.removeAll()
        entriesToCancel = Array(inFlightImagesTasks.values)
        inFlightImagesTasks.removeAll()
        lock.unlock()
        for entry in entriesToCancel {
            entry.cancelAll()
        }
    }

    /// Enables the built-in read-only `www.themoviedb.org` public web fallback channel when no
    /// `tmdbApiKey` is configured (and no custom API mirror returned data). Defaults to `true`;
    /// can be disabled for deterministic unit testing.
    public var supportsReadOnlyFallback: Bool {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _supportsReadOnlyFallback
        }
        set {
            lock.lock()
            _supportsReadOnlyFallback = newValue
            lock.unlock()
        }
    }

    /// Returns `true` when `apiKey` is a TMDB v4 Read Access Token (length >= 64) that must be
    /// sent via `Authorization: Bearer <token>` instead of a v3 `api_key=` query parameter.
    public static func isV4BearerToken(_ apiKey: String) -> Bool {
        apiKey.trimmingCharacters(in: .whitespacesAndNewlines).count >= 64
    }

    // MARK: - Mirror & URL Resolution

    public func effectiveApiBaseUrl(storage: IOSStorageManager = .shared) -> String {
        let raw: String
        lock.lock()
        if let override = _overrideApiMirror {
            raw = override
            lock.unlock()
        } else {
            lock.unlock()
            raw = storage.tmdbApiMirror()
        }
        let normalized = Self.normalizeMirrorBaseUrl(raw, officialBase: Self.officialApiBaseUrl)
        return normalized.isEmpty ? Self.officialApiBaseUrl : normalized
    }

    public func effectiveImageBaseUrl(storage: IOSStorageManager = .shared) -> String {
        let raw: String
        lock.lock()
        if let override = _overrideImageMirror {
            raw = override
            lock.unlock()
        } else {
            lock.unlock()
            raw = storage.tmdbImageMirror()
        }
        let normalized = Self.normalizeMirrorBaseUrl(raw, officialBase: Self.officialImageBaseUrl)
        return normalized.isEmpty ? Self.officialImageBaseUrl : normalized
    }

    public func hasCustomApiMirror(storage: IOSStorageManager = .shared) -> Bool {
        effectiveApiBaseUrl(storage: storage).lowercased() != Self.officialApiBaseUrl
    }

    public func hasCustomImageMirror(storage: IOSStorageManager = .shared) -> Bool {
        effectiveImageBaseUrl(storage: storage).lowercased() != Self.officialImageBaseUrl
    }

    /// Rewrites any `image.tmdb.org/t/p/<size>/...` (including `/original/`) to
    /// `/t/p/<preferredSize>/...` and swaps the origin to the configured `tmdbImageMirror` if present.
    /// Non-TMDB URLs are returned unchanged.
    public func normalizeTmdbImageUrl(
        _ rawUrl: String,
        preferredSize: TmdbImageSize,
        storage: IOSStorageManager = .shared
    ) -> String {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }

        let candidate = trimmed.hasPrefix("//") ? "https:\(trimmed)" : trimmed
        guard let comps = URLComponents(string: candidate),
              let host = comps.host?.lowercased(),
              !host.isEmpty
        else {
            return trimmed
        }

        let imageBase = effectiveImageBaseUrl(storage: storage)
        let mirrorHost = URLComponents(string: imageBase)?.host?.lowercased() ?? ""
        let isOfficialTmdbImageHost = (host == TmdbHostKind.image.officialHost)
            || (host == Self.officialImageBackupHost && comps.path.contains("/t/p/"))
            || (host == Self.officialWebHost && comps.path.contains("/t/p/"))
        let isConfiguredMirrorHost = !mirrorHost.isEmpty
            && mirrorHost != TmdbHostKind.image.officialHost
            && host == mirrorHost
            && comps.path.contains("/t/p/")

        guard isOfficialTmdbImageHost || isConfiguredMirrorHost else {
            return trimmed
        }

        let path = comps.path
        let querySuffix: String
        if let encodedQuery = comps.percentEncodedQuery, !encodedQuery.isEmpty {
            querySuffix = "?\(encodedQuery)"
        } else {
            querySuffix = ""
        }

        if let tpRange = path.range(of: "/t/p/") {
            let afterTp = path[tpRange.upperBound...]
            if let slashIdx = afterTp.firstIndex(of: "/") {
                let filePart = afterTp[afterTp.index(after: slashIdx)...]
                if !filePart.isEmpty {
                    return "\(imageBase)/t/p/\(preferredSize.rawValue)/\(filePart)\(querySuffix)"
                }
            }
        }

        let normalizedPath = path.hasPrefix("/") ? path : "/\(path)"
        return "\(imageBase)\(normalizedPath)\(querySuffix)"
    }

    /// Rewrites an `api.themoviedb.org` URL onto the configured custom `tmdbApiMirror` when set.
    public func rewriteApiUrl(_ rawUrl: String, storage: IOSStorageManager = .shared) -> URL? {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard let comps = URLComponents(string: trimmed),
              let host = comps.host?.lowercased()
        else {
            return URL(string: trimmed)
        }

        guard host == TmdbHostKind.api.officialHost, hasCustomApiMirror(storage: storage) else {
            return URL(string: trimmed)
        }

        let base = effectiveApiBaseUrl(storage: storage)
        let encodedPath = comps.percentEncodedPath
        let normalizedPath = encodedPath.isEmpty
            ? ""
            : (encodedPath.hasPrefix("/") ? encodedPath : "/\(encodedPath)")
        let querySuffix: String
        if let encodedQuery = comps.percentEncodedQuery, !encodedQuery.isEmpty {
            querySuffix = "?\(encodedQuery)"
        } else {
            querySuffix = ""
        }
        return URL(string: "\(base)\(normalizedPath)\(querySuffix)")
    }

    // MARK: - Circuit Breaker State

    /// Monotonic counter incremented on every TMDB transport/timeout failure (including custom mirror
    /// transport failures), allowing callers such as `StylizedTitleLogoService` to distinguish
    /// transient timeouts from genuine empty results even before the 3-strike breaker trips.
    public var failureEventCount: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return _failureEventCount
    }

    public func consecutiveFailureCount(for host: TmdbHostKind) -> Int {
        lock.lock()
        defer { lock.unlock() }
        switch host {
        case .api:
            return apiConsecutiveFailures
        case .image:
            return imageConsecutiveFailures
        }
    }

    /// Returns shortened `30.0s` cooldown when a TMDB API key or custom API/image mirror is configured,
    /// preserving `120.0s` (`circuitBreakerDurationSeconds`) for keyless direct environments.
    public func effectiveCircuitBreakerDuration(
        storage: IOSStorageManager = .shared,
        hasConfiguredApiKey: Bool? = nil
    ) -> TimeInterval {
        let hasKey = hasConfiguredApiKey ?? !storage.tmdbApiKey().isEmpty
        if hasKey || hasCustomApiMirror(storage: storage) || hasCustomImageMirror(storage: storage) {
            return Self.configuredCircuitBreakerDurationSeconds
        }
        return Self.circuitBreakerDurationSeconds
    }

    /// Returns `4.5s` when VPN/proxy is active, a TMDB API key is configured, or (when requested)
    /// `.api` succeeded recently; otherwise returns `3.2s` (`noVpnDirectProbeTimeoutSeconds`).
    public func effectiveDirectProbeTimeoutSeconds(
        hasConfiguredApiKey: Bool = false,
        includeRecentApiSuccess: Bool = false,
        storage: IOSStorageManager = .shared,
        now: Date = Date()
    ) -> TimeInterval {
        if networkCoordinator.isVpnOrProxyActive
            || hasConfiguredApiKey
            || !storage.tmdbApiKey().isEmpty
            || (includeRecentApiSuccess && hasRecentApiSuccess(now: now))
        {
            return Self.directProbeTimeoutSeconds
        }
        return Self.noVpnDirectProbeTimeoutSeconds
    }

    public func isCircuitOpen(for host: TmdbHostKind, now: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        switch host {
        case .api:
            guard let until = apiCircuitOpenUntil else { return false }
            if now < until { return true }
            apiCircuitOpenUntil = nil
            apiConsecutiveFailures = 0
            return false
        case .image:
            guard let until = imageCircuitOpenUntil else { return false }
            if now < until { return true }
            imageCircuitOpenUntil = nil
            imageConsecutiveFailures = 0
            return false
        }
    }

    public func canAttemptDirect(host: TmdbHostKind, now: Date = Date()) -> Bool {
        !isCircuitOpen(for: host, now: now)
    }

    public func canAttemptApi(storage: IOSStorageManager = .shared, now: Date = Date()) -> Bool {
        hasCustomApiMirror(storage: storage) || canAttemptDirect(host: .api, now: now)
    }

    public func isImageLikelyReachable(storage: IOSStorageManager = .shared, now: Date = Date()) -> Bool {
        hasCustomImageMirror(storage: storage) || canAttemptDirect(host: .image, now: now)
    }

    public func hasRecentApiSuccess(now: Date = Date()) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard let ts = lastApiSuccessAt else { return false }
        let elapsed = now.timeIntervalSince(ts)
        return elapsed >= 0 && elapsed <= Self.recentApiSuccessWindowSeconds
    }

    /// Returns `true` when overseas TMDB / Wikimedia endpoints are confirmed or likely reachable
    /// for ClearLogo lookups (active VPN/proxy, recent TMDB API success, or custom TMDB API mirror)
    /// and the `.api` circuit breaker is not currently open.
    public func isOverseasReachableForClearLogo(
        storage: IOSStorageManager? = nil,
        now: Date = Date()
    ) -> Bool {
        guard !isCircuitOpen(for: .api, now: now) else {
            return false
        }
        let resolvedStorage = storage ?? .shared
        if hasCustomApiMirror(storage: resolvedStorage) {
            return true
        }
        return networkCoordinator.isVpnOrProxyActive || hasRecentApiSuccess(now: now)
    }

    private static func isReachableHttpClientStatus(_ statusCode: Int) -> Bool {
        (400..<500).contains(statusCode)
    }

    private static func urlHasNonEmptyApiKey(_ url: URL) -> Bool {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return false
        }
        return items.contains { item in
            item.name.caseInsensitiveCompare("api_key") == .orderedSame
                && !(item.value?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        }
    }

    private func noteTransportFailureEvent() {
        lock.lock()
        _failureEventCount &+= 1
        lock.unlock()
    }

    private struct ApiFallbackOutcome: Sendable {
        let data: Data?
        let sawReachableClientStatus: Bool
    }

    private struct ImageFallbackOutcome: @unchecked Sendable {
        let response: (Data, URLResponse)?
        let sawReachableClientStatus: Bool
    }

    public func recordFailure(
        for host: TmdbHostKind,
        now: Date = Date(),
        storage: IOSStorageManager = .shared,
        hasConfiguredApiKey: Bool? = nil
    ) {
        // Compute cooldown BEFORE acquiring `lock` so `hasCustomApiMirror`/`hasCustomImageMirror`
        // cannot re-enter this non-recursive `NSLock`.
        let cooldown = effectiveCircuitBreakerDuration(
            storage: storage,
            hasConfiguredApiKey: hasConfiguredApiKey
        )
        lock.lock()
        _failureEventCount &+= 1
        switch host {
        case .api:
            if let until = apiCircuitOpenUntil, now >= until {
                apiCircuitOpenUntil = nil
                apiConsecutiveFailures = 0
            }
            apiConsecutiveFailures += 1
            if apiConsecutiveFailures >= Self.circuitBreakerFailureThreshold {
                apiCircuitOpenUntil = now.addingTimeInterval(cooldown)
            }
        case .image:
            if let until = imageCircuitOpenUntil, now >= until {
                imageCircuitOpenUntil = nil
                imageConsecutiveFailures = 0
            }
            imageConsecutiveFailures += 1
            if imageConsecutiveFailures >= Self.circuitBreakerFailureThreshold {
                imageCircuitOpenUntil = now.addingTimeInterval(cooldown)
            }
        }
        lock.unlock()
        ensurePathMonitorStarted()
    }

    public func recordSuccess(for host: TmdbHostKind) {
        let now = Date()
        lock.lock()
        switch host {
        case .api:
            apiConsecutiveFailures = 0
            apiCircuitOpenUntil = nil
            lastApiSuccessAt = now
        case .image:
            imageConsecutiveFailures = 0
            imageCircuitOpenUntil = nil
        }
        lock.unlock()
    }

    /// Resets consecutive failure count and any open circuit breaker upon receiving ANY HTTP 4xx
    /// client response from the host (proving network reachability without altering `lastApiSuccessAt`).
    public func recordReachableHttpResponse(for host: TmdbHostKind) {
        lock.lock()
        switch host {
        case .api:
            apiConsecutiveFailures = 0
            apiCircuitOpenUntil = nil
        case .image:
            imageConsecutiveFailures = 0
            imageCircuitOpenUntil = nil
        }
        lock.unlock()
    }

    public func resetCircuitBreakers() {
        let imageEntriesToCancel: [CoalescedTaskEntry<Data>]
        lock.lock()
        apiCircuitOpenUntil = nil
        imageCircuitOpenUntil = nil
        apiConsecutiveFailures = 0
        imageConsecutiveFailures = 0
        lastApiSuccessAt = nil
        imagesJsonCache.removeAll()
        imagesJsonCacheOrder.removeAll()
        imageEntriesToCancel = Array(inFlightImagesTasks.values)
        inFlightImagesTasks.removeAll()
        lock.unlock()
        for entry in imageEntriesToCancel {
            entry.cancelAll()
        }
    }

    /// Invalidates cached TMDB `/images` JSON payloads and cancels matching in-flight requests.
    /// Pass an empty `titles` array to clear all cached TMDB `/images` entries.
    public func invalidateSharedImagesCache(titles: [String] = []) {
        let normalizedTargets: Set<String> = Set(
            titles.flatMap { raw -> [String] in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return [] }
                var variants: [String] = [trimmed]
                let cleaned = EpisodeScraperService.cleanSeriesTitle(trimmed)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !cleaned.isEmpty {
                    variants.append(cleaned)
                }
                if let stripped = Self.stripSeasonSuffix(from: cleaned.isEmpty ? trimmed : cleaned) {
                    variants.append(stripped)
                }
                return variants.compactMap { v in
                    let norm = CuratedDiscoveryService.normalizeMatchKey(v)
                    let key = norm.isEmpty ? v.lowercased() : norm
                    return key.isEmpty ? nil : key
                }
            }
        )

        var entriesToCancel: [CoalescedTaskEntry<Data>] = []
        lock.lock()
        if normalizedTargets.isEmpty {
            imagesJsonCache.removeAll()
            imagesJsonCacheOrder.removeAll()
            entriesToCancel = Array(inFlightImagesTasks.values)
            inFlightImagesTasks.removeAll()
        } else {
            let matchingCacheKeys = imagesJsonCache.keys.filter { key in
                normalizedTargets.contains { target in
                    key.contains("|\(target)|")
                }
            }
            for key in matchingCacheKeys {
                imagesJsonCache.removeValue(forKey: key)
            }
            if !matchingCacheKeys.isEmpty {
                let removedSet = Set(matchingCacheKeys)
                imagesJsonCacheOrder.removeAll { removedSet.contains($0) }
            }
            let matchingInFlightKeys = inFlightImagesTasks.keys.filter { key in
                normalizedTargets.contains { target in
                    key.contains("|\(target)|")
                }
            }
            for key in matchingInFlightKeys {
                if let entry = inFlightImagesTasks.removeValue(forKey: key) {
                    entriesToCancel.append(entry)
                }
            }
        }
        lock.unlock()
        for entry in entriesToCancel {
            entry.cancelAll()
        }
    }

    // MARK: - Coordinated API & Image Fetches

    private enum ApiRaceEvent: Sendable {
        case primarySuccess(Data)
        case primaryClientStatus
        case primaryServerError
        case primaryEmpty
        case primaryTransportFailure(eligible: Bool)
        case hedgeTriggered
        case secondary(ApiFallbackOutcome)
    }

    private enum ImageRaceEvent: @unchecked Sendable {
        case primarySuccess(Data, URLResponse)
        case primaryClientStatus
        case primaryServerError
        case primaryEmpty
        case primaryTransportFailure(eligible: Bool)
        case hedgeTriggered
        case secondary(ImageFallbackOutcome)
    }

    /// Fetches TMDB API JSON payload with custom mirror routing (graceful fallback on 5xx/transport error),
    /// 4.5s direct fetch (3.2s keyless no-VPN), 1.2s no-VPN smart hedge onto `api.tmdb.org` + DoH direct-IP
    /// before counting toward the 3-strike `.api` circuit breaker, and 0ms short-circuit when open.
    public func fetchApiData(
        urlString: String,
        session: URLSession,
        storage: IOSStorageManager = .shared,
        overrideTimeoutSeconds: TimeInterval? = nil
    ) async -> Data? {
        await fetchApiData(
            urlString: urlString,
            bearerToken: nil,
            session: session,
            storage: storage,
            overrideTimeoutSeconds: overrideTimeoutSeconds
        )
    }

    /// Fetches TMDB API JSON payload with optional v4 `Authorization: Bearer <token>` header,
    /// custom mirror routing (with graceful fallback to official + backup + DoH when mirror fails),
    /// 4.5s direct fetch (3.2s keyless no-VPN), and 1.2s no-VPN smart hedge onto `api.tmdb.org` + DoH.
    public func fetchApiData(
        urlString: String,
        bearerToken: String?,
        session: URLSession,
        storage: IOSStorageManager = .shared,
        overrideTimeoutSeconds: TimeInterval? = nil
    ) async -> Data? {
        if Task.isCancelled { return nil }

        var effectiveOverride = overrideTimeoutSeconds.map { max(0.1, $0) }
        let trimmedBearer = bearerToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let customMirror = hasCustomApiMirror(storage: storage)
        if customMirror {
            guard let mirrorUrl = rewriteApiUrl(urlString, storage: storage) else {
                return nil
            }
            let mirrorTimeout = effectiveOverride ?? Self.customMirrorTimeoutSeconds
            let mirrorStart = CFAbsoluteTimeGetCurrent()
            var req = URLRequest(
                url: mirrorUrl,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: mirrorTimeout
            )
            req.httpMethod = "GET"
            req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if !trimmedBearer.isEmpty {
                req.setValue("Bearer \(trimmedBearer)", forHTTPHeaderField: "Authorization")
            }

            var shouldFallbackFromMirror = false
            do {
                let (data, resp) = try await Self.performTimedRequest(
                    req,
                    session: session,
                    timeoutSeconds: mirrorTimeout
                )
                if let http = resp as? HTTPURLResponse {
                    if (200...299).contains(http.statusCode) {
                        return data
                    }
                    if Self.isReachableHttpClientStatus(http.statusCode) {
                        return nil
                    }
                    if (500...599).contains(http.statusCode) {
                        noteTransportFailureEvent()
                        shouldFallbackFromMirror = true
                    } else {
                        return nil
                    }
                } else {
                    return nil
                }
            } catch is CancellationError {
                return nil
            } catch {
                if !Task.isCancelled {
                    noteTransportFailureEvent()
                    shouldFallbackFromMirror = true
                } else {
                    return nil
                }
            }

            guard shouldFallbackFromMirror,
                  !Task.isCancelled,
                  canAttemptDirect(host: .api),
                  let directCandidate = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
                  (!trimmedBearer.isEmpty || Self.urlHasNonEmptyApiKey(directCandidate))
            else {
                return nil
            }
            if let cap = effectiveOverride {
                let remaining = cap - (CFAbsoluteTimeGetCurrent() - mirrorStart)
                guard remaining >= 0.25 else { return nil }
                effectiveOverride = remaining
            }
        }

        guard canAttemptDirect(host: .api) else {
            return nil
        }
        ensurePathMonitorStarted()

        guard let directUrl = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let vpnActive = networkCoordinator.isVpnOrProxyActive
        let hasApiKey = !trimmedBearer.isEmpty
            || Self.urlHasNonEmptyApiKey(directUrl)
            || !storage.tmdbApiKey().isEmpty
        let baseProbeTimeout = effectiveDirectProbeTimeoutSeconds(
            hasConfiguredApiKey: hasApiKey,
            includeRecentApiSuccess: false,
            storage: storage
        )
        let probeTimeout = effectiveOverride.map { min(baseProbeTimeout, $0) } ?? baseProbeTimeout
        let directStart = CFAbsoluteTimeGetCurrent()
        var req = URLRequest(
            url: directUrl,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: probeTimeout
        )
        req.httpMethod = "GET"
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if !trimmedBearer.isEmpty {
            req.setValue("Bearer \(trimmedBearer)", forHTTPHeaderField: "Authorization")
        }

        let directHost = directUrl.host?.lowercased() ?? ""
        let canUseDohBase = shouldAttemptDohFallback(for: session)
        let shouldHedgeNoVpn = !vpnActive
            && canUseDohBase
            && directHost == TmdbHostKind.api.officialHost
            && probeTimeout > (Self.noVpnHedgeDelaySeconds + 0.3)

        let directRequest = req
        let bearerForBackup = trimmedBearer
        let useElevatedTimeout = vpnActive || hasApiKey
        let allowDohCustom = allowDohFallbackWithCustomProtocol

        enum FinalApiResolution {
            case success(Data)
            case reachableClient
            case serverError
            case empty
            case transportFailed
        }

        let finalResolution: FinalApiResolution = await withTaskGroup(of: ApiRaceEvent.self) { group in
            group.addTask {
                do {
                    let (data, resp) = try await Self.performTimedRequest(
                        directRequest,
                        session: session,
                        timeoutSeconds: probeTimeout
                    )
                    if let http = resp as? HTTPURLResponse {
                        if (200...299).contains(http.statusCode) {
                            return .primarySuccess(data)
                        }
                        if Self.isReachableHttpClientStatus(http.statusCode) {
                            return .primaryClientStatus
                        }
                        if (500...599).contains(http.statusCode) {
                            return .primaryServerError
                        }
                    }
                    return .primaryEmpty
                } catch is CancellationError {
                    return .primaryEmpty
                } catch {
                    let eligible = Self.isFallbackEligibleError(error) || allowDohCustom
                    return .primaryTransportFailure(eligible: eligible)
                }
            }

            if shouldHedgeNoVpn {
                let hedgeDelayNs = UInt64(Self.noVpnHedgeDelaySeconds * 1_000_000_000)
                group.addTask {
                    try? await Task.sleep(nanoseconds: hedgeDelayNs)
                    return .hedgeTriggered
                }
            }

            var secondaryStarted = false
            var primaryFinished = false
            var primaryFailedTransport = false
            var pendingSecondaryTasks = 0
            var sawClientStatus = false

            while let event = await group.next() {
                switch event {
                case .primarySuccess(let data):
                    group.cancelAll()
                    return .success(data)
                case .primaryClientStatus:
                    group.cancelAll()
                    return .reachableClient
                case .primaryServerError:
                    group.cancelAll()
                    return .serverError
                case .primaryEmpty:
                    group.cancelAll()
                    return .empty
                case .primaryTransportFailure(let eligible):
                    primaryFinished = true
                    primaryFailedTransport = true
                    if eligible && !secondaryStarted {
                        let added = self.enqueueApiSecondaryFallback(
                            into: &group,
                            directRequest: directRequest,
                            directUrl: directUrl,
                            directHost: directHost,
                            directStart: directStart,
                            effectiveOverride: effectiveOverride,
                            canUseDohBase: canUseDohBase,
                            useElevatedTimeout: useElevatedTimeout,
                            bearerForBackup: bearerForBackup,
                            session: session
                        )
                        if added > 0 {
                            secondaryStarted = true
                            pendingSecondaryTasks += added
                        }
                    }
                    if pendingSecondaryTasks == 0 {
                        group.cancelAll()
                        return sawClientStatus ? .reachableClient : .transportFailed
                    }
                case .hedgeTriggered:
                    if !primaryFinished && !secondaryStarted {
                        let added = self.enqueueApiSecondaryFallback(
                            into: &group,
                            directRequest: directRequest,
                            directUrl: directUrl,
                            directHost: directHost,
                            directStart: directStart,
                            effectiveOverride: effectiveOverride,
                            canUseDohBase: canUseDohBase,
                            useElevatedTimeout: useElevatedTimeout,
                            bearerForBackup: bearerForBackup,
                            session: session
                        )
                        if added > 0 {
                            secondaryStarted = true
                            pendingSecondaryTasks += added
                        }
                    }
                case .secondary(let outcome):
                    pendingSecondaryTasks = max(0, pendingSecondaryTasks - 1)
                    if let validData = outcome.data {
                        group.cancelAll()
                        return .success(validData)
                    }
                    if outcome.sawReachableClientStatus {
                        sawClientStatus = true
                    }
                    if primaryFinished && pendingSecondaryTasks == 0 {
                        group.cancelAll()
                        return sawClientStatus ? .reachableClient : (primaryFailedTransport ? .transportFailed : .empty)
                    }
                }
            }

            return sawClientStatus ? .reachableClient : (primaryFailedTransport ? .transportFailed : .empty)
        }

        switch finalResolution {
        case .success(let data):
            recordSuccess(for: .api)
            return data
        case .reachableClient:
            recordReachableHttpResponse(for: .api)
            return nil
        case .serverError:
            noteTransportFailureEvent()
            return nil
        case .empty:
            return nil
        case .transportFailed:
            if !Task.isCancelled {
                recordFailure(for: .api, storage: storage, hasConfiguredApiKey: hasApiKey)
            }
            return nil
        }
    }

    private func enqueueApiSecondaryFallback(
        into group: inout TaskGroup<ApiRaceEvent>,
        directRequest: URLRequest,
        directUrl: URL,
        directHost: String,
        directStart: CFAbsoluteTime,
        effectiveOverride: TimeInterval?,
        canUseDohBase: Bool,
        useElevatedTimeout: Bool,
        bearerForBackup: String,
        session: URLSession
    ) -> Int {
        let elapsed = CFAbsoluteTimeGetCurrent() - directStart
        let remainingOverrideBudget = effectiveOverride.map { $0 - elapsed }
        let hasOverrideBudget = remainingOverrideBudget.map { $0 >= 0.2 } ?? true
        guard hasOverrideBudget else { return 0 }

        let canUseDoh = canUseDohBase
        let canTryBackupApi = (directHost == TmdbHostKind.api.officialHost)
        let backupUrl: URL? = canTryBackupApi ? Self.makeBackupApiUrl(from: directUrl) : nil
        guard canUseDoh || backupUrl != nil else { return 0 }

        let baseBackupTimeout = useElevatedTimeout
            ? Self.directProbeTimeoutSeconds
            : Self.noVpnDirectProbeTimeoutSeconds
        let baseDohTimeout = useElevatedTimeout
            ? Self.dohFallbackTimeoutSeconds
            : Self.noVpnDirectProbeTimeoutSeconds
        let backupTimeout = remainingOverrideBudget.map { max(0.2, min(baseBackupTimeout, $0)) }
            ?? baseBackupTimeout
        let dohTimeout = remainingOverrideBudget.map { max(0.2, min(baseDohTimeout, $0)) }
            ?? baseDohTimeout

        var addedCount = 0
        if canUseDoh && !directHost.isEmpty {
            addedCount += 1
            group.addTask { [self] in
                guard let (fallbackData, fallbackHttp) = await self.fetchViaDohFallback(
                    request: directRequest,
                    host: directHost,
                    connectTimeoutSeconds: dohTimeout
                ) else {
                    return .secondary(ApiFallbackOutcome(data: nil, sawReachableClientStatus: false))
                }
                if (200...299).contains(fallbackHttp.statusCode) {
                    return .secondary(ApiFallbackOutcome(data: fallbackData, sawReachableClientStatus: false))
                }
                return .secondary(ApiFallbackOutcome(
                    data: nil,
                    sawReachableClientStatus: Self.isReachableHttpClientStatus(fallbackHttp.statusCode)
                ))
            }
        }

        if let backupUrl = backupUrl {
            addedCount += 1
            group.addTask { [self] in
                var backupReq = URLRequest(
                    url: backupUrl,
                    cachePolicy: .reloadIgnoringLocalCacheData,
                    timeoutInterval: backupTimeout
                )
                backupReq.httpMethod = "GET"
                backupReq.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
                backupReq.setValue("application/json", forHTTPHeaderField: "Accept")
                if !bearerForBackup.isEmpty {
                    backupReq.setValue("Bearer \(bearerForBackup)", forHTTPHeaderField: "Authorization")
                }

                do {
                    let (backupData, backupResp) = try await Self.performTimedRequest(
                        backupReq,
                        session: session,
                        timeoutSeconds: backupTimeout
                    )
                    if let http = backupResp as? HTTPURLResponse {
                        if (200...299).contains(http.statusCode) {
                            return .secondary(ApiFallbackOutcome(data: backupData, sawReachableClientStatus: false))
                        }
                        return .secondary(ApiFallbackOutcome(
                            data: nil,
                            sawReachableClientStatus: Self.isReachableHttpClientStatus(http.statusCode)
                        ))
                    }
                    return .secondary(ApiFallbackOutcome(data: nil, sawReachableClientStatus: false))
                } catch is CancellationError {
                    return .secondary(ApiFallbackOutcome(data: nil, sawReachableClientStatus: false))
                } catch {
                    guard !Task.isCancelled, canUseDoh else {
                        return .secondary(ApiFallbackOutcome(data: nil, sawReachableClientStatus: false))
                    }
                    guard let (dohBackupData, dohBackupHttp) = await self.fetchViaDohFallback(
                        request: backupReq,
                        host: Self.officialApiBackupHost,
                        connectTimeoutSeconds: dohTimeout
                    ) else {
                        return .secondary(ApiFallbackOutcome(data: nil, sawReachableClientStatus: false))
                    }
                    if (200...299).contains(dohBackupHttp.statusCode) {
                        return .secondary(ApiFallbackOutcome(data: dohBackupData, sawReachableClientStatus: false))
                    }
                    return .secondary(ApiFallbackOutcome(
                        data: nil,
                        sawReachableClientStatus: Self.isReachableHttpClientStatus(dohBackupHttp.statusCode)
                    ))
                }
            }
        }
        return addedCount
    }

    /// Rewrites a custom TMDB image mirror URL back to the official `https://image.tmdb.org/t/p/<size>/...`
    /// origin so dead/5xx custom mirrors can gracefully fall back to official CDN + `media.themoviedb.org` + DoH.
    private static func makeOfficialImageFallbackUrl(from mirrorUrl: URL, preferredSize: TmdbImageSize) -> URL? {
        let path = mirrorUrl.path
        guard let tpRange = path.range(of: "/t/p/") else { return nil }
        let afterTp = path[tpRange.upperBound...]
        guard let slashIdx = afterTp.firstIndex(of: "/") else { return nil }
        let filePart = afterTp[afterTp.index(after: slashIdx)...]
        guard !filePart.isEmpty else { return nil }
        let querySuffix: String
        if let q = mirrorUrl.query, !q.isEmpty {
            querySuffix = "?\(q)"
        } else {
            querySuffix = ""
        }
        return URL(string: "\(officialImageBaseUrl)/t/p/\(preferredSize.rawValue)/\(filePart)\(querySuffix)")
    }

    /// Fetches a TMDB image after normalizing it to `preferredSize` and swapping to any configured
    /// custom image mirror (with graceful fallback to official CDN + `media.themoviedb.org` + DoH
    /// if the custom mirror returns HTTP 5xx or fails transport). On no-VPN real networks, hedges
    /// `media.themoviedb.org` + DoH after `1.2s` so DNS poisoning never burns the full probe timeout.
    public func fetchImageData(
        rawUrl: String,
        preferredSize: TmdbImageSize,
        session: URLSession,
        storage: IOSStorageManager = .shared,
        overrideTimeoutSeconds: TimeInterval? = nil,
        hasConfiguredApiKey: Bool? = nil
    ) async -> (Data, URLResponse)? {
        if Task.isCancelled { return nil }

        var effectiveOverride = overrideTimeoutSeconds.map { max(0.1, $0) }
        let normalized = normalizeTmdbImageUrl(rawUrl, preferredSize: preferredSize, storage: storage)
        guard var url = URL(string: normalized),
              let host = url.host?.lowercased(),
              !host.isEmpty
        else {
            return nil
        }

        let customMirror = hasCustomImageMirror(storage: storage)
        let mirrorBase = effectiveImageBaseUrl(storage: storage).lowercased()
        let isUsingCustomMirror = customMirror && normalized.lowercased().hasPrefix(mirrorBase)
        var isOfficialImageHost = host == TmdbHostKind.image.officialHost

        if isUsingCustomMirror {
            let mirrorTimeout = effectiveOverride ?? Self.customMirrorTimeoutSeconds
            let mirrorStart = CFAbsoluteTimeGetCurrent()
            var req = URLRequest(
                url: url,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: mirrorTimeout
            )
            req.httpMethod = "GET"
            req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")

            var shouldFallbackFromMirror = false
            do {
                let (data, resp) = try await Self.performTimedRequest(
                    req,
                    session: session,
                    timeoutSeconds: mirrorTimeout
                )
                if let http = resp as? HTTPURLResponse {
                    if (200...299).contains(http.statusCode), !data.isEmpty {
                        return (data, resp)
                    }
                    if Self.isReachableHttpClientStatus(http.statusCode) {
                        return nil
                    }
                    if (500...599).contains(http.statusCode) {
                        noteTransportFailureEvent()
                        shouldFallbackFromMirror = true
                    } else {
                        return nil
                    }
                } else {
                    return nil
                }
            } catch is CancellationError {
                return nil
            } catch {
                if !Task.isCancelled {
                    noteTransportFailureEvent()
                    shouldFallbackFromMirror = true
                } else {
                    return nil
                }
            }

            guard shouldFallbackFromMirror,
                  !Task.isCancelled,
                  canAttemptDirect(host: .image),
                  let officialFallbackUrl = Self.makeOfficialImageFallbackUrl(from: url, preferredSize: preferredSize)
            else {
                return nil
            }
            if let cap = effectiveOverride {
                let remaining = cap - (CFAbsoluteTimeGetCurrent() - mirrorStart)
                guard remaining >= 0.25 else { return nil }
                effectiveOverride = remaining
            }
            url = officialFallbackUrl
            isOfficialImageHost = true
        }

        if isOfficialImageHost {
            guard canAttemptDirect(host: .image) else {
                return nil
            }
            ensurePathMonitorStarted()

            let vpnActive = networkCoordinator.isVpnOrProxyActive
            let recentApiSuccess = hasRecentApiSuccess()
            let resolvedHasApiKey = hasConfiguredApiKey ?? !storage.tmdbApiKey().isEmpty
            let baseProbeTimeout: TimeInterval = (vpnActive || resolvedHasApiKey || recentApiSuccess)
                ? Self.directProbeTimeoutSeconds
                : Self.noVpnDirectProbeTimeoutSeconds
            let probeTimeout = effectiveOverride.map { min(baseProbeTimeout, $0) } ?? baseProbeTimeout
            let directStart = CFAbsoluteTimeGetCurrent()
            var req = URLRequest(
                url: url,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: probeTimeout
            )
            req.httpMethod = "GET"
            req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")

            let canUseDohBase = shouldAttemptDohFallback(for: session)
            let shouldHedgeNoVpn = !vpnActive
                && canUseDohBase
                && probeTimeout > (Self.noVpnHedgeDelaySeconds + 0.3)

            let directRequest = req
            let officialUrl = url
            let useElevatedTimeout = vpnActive || recentApiSuccess || resolvedHasApiKey
            let allowDohCustom = allowDohFallbackWithCustomProtocol

            enum FinalImageResolution {
                case success(Data, URLResponse)
                case reachableClient
                case serverError
                case empty
                case transportFailed
            }

            let finalResolution: FinalImageResolution = await withTaskGroup(of: ImageRaceEvent.self) { group in
                group.addTask {
                    do {
                        let (data, resp) = try await Self.performTimedRequest(
                            directRequest,
                            session: session,
                            timeoutSeconds: probeTimeout
                        )
                        if let http = resp as? HTTPURLResponse {
                            if (200...299).contains(http.statusCode), !data.isEmpty {
                                return .primarySuccess(data, resp)
                            }
                            if Self.isReachableHttpClientStatus(http.statusCode) {
                                return .primaryClientStatus
                            }
                            if (500...599).contains(http.statusCode) {
                                return .primaryServerError
                            }
                        }
                        return .primaryEmpty
                    } catch is CancellationError {
                        return .primaryEmpty
                    } catch {
                        let eligible = Self.isFallbackEligibleError(error) || allowDohCustom
                        return .primaryTransportFailure(eligible: eligible)
                    }
                }

                if shouldHedgeNoVpn {
                    let hedgeDelayNs = UInt64(Self.noVpnHedgeDelaySeconds * 1_000_000_000)
                    group.addTask {
                        try? await Task.sleep(nanoseconds: hedgeDelayNs)
                        return .hedgeTriggered
                    }
                }

                var secondaryStarted = false
                var primaryFinished = false
                var primaryFailedTransport = false
                var pendingSecondaryTasks = 0
                var sawClientStatus = false

                while let event = await group.next() {
                    switch event {
                    case .primarySuccess(let data, let resp):
                        group.cancelAll()
                        return .success(data, resp)
                    case .primaryClientStatus:
                        group.cancelAll()
                        return .reachableClient
                    case .primaryServerError:
                        group.cancelAll()
                        return .serverError
                    case .primaryEmpty:
                        group.cancelAll()
                        return .empty
                    case .primaryTransportFailure(let eligible):
                        primaryFinished = true
                        primaryFailedTransport = true
                        if eligible && !secondaryStarted {
                            let added = self.enqueueImageSecondaryFallback(
                                into: &group,
                                directRequest: directRequest,
                                officialUrl: officialUrl,
                                directStart: directStart,
                                effectiveOverride: effectiveOverride,
                                canUseDohBase: canUseDohBase,
                                useElevatedTimeout: useElevatedTimeout,
                                session: session
                            )
                            if added > 0 {
                                secondaryStarted = true
                                pendingSecondaryTasks += added
                            }
                        }
                        if pendingSecondaryTasks == 0 {
                            group.cancelAll()
                            return sawClientStatus ? .reachableClient : .transportFailed
                        }
                    case .hedgeTriggered:
                        if !primaryFinished && !secondaryStarted {
                            let added = self.enqueueImageSecondaryFallback(
                                into: &group,
                                directRequest: directRequest,
                                officialUrl: officialUrl,
                                directStart: directStart,
                                effectiveOverride: effectiveOverride,
                                canUseDohBase: canUseDohBase,
                                useElevatedTimeout: useElevatedTimeout,
                                session: session
                            )
                            if added > 0 {
                                secondaryStarted = true
                                pendingSecondaryTasks += added
                            }
                        }
                    case .secondary(let outcome):
                        pendingSecondaryTasks = max(0, pendingSecondaryTasks - 1)
                        if let valid = outcome.response {
                            group.cancelAll()
                            return .success(valid.0, valid.1)
                        }
                        if outcome.sawReachableClientStatus {
                            sawClientStatus = true
                        }
                        if primaryFinished && pendingSecondaryTasks == 0 {
                            group.cancelAll()
                            return sawClientStatus ? .reachableClient : (primaryFailedTransport ? .transportFailed : .empty)
                        }
                    }
                }

                return sawClientStatus ? .reachableClient : (primaryFailedTransport ? .transportFailed : .empty)
            }

            switch finalResolution {
            case .success(let data, let resp):
                recordSuccess(for: .image)
                return (data, resp)
            case .reachableClient:
                recordReachableHttpResponse(for: .image)
                return nil
            case .serverError:
                noteTransportFailureEvent()
                return nil
            case .empty:
                return nil
            case .transportFailed:
                if !Task.isCancelled {
                    recordFailure(for: .image, storage: storage, hasConfiguredApiKey: resolvedHasApiKey)
                }
                return nil
            }
        }

        // Non-TMDB image URL fallback
        let nonTmdbTimeout = effectiveOverride.map { min(6.0, $0) } ?? 6.0
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: nonTmdbTimeout)
        req.httpMethod = "GET"
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")
        do {
            let (data, resp) = try await Self.performTimedRequest(req, session: session, timeoutSeconds: nonTmdbTimeout)
            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode), !data.isEmpty {
                return (data, resp)
            }
        } catch {
            return nil
        }
        return nil
    }

    private func enqueueImageSecondaryFallback(
        into group: inout TaskGroup<ImageRaceEvent>,
        directRequest: URLRequest,
        officialUrl: URL,
        directStart: CFAbsoluteTime,
        effectiveOverride: TimeInterval?,
        canUseDohBase: Bool,
        useElevatedTimeout: Bool,
        session: URLSession
    ) -> Int {
        let elapsed = CFAbsoluteTimeGetCurrent() - directStart
        let remainingOverrideBudget = effectiveOverride.map { $0 - elapsed }
        let hasOverrideBudget = remainingOverrideBudget.map { $0 >= 0.2 } ?? true
        guard hasOverrideBudget else { return 0 }

        let canUseDoh = canUseDohBase
        let backupImageUrl = Self.makeBackupImageUrl(from: officialUrl)
        guard canUseDoh || backupImageUrl != nil else { return 0 }

        let baseBackupTimeout: TimeInterval = useElevatedTimeout
            ? Self.directProbeTimeoutSeconds
            : Self.noVpnDirectProbeTimeoutSeconds
        let baseDohTimeout: TimeInterval = useElevatedTimeout
            ? Self.dohFallbackTimeoutSeconds
            : Self.noVpnDirectProbeTimeoutSeconds
        let backupTimeout: TimeInterval = remainingOverrideBudget.map { max(0.2, min(baseBackupTimeout, $0)) }
            ?? baseBackupTimeout
        let dohTimeout: TimeInterval = remainingOverrideBudget.map { max(0.2, min(baseDohTimeout, $0)) }
            ?? baseDohTimeout

        var addedCount = 0
        if canUseDoh {
            addedCount += 1
            group.addTask { [self] in
                guard let (fallbackData, fallbackHttp) = await self.fetchViaDohFallback(
                    request: directRequest,
                    host: TmdbHostKind.image.officialHost,
                    connectTimeoutSeconds: dohTimeout
                ) else {
                    return .secondary(ImageFallbackOutcome(response: nil, sawReachableClientStatus: false))
                }
                if (200...299).contains(fallbackHttp.statusCode), !fallbackData.isEmpty {
                    return .secondary(ImageFallbackOutcome(
                        response: (fallbackData, fallbackHttp as URLResponse),
                        sawReachableClientStatus: false
                    ))
                }
                return .secondary(ImageFallbackOutcome(
                    response: nil,
                    sawReachableClientStatus: Self.isReachableHttpClientStatus(fallbackHttp.statusCode)
                ))
            }
        }

        if let backupImageUrl = backupImageUrl {
            addedCount += 1
            group.addTask { [self] in
                var backupReq = URLRequest(
                    url: backupImageUrl,
                    cachePolicy: .reloadIgnoringLocalCacheData,
                    timeoutInterval: backupTimeout
                )
                backupReq.httpMethod = "GET"
                backupReq.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
                backupReq.setValue("image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")

                do {
                    let (backupData, backupResp) = try await Self.performTimedRequest(
                        backupReq,
                        session: session,
                        timeoutSeconds: backupTimeout
                    )
                    if let http = backupResp as? HTTPURLResponse {
                        if (200...299).contains(http.statusCode), !backupData.isEmpty {
                            return .secondary(ImageFallbackOutcome(
                                response: (backupData, backupResp),
                                sawReachableClientStatus: false
                            ))
                        }
                        return .secondary(ImageFallbackOutcome(
                            response: nil,
                            sawReachableClientStatus: Self.isReachableHttpClientStatus(http.statusCode)
                        ))
                    }
                    return .secondary(ImageFallbackOutcome(response: nil, sawReachableClientStatus: false))
                } catch is CancellationError {
                    return .secondary(ImageFallbackOutcome(response: nil, sawReachableClientStatus: false))
                } catch {
                    guard !Task.isCancelled, canUseDoh else {
                        return .secondary(ImageFallbackOutcome(response: nil, sawReachableClientStatus: false))
                    }
                    guard let (dohData, dohHttp) = await self.fetchViaDohFallback(
                        request: backupReq,
                        host: Self.officialImageBackupHost,
                        connectTimeoutSeconds: dohTimeout
                    ) else {
                        return .secondary(ImageFallbackOutcome(response: nil, sawReachableClientStatus: false))
                    }
                    if (200...299).contains(dohHttp.statusCode), !dohData.isEmpty {
                        return .secondary(ImageFallbackOutcome(
                            response: (dohData, dohHttp as URLResponse),
                            sawReachableClientStatus: false
                        ))
                    }
                    return .secondary(ImageFallbackOutcome(
                        response: nil,
                        sawReachableClientStatus: Self.isReachableHttpClientStatus(dohHttp.statusCode)
                    ))
                }
            }
        }
        return addedCount
    }

    // MARK: - Manual Scrape Multi-Search, Direct ID Hydration & Connectivity Diagnostic

    /// Searches TMDB (`movie` / `tv`) for manual scrape candidate picking, supporting API Key / Bearer token,
    /// keyless custom API reverse-proxy mirror, and built-in read-only `www.themoviedb.org` fallback.
    public func searchMultiCandidates(
        query: String,
        year: String? = nil,
        apiKey: String = "",
        session: URLSession,
        storage: IOSStorageManager = .shared,
        limit: Int = 8,
        overrideTimeoutSeconds: TimeInterval? = 6.0
    ) async -> [TmdbSearchCandidate] {
        if Task.isCancelled { return [] }
        let cleaned = EpisodeScraperService.cleanSeriesTitle(query)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveQuery = cleaned.isEmpty ? query.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
        guard !effectiveQuery.isEmpty else { return [] }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = trimmedKey.isEmpty ? storage.tmdbApiKey().trimmingCharacters(in: .whitespacesAndNewlines) : trimmedKey
        let customMirror = hasCustomApiMirror(storage: storage)

        if !effectiveKey.isEmpty || customMirror {
            if var comps = URLComponents(string: "\(Self.officialApiBaseUrl)/3/search/multi") {
                let bearerToken: String? = Self.isV4BearerToken(effectiveKey) ? effectiveKey : nil
                var queryItems: [URLQueryItem] = []
                if !effectiveKey.isEmpty && bearerToken == nil {
                    queryItems.append(URLQueryItem(name: "api_key", value: effectiveKey))
                }
                queryItems.append(contentsOf: [
                    URLQueryItem(name: "query", value: effectiveQuery),
                    URLQueryItem(name: "language", value: "zh-CN"),
                    URLQueryItem(name: "include_adult", value: "false"),
                ])
                comps.queryItems = queryItems
                if let urlString = comps.url?.absoluteString,
                   let data = await fetchApiData(
                       urlString: urlString,
                       bearerToken: bearerToken,
                       session: session,
                       storage: storage,
                       overrideTimeoutSeconds: overrideTimeoutSeconds
                   ),
                   !Task.isCancelled
                {
                    let parsed = parseSearchMultiCandidates(
                        from: data,
                        query: effectiveQuery,
                        year: year,
                        storage: storage,
                        limit: max(1, limit)
                    )
                    if !parsed.isEmpty {
                        return parsed
                    }
                }
            }
        }

        // Keyless or empty-mirror fallback: read-only www.themoviedb.org/search
        guard supportsReadOnlyFallback,
              canAttemptDirect(host: .api),
              !Task.isCancelled,
              let searchUrl = Self.makeOfficialWebUrl(
                  path: "/search",
                  queryItems: [URLQueryItem(name: "query", value: effectiveQuery)]
              ),
              let html = await fetchReadOnlyWebHtml(
                  url: searchUrl,
                  session: session,
                  overrideTimeoutSeconds: overrideTimeoutSeconds
              ),
              !Task.isCancelled
        else {
            return []
        }
        return parseReadOnlyTmdbSearchCandidates(
            from: html,
            query: effectiveQuery,
            year: year,
            storage: storage,
            limit: max(1, limit)
        )
    }

    /// Fetches `/3/{mediaType}/{tmdbId}/images` (or read-only web `/images/{logos,posters,backdrops}` when keyless)
    /// directly by TMDB ID for high-precision manual scrape hydration.
    public func fetchImagesJsonByTmdbId(
        mediaType: String,
        tmdbId: Int,
        originalLanguage: String? = nil,
        apiKey: String = "",
        session: URLSession,
        storage: IOSStorageManager = .shared,
        overrideTimeoutSeconds: TimeInterval? = 6.0
    ) async -> [String: Any]? {
        let normalizedType = mediaType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (normalizedType == "movie" || normalizedType == "tv"),
              tmdbId > 0,
              !Task.isCancelled
        else {
            return nil
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = trimmedKey.isEmpty ? storage.tmdbApiKey().trimmingCharacters(in: .whitespacesAndNewlines) : trimmedKey
        let customMirror = hasCustomApiMirror(storage: storage)

        if !effectiveKey.isEmpty || customMirror {
            if var comps = URLComponents(string: "\(Self.officialApiBaseUrl)/3/\(normalizedType)/\(tmdbId)/images") {
                let bearerToken: String? = Self.isV4BearerToken(effectiveKey) ? effectiveKey : nil
                var queryItems: [URLQueryItem] = []
                if !effectiveKey.isEmpty && bearerToken == nil {
                    queryItems.append(URLQueryItem(name: "api_key", value: effectiveKey))
                }
                let effectiveLang = Self.effectiveIncludeImageLanguage(
                    base: Self.sharedIncludeImageLanguage,
                    originalLanguage: originalLanguage
                )
                queryItems.append(URLQueryItem(name: "include_image_language", value: effectiveLang))
                comps.queryItems = queryItems
                if let urlString = comps.url?.absoluteString,
                   let data = await fetchApiData(
                       urlString: urlString,
                       bearerToken: bearerToken,
                       session: session,
                       storage: storage,
                       overrideTimeoutSeconds: overrideTimeoutSeconds
                   ),
                   !Task.isCancelled,
                   let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
                {
                    return root
                }
            }
        }

        guard supportsReadOnlyFallback, canAttemptDirect(host: .api), !Task.isCancelled else {
            return nil
        }
        let logosUrl = Self.makeOfficialWebUrl(path: "/\(normalizedType)/\(tmdbId)/images/logos")
        let postersUrl = Self.makeOfficialWebUrl(path: "/\(normalizedType)/\(tmdbId)/images/posters")
        let backdropsUrl = Self.makeOfficialWebUrl(path: "/\(normalizedType)/\(tmdbId)/images/backdrops")

        let (logosHtml, postersHtml, backdropsHtml): (String?, String?, String?) = await withTaskGroup(
            of: (String, String?).self
        ) { group in
            if let lUrl = logosUrl {
                group.addTask { [self] in
                    ("logos", await self.fetchReadOnlyWebHtml(url: lUrl, session: session, overrideTimeoutSeconds: overrideTimeoutSeconds))
                }
            }
            if let pUrl = postersUrl {
                group.addTask { [self] in
                    ("posters", await self.fetchReadOnlyWebHtml(url: pUrl, session: session, overrideTimeoutSeconds: overrideTimeoutSeconds))
                }
            }
            if let bUrl = backdropsUrl {
                group.addTask { [self] in
                    ("backdrops", await self.fetchReadOnlyWebHtml(url: bUrl, session: session, overrideTimeoutSeconds: overrideTimeoutSeconds))
                }
            }
            var lRes: String?
            var pRes: String?
            var bRes: String?
            for await (kind, html) in group {
                if kind == "logos" { lRes = html }
                if kind == "posters" { pRes = html }
                if kind == "backdrops" { bRes = html }
            }
            return (lRes, pRes, bRes)
        }

        let logos = logosHtml.map { Self.parseReadOnlyTmdbImagesPage(html: $0, kind: "logos") } ?? []
        let posters = postersHtml.map { Self.parseReadOnlyTmdbImagesPage(html: $0, kind: "posters") } ?? []
        let backdrops = backdropsHtml.map { Self.parseReadOnlyTmdbImagesPage(html: $0, kind: "backdrops") } ?? []
        guard !logos.isEmpty || !posters.isEmpty || !backdrops.isEmpty else {
            return nil
        }
        return [
            "id": tmdbId,
            "logos": logos,
            "posters": posters,
            "backdrops": backdrops,
            "_marco_media_type": normalizedType,
        ]
    }

    /// Fetches `/3/{mediaType}/{tmdbId}?language=zh-CN` summary metadata (synopsis, rating, episode count,
    /// official `poster_path` & `backdrop_path`, `original_title`) for manual scrape hydration.
    public func fetchDetailSummaryByTmdbId(
        mediaType: String,
        tmdbId: Int,
        apiKey: String = "",
        session: URLSession,
        storage: IOSStorageManager = .shared,
        overrideTimeoutSeconds: TimeInterval? = 5.0
    ) async -> TmdbDetailSummary? {
        let normalizedType = mediaType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard (normalizedType == "movie" || normalizedType == "tv"),
              tmdbId > 0,
              !Task.isCancelled
        else {
            return nil
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = trimmedKey.isEmpty ? storage.tmdbApiKey().trimmingCharacters(in: .whitespacesAndNewlines) : trimmedKey
        let customMirror = hasCustomApiMirror(storage: storage)
        guard !effectiveKey.isEmpty || customMirror else {
            return nil
        }

        guard var comps = URLComponents(string: "\(Self.officialApiBaseUrl)/3/\(normalizedType)/\(tmdbId)") else {
            return nil
        }
        let bearerToken: String? = Self.isV4BearerToken(effectiveKey) ? effectiveKey : nil
        var queryItems: [URLQueryItem] = []
        if !effectiveKey.isEmpty && bearerToken == nil {
            queryItems.append(URLQueryItem(name: "api_key", value: effectiveKey))
        }
        queryItems.append(URLQueryItem(name: "language", value: "zh-CN"))
        comps.queryItems = queryItems
        guard let urlString = comps.url?.absoluteString,
              let data = await fetchApiData(
                  urlString: urlString,
                  bearerToken: bearerToken,
                  session: session,
                  storage: storage,
                  overrideTimeoutSeconds: overrideTimeoutSeconds
              ),
              !Task.isCancelled,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return nil
        }

        let title = ((root["title"] as? String) ?? (root["name"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let originalTitle = ((root["original_title"] as? String) ?? (root["original_name"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDate = (root["release_date"] as? String) ?? (root["first_air_date"] as? String)
        let year = Self.extractFourDigitYear(rawDate).map(String.init) ?? ""
        let overview = ((root["overview"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let voteAverage = (root["vote_average"] as? NSNumber)?.doubleValue ?? 0.0
        let episodeCount = max(0, (root["number_of_episodes"] as? NSNumber)?.intValue ?? 0)
        let originalLanguage = ((root["original_language"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let originCountries = ((root["origin_country"] as? [String]) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty }

        let posterUrl: String = {
            let raw = ((root["poster_path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return "" }
            let path = raw.hasPrefix("/") ? raw : "/\(raw)"
            return normalizeTmdbImageUrl("\(Self.officialImageBaseUrl)/t/p/w1280\(path)", preferredSize: .hero, storage: storage)
        }()
        let backdropUrl: String = {
            let raw = ((root["backdrop_path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return "" }
            let path = raw.hasPrefix("/") ? raw : "/\(raw)"
            return normalizeTmdbImageUrl("\(Self.officialImageBaseUrl)/t/p/original\(path)", preferredSize: .heroOriginal, storage: storage)
        }()

        return TmdbDetailSummary(
            id: tmdbId,
            mediaType: normalizedType,
            title: title.isEmpty ? originalTitle : title,
            originalTitle: originalTitle,
            year: year,
            overview: overview,
            voteAverage: voteAverage,
            episodeCount: episodeCount,
            posterUrl: posterUrl,
            backdropUrl: backdropUrl,
            originalLanguage: originalLanguage,
            originCountries: originCountries
        )
    }

    /// Runs a live connectivity diagnostic against the active TMDB API route and Image CDN / reverse proxy.
    public func testConnectivity(
        apiKey: String = "",
        session: URLSession,
        storage: IOSStorageManager = .shared
    ) async -> TmdbConnectivityReport {
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveKey = trimmedKey.isEmpty ? storage.tmdbApiKey().trimmingCharacters(in: .whitespacesAndNewlines) : trimmedKey
        let hasCustomApi = hasCustomApiMirror(storage: storage)
        let hasCustomImg = hasCustomImageMirror(storage: storage)
        let apiBase = effectiveApiBaseUrl(storage: storage)
        let imgBase = effectiveImageBaseUrl(storage: storage)
        let vpnActive = networkCoordinator.isVpnOrProxyActive

        let apiRouteLabel = hasCustomApi
            ? "自定义 API 镜像 (\(apiBase))"
            : (effectiveKey.isEmpty ? "官方网页只读通道 (www.themoviedb.org + DoH)" : "官方 API (api.themoviedb.org / api.tmdb.org + DoH)")
        let imageRouteLabel = hasCustomImg
            ? "自定义图片镜像 (\(imgBase))"
            : "官方图床 (image.tmdb.org / media.themoviedb.org + DoH)"

        // Probe API
        let apiStart = CFAbsoluteTimeGetCurrent()
        var apiReachable = false
        var apiAuthValid = false
        var apiStatusCode: Int?
        var discoveredImagePath: String?

        if !effectiveKey.isEmpty || hasCustomApi {
            let bearerToken: String? = Self.isV4BearerToken(effectiveKey) ? effectiveKey : nil
            var comps = URLComponents(string: "\(Self.officialApiBaseUrl)/3/configuration")
            if !effectiveKey.isEmpty && bearerToken == nil {
                comps?.queryItems = [URLQueryItem(name: "api_key", value: effectiveKey)]
            }
            if let probeUrlString = comps?.url?.absoluteString {
                if let directProbeTarget = hasCustomApi ? rewriteApiUrl(probeUrlString, storage: storage) : URL(string: probeUrlString) {
                    var req = URLRequest(url: directProbeTarget, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
                    req.httpMethod = "GET"
                    req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
                    req.setValue("application/json", forHTTPHeaderField: "Accept")
                    if let bearer = bearerToken {
                        req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization")
                    }
                    if let (data, resp) = try? await Self.performTimedRequest(req, session: session, timeoutSeconds: 4.5),
                       let http = resp as? HTTPURLResponse
                    {
                        apiStatusCode = http.statusCode
                        if (200...299).contains(http.statusCode), !data.isEmpty {
                            apiReachable = true
                            apiAuthValid = true
                        } else if http.statusCode == 401 || http.statusCode == 403 {
                            apiReachable = true
                            apiAuthValid = false
                        } else if (400..<500).contains(http.statusCode) {
                            apiReachable = true
                            apiAuthValid = true
                        }
                    }
                }
                if !apiReachable {
                    if let recovered = await fetchApiData(
                        urlString: probeUrlString,
                        bearerToken: bearerToken,
                        session: session,
                        storage: storage,
                        overrideTimeoutSeconds: 5.0
                    ), !recovered.isEmpty {
                        apiReachable = true
                        apiAuthValid = true
                        apiStatusCode = 200
                    }
                }
            }
        } else if let webUrl = Self.makeOfficialWebUrl(path: "/search", queryItems: [URLQueryItem(name: "query", value: "Inception")]) {
            if let html = await fetchReadOnlyWebHtml(url: webUrl, session: session, overrideTimeoutSeconds: 5.0),
               !html.isEmpty
            {
                apiReachable = true
                apiAuthValid = true
                apiStatusCode = 200
                let fullRange = NSRange(html.startIndex..., in: html)
                if let imgMatch = Self.webImageFilePathRegex.firstMatch(in: html, range: fullRange),
                   let fileRange = Range(imgMatch.range(at: 2), in: html)
                {
                    discoveredImagePath = "/\(html[fileRange])"
                }
            }
        }
        let apiLatencyMs = max(1, Int((CFAbsoluteTimeGetCurrent() - apiStart) * 1000))

        // Probe Image CDN
        let imageStart = CFAbsoluteTimeGetCurrent()
        var imageReachable = false
        var imageStatusCode: Int?
        let probeImagePath = discoveredImagePath ?? "/marco_connectivity_probe.png"
        let rawProbeImageUrl = "\(Self.officialImageBaseUrl)/t/p/w500\(probeImagePath)"
        let normalizedProbeUrlStr = normalizeTmdbImageUrl(rawProbeImageUrl, preferredSize: .card, storage: storage)
        if let probeImgUrl = URL(string: normalizedProbeUrlStr) {
            var imgReq = URLRequest(url: probeImgUrl, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
            imgReq.httpMethod = "GET"
            imgReq.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            imgReq.setValue("image/png,image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")
            if let (_, resp) = try? await Self.performTimedRequest(imgReq, session: session, timeoutSeconds: 4.5),
               let http = resp as? HTTPURLResponse
            {
                imageStatusCode = http.statusCode
                if (200...299).contains(http.statusCode) || (discoveredImagePath == nil && (400..<500).contains(http.statusCode)) {
                    imageReachable = true
                }
            }
            if !imageReachable, !hasCustomImg {
                // Retry via official backup domain `media.themoviedb.org` + DoH
                if let backupUrl = Self.makeBackupImageUrl(from: probeImgUrl) {
                    var backupReq = imgReq
                    backupReq.url = backupUrl
                    if let (_, resp) = try? await Self.performTimedRequest(backupReq, session: session, timeoutSeconds: 4.0),
                       let http = resp as? HTTPURLResponse
                    {
                        imageStatusCode = http.statusCode
                        if (200...299).contains(http.statusCode) || (discoveredImagePath == nil && (400..<500).contains(http.statusCode)) {
                            imageReachable = true
                        }
                    }
                }
                if !imageReachable && shouldAttemptDohFallback(for: session) {
                    if let (_, dohHttp) = await fetchViaDohFallback(
                        request: imgReq,
                        host: TmdbHostKind.image.officialHost,
                        connectTimeoutSeconds: 4.0
                    ) {
                        imageStatusCode = dohHttp.statusCode
                        if (200...299).contains(dohHttp.statusCode) || (discoveredImagePath == nil && (400..<500).contains(dohHttp.statusCode)) {
                            imageReachable = true
                        }
                    }
                }
            }
        }
        let imageLatencyMs = max(1, Int((CFAbsoluteTimeGetCurrent() - imageStart) * 1000))

        let apiLine: String
        if apiReachable && apiAuthValid {
            apiLine = "✅ API 连通正常（\(apiLatencyMs)ms）\n   线路：\(apiRouteLabel)"
        } else if apiReachable && !apiAuthValid {
            apiLine = "⚠️ API 节点连通，但 Key/Token 鉴权失败（HTTP \(apiStatusCode ?? 401)）\n   线路：\(apiRouteLabel)"
        } else {
            apiLine = "❌ API 当前不可达（\(apiLatencyMs)ms）\n   线路：\(apiRouteLabel)"
        }

        let imgLine: String
        if imageReachable {
            imgLine = "✅ 海报/艺术字图床连通正常（\(imageLatencyMs)ms）\n   线路：\(imageRouteLabel)"
        } else {
            imgLine = "❌ 图床当前不可达（\(imageLatencyMs)ms）\n   线路：\(imageRouteLabel)"
        }

        let advice: String
        if apiReachable && apiAuthValid && imageReachable {
            advice = "当前网络环境可直接稳定拉取 TMDB 官方高清海报与简体中文透明艺术字。"
        } else if apiReachable && !apiAuthValid {
            advice = "请检查「个人 TMDB API Key」是否粘贴完整（支持 v3 Key 或 v4 Bearer Token）。"
        } else {
            advice = "建议填写自建 TMDB API 反代镜像（反代 api.themoviedb.org）与图片镜像（反代 image.tmdb.org），或开启代理后重试。客户端已内置 DoH 与备用域名智能回退。"
        }

        let summaryText = "\(apiLine)\n\n\(imgLine)\n\n网络状态：\(vpnActive ? "已检测到 VPN / 代理" : "直连模式（已启用 DoH 与备用域名防污染）")\n\n\(advice)"
        return TmdbConnectivityReport(
            apiReachable: apiReachable,
            apiAuthValid: apiAuthValid,
            apiStatusCode: apiStatusCode,
            apiLatencyMs: apiLatencyMs,
            apiRouteLabel: apiRouteLabel,
            imageReachable: imageReachable,
            imageStatusCode: imageStatusCode,
            imageLatencyMs: imageLatencyMs,
            imageRouteLabel: imageRouteLabel,
            isVpnOrProxyActive: vpnActive,
            summaryText: summaryText
        )
    }

    private func parseSearchMultiCandidates(
        from data: Data,
        query: String,
        year: String?,
        storage: IOSStorageManager,
        limit: Int
    ) -> [TmdbSearchCandidate] {
        guard let decoded = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = decoded["results"] as? [[String: Any]]
        else {
            return []
        }
        let targetYear = Self.extractFourDigitYear(year)
        var scored: [(candidate: TmdbSearchCandidate, score: Double)] = []
        var seenKeys = Set<String>()

        for (idx, item) in results.enumerated() {
            let mediaType = ((item["media_type"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard mediaType == "movie" || mediaType == "tv",
                  let id = (item["id"] as? NSNumber)?.intValue,
                  id > 0
            else {
                continue
            }
            let dedupeKey = "\(mediaType)|\(id)"
            guard seenKeys.insert(dedupeKey).inserted else { continue }

            let title = ((item["title"] as? String) ?? (item["name"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let originalTitle = ((item["original_title"] as? String) ?? (item["original_name"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displayTitle = title.isEmpty ? originalTitle : title
            guard !displayTitle.isEmpty else { continue }

            let rawDate = (item["release_date"] as? String) ?? (item["first_air_date"] as? String)
            let candYearInt = Self.extractFourDigitYear(rawDate)
            let candYear = candYearInt.map(String.init) ?? ""
            let overview = ((item["overview"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let voteAverage = (item["vote_average"] as? NSNumber)?.doubleValue ?? 0.0
            let origLang = ((item["original_language"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            let originCountries = ((item["origin_country"] as? [String]) ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                .filter { !$0.isEmpty }
            let genreIds = ((item["genre_ids"] as? [NSNumber]) ?? []).map(\.intValue)

            let posterUrl: String = {
                let raw = ((item["poster_path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else { return "" }
                let path = raw.hasPrefix("/") ? raw : "/\(raw)"
                return normalizeTmdbImageUrl("\(Self.officialImageBaseUrl)/t/p/w1280\(path)", preferredSize: .hero, storage: storage)
            }()
            let backdropUrl: String = {
                let raw = ((item["backdrop_path"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !raw.isEmpty else { return "" }
                let path = raw.hasPrefix("/") ? raw : "/\(raw)"
                return normalizeTmdbImageUrl("\(Self.officialImageBaseUrl)/t/p/original\(path)", preferredSize: .heroOriginal, storage: storage)
            }()

            var titleScore = 0
            for t in [displayTitle, originalTitle] where !t.isEmpty {
                titleScore = max(titleScore, CuratedDiscoveryService.titleMatchScore(targetTitle: query, candidateTitle: t))
            }
            var yearBonus = 0.0
            if let ty = targetYear, let cy = candYearInt {
                let delta = abs(cy - ty)
                if delta == 0 { yearBonus = 45.0 }
                else if delta == 1 { yearBonus = 15.0 }
                else if delta > 2 { yearBonus = -20.0 }
            }
            let popularity = min(max(0.0, (item["popularity"] as? NSNumber)?.doubleValue ?? 0.0), 200.0) * 0.05
            let orderBonus = max(0.0, 5.0 - Double(idx) * 0.4)
            let totalScore = Double(titleScore) + yearBonus + popularity + orderBonus

            scored.append((
                TmdbSearchCandidate(
                    id: id,
                    mediaType: mediaType,
                    title: displayTitle,
                    originalTitle: originalTitle,
                    year: candYear,
                    overview: overview,
                    voteAverage: voteAverage,
                    posterUrl: posterUrl,
                    backdropUrl: backdropUrl,
                    originalLanguage: origLang,
                    originCountries: originCountries,
                    genreIds: genreIds
                ),
                totalScore
            ))
        }

        return scored
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map(\.candidate)
    }

    private func parseReadOnlyTmdbSearchCandidates(
        from html: String,
        query: String,
        year: String?,
        storage: IOSStorageManager,
        limit: Int
    ) -> [TmdbSearchCandidate] {
        guard !html.isEmpty else { return [] }
        let fullRange = NSRange(html.startIndex..., in: html)
        let matches = Self.webSearchLinkRegex.matches(in: html, range: fullRange)
        guard !matches.isEmpty else { return [] }

        let targetYear = Self.extractFourDigitYear(year)
        var cardOrder: [String] = []
        var candidatesByKey: [String: (mediaType: String, id: Int, snippets: [String])] = [:]
        for match in matches {
            guard let typeRange = Range(match.range(at: 1), in: html),
                  let idRange = Range(match.range(at: 2), in: html),
                  let id = Int(html[idRange]),
                  id > 0
            else { continue }
            let mediaType = String(html[typeRange]).lowercased()
            let key = "\(mediaType)|\(id)"
            let matchStart = Range(match.range, in: html)?.lowerBound ?? html.startIndex
            let matchEnd = Range(match.range, in: html)?.upperBound ?? html.endIndex
            let windowStart = html.index(matchStart, offsetBy: -260, limitedBy: html.startIndex) ?? html.startIndex
            let windowEnd = html.index(matchEnd, offsetBy: 760, limitedBy: html.endIndex) ?? html.endIndex
            let snippet = String(html[windowStart..<windowEnd])
            if var existing = candidatesByKey[key] {
                if existing.snippets.count < 3 {
                    existing.snippets.append(snippet)
                    candidatesByKey[key] = existing
                }
            } else {
                cardOrder.append(key)
                candidatesByKey[key] = (mediaType, id, [snippet])
            }
        }

        var scored: [(candidate: TmdbSearchCandidate, score: Double)] = []
        for (idx, key) in cardOrder.prefix(16).enumerated() {
            guard let entry = candidatesByKey[key] else { continue }
            let combined = entry.snippets.joined(separator: "\n")
            let snippetRange = NSRange(combined.startIndex..., in: combined)
            var matchedTitle = ""
            var originalTitle = ""
            for h2Match in Self.webTitleHeadingRegex.matches(in: combined, range: snippetRange) {
                if let innerRange = Range(h2Match.range(at: 1), in: combined) {
                    let rawH2 = String(combined[innerRange])
                    let rawH2Range = NSRange(rawH2.startIndex..., in: rawH2)
                    if let origMatch = Self.webOriginalTitleSpanRegex.firstMatch(in: rawH2, range: rawH2Range),
                       let origRange = Range(origMatch.range(at: 1), in: rawH2)
                    {
                        let origText = Self.decodeBasicHtmlEntities(Self.stripWebHtmlTags(String(rawH2[origRange])))
                        if !origText.isEmpty && originalTitle.isEmpty {
                            originalTitle = origText
                        }
                    }
                    let cleanedH2 = Self.decodeBasicHtmlEntities(Self.stripWebHtmlTags(rawH2))
                    if !cleanedH2.isEmpty && matchedTitle.isEmpty {
                        matchedTitle = cleanedH2
                    }
                }
            }
            if matchedTitle.isEmpty {
                for attrMatch in Self.webAttrTitleRegex.matches(in: combined, range: snippetRange) {
                    if let attrRange = Range(attrMatch.range(at: 1), in: combined) {
                        let val = Self.decodeBasicHtmlEntities(String(combined[attrRange]))
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        if !val.isEmpty {
                            matchedTitle = val
                            break
                        }
                    }
                }
            }
            guard !matchedTitle.isEmpty else { continue }

            var candYearInt: Int?
            if let dateMatch = Self.webReleaseDateSpanRegex.firstMatch(in: combined, range: snippetRange),
               let dateRange = Range(dateMatch.range(at: 1), in: combined)
            {
                candYearInt = Self.extractFourDigitYear(Self.stripWebHtmlTags(String(combined[dateRange])))
            }

            var posterUrl = ""
            if let imgMatch = Self.webImageFilePathRegex.firstMatch(in: combined, range: snippetRange),
               let fileRange = Range(imgMatch.range(at: 2), in: combined)
            {
                let fileName = String(combined[fileRange])
                if !fileName.lowercased().hasSuffix(".svg") {
                    posterUrl = normalizeTmdbImageUrl(
                        "\(Self.officialImageBaseUrl)/t/p/w1280/\(fileName)",
                        preferredSize: .hero,
                        storage: storage
                    )
                }
            }

            var titleScore = 0
            for t in [matchedTitle, originalTitle] where !t.isEmpty {
                titleScore = max(titleScore, CuratedDiscoveryService.titleMatchScore(targetTitle: query, candidateTitle: t))
            }
            var yearBonus = 0.0
            if let ty = targetYear, let cy = candYearInt {
                let delta = abs(cy - ty)
                if delta == 0 { yearBonus = 45.0 }
                else if delta == 1 { yearBonus = 15.0 }
                else if delta > 2 { yearBonus = -20.0 }
            }
            let totalScore = Double(titleScore) + yearBonus + max(0.0, 6.0 - Double(idx) * 0.5)
            scored.append((
                TmdbSearchCandidate(
                    id: entry.id,
                    mediaType: entry.mediaType,
                    title: matchedTitle,
                    originalTitle: originalTitle,
                    year: candYearInt.map(String.init) ?? "",
                    overview: "",
                    voteAverage: 0.0,
                    posterUrl: posterUrl,
                    backdropUrl: "",
                    originalLanguage: "",
                    originCountries: [],
                    genreIds: []
                ),
                totalScore
            ))
        }

        return scored
            .sorted { $0.score > $1.score }
            .prefix(limit)
            .map(\.candidate)
    }

    // MARK: - Shared TMDB `/images` Cache & Clean Textless Key-Art Selection

    /// Strips trailing season / installment suffixes (`第二季`, `第2部`, `Season 2`, `S2`, etc.)
    /// to derive the parent series title for TMDB fallback lookup. Returns `nil` if no suffix matched.
    public static func stripSeasonSuffix(from title: String) -> String? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var candidate = trimmed
        var strippedAny = false
        for regex in seasonSuffixRegexes {
            let range = NSRange(candidate.startIndex..., in: candidate)
            if let match = regex.firstMatch(in: candidate, options: [], range: range),
               let swiftRange = Range(match.range, in: candidate)
            {
                let updated = String(candidate[..<swiftRange.lowerBound])
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–—_:：·")))
                if !updated.isEmpty && updated != candidate {
                    candidate = updated
                    strippedAny = true
                    break
                }
            }
        }
        guard strippedAny, !candidate.isEmpty, candidate != trimmed else {
            return nil
        }
        return candidate
    }

    /// Fetches and caches TMDB `/3/search/multi` + `/3/{movie|tv}/{id}/images` JSON once across
    /// both ClearLogo (`logos[]`) and Clean Textless Key-Art (`posters[]` / `backdrops[]`) callers,
    /// supporting:
    /// - User-configured v3 `api_key` or v4 Bearer token (`length >= 64`)
    /// - Keyless custom reverse-proxy mirrors (`tmdbApiKey.isEmpty && hasCustomApiMirror`)
    /// - Built-in read-only `www.themoviedb.org` web fallback when `tmdbApiKey.isEmpty`
    /// with 64-entry 15-minute bounded LRU memory caching, in-flight coalescing, origin metadata
    /// propagation (`_marco_original_language`, `_marco_origin_country`, `_marco_original_title`),
    /// and season-suffix fallback.
    public func fetchSharedImagesJson(
        title: String,
        year: String? = nil,
        apiKey: String,
        session: URLSession,
        storage: IOSStorageManager = .shared,
        overrideTimeoutSeconds: TimeInterval? = nil,
        preferAnime: Bool = false
    ) async -> [String: Any]? {
        await fetchSharedImagesJsonInternal(
            title: title,
            year: year,
            apiKey: apiKey,
            session: session,
            storage: storage,
            includeImageLanguage: Self.sharedIncludeImageLanguage,
            overrideTimeoutSeconds: overrideTimeoutSeconds,
            preferAnime: preferAnime
        )
    }

    /// Built-in read-only public `www.themoviedb.org` web fallback channel:
    /// - Step 1: Searches `www.themoviedb.org/search?query=<title>` with `Accept-Language: zh-CN,zh;q=0.9,en;q=0.8`
    ///   and picks the best `/movie/<id>` or `/tv/<id>` match (with DoH direct-IP recovery on direct failure).
    /// - Step 2: Fetches `/images/logos` (and `/images/posters` + `/images/backdrops` when `includePosters == true`),
    ///   parses official `/t/p/original/<file_path>` entries and language badges (`zh`, `en`, `No Language` -> `NSNull()`),
    ///   synthesizing standard TMDB `/images` JSON (`{"logos": [...], "posters": [...], "backdrops": [...]}`) into `imagesJsonCache`.
    public func fetchReadOnlyTmdbWebImagesJson(
        title: String,
        year: String? = nil,
        includePosters: Bool = true,
        session: URLSession,
        overrideTimeoutSeconds: TimeInterval? = nil,
        preferAnime: Bool = false
    ) async -> [String: Any]? {
        if Task.isCancelled { return nil }
        guard supportsReadOnlyFallback,
              canAttemptDirect(host: .api)
        else {
            return nil
        }

        let clampedOverride = overrideTimeoutSeconds.map { max(0.1, $0) }
        let deadline: CFAbsoluteTime? = clampedOverride.map { CFAbsoluteTimeGetCurrent() + $0 }
        let cleaned = EpisodeScraperService.cleanSeriesTitle(title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = cleaned.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
        guard !effectiveTitle.isEmpty else { return nil }

        let normTitleRaw = CuratedDiscoveryService.normalizeMatchKey(effectiveTitle)
        let normTitle = normTitleRaw.isEmpty ? effectiveTitle.lowercased() : normTitleRaw
        let yearKey = Self.extractFourDigitYear(year).map(String.init) ?? ""
        let animeTag = preferAnime ? "|an1" : ""
        let cacheKey = "\(Self.officialApiBaseUrl)|web-readonly|\(normTitle)|\(yearKey)\(animeTag)"

        if let cachedData = readSharedImagesCache(forKey: cacheKey),
           let cachedRoot = (try? JSONSerialization.jsonObject(with: cachedData)) as? [String: Any]
        {
            if !includePosters
                || !((cachedRoot["posters"] as? [[String: Any]]) ?? []).isEmpty
                || !((cachedRoot["backdrops"] as? [[String: Any]]) ?? []).isEmpty
            {
                return cachedRoot
            }
        }

        let (sharedEntry, shouldStart) = acquireOrJoinInFlightImagesEntry(forKey: cacheKey)

        if shouldStart {
            sharedEntry.start { [weak self] in
                guard let self = self else { return nil }
                defer { self.removeInFlightImagesTask(forKey: cacheKey, entry: sharedEntry) }
                let resolved = await self.performWithSeasonFallback(
                    effectiveTitle: effectiveTitle,
                    year: year
                ) { queryTitle, queryYear in
                    await self.performReadOnlyWebSearchAndFetchImages(
                        queryTitle: queryTitle,
                        year: queryYear,
                        includePosters: includePosters,
                        session: session,
                        deadline: deadline,
                        preferAnime: preferAnime
                    )
                }
                guard let dataToStore = resolved else { return nil }
                self.writeSharedImagesCache(dataToStore, forKey: cacheKey)
                return dataToStore
            }
        }

        let resolvedData: Data?
        if let cap = clampedOverride {
            resolvedData = (try? await marcoWithHardTimeout(
                seconds: cap,
                timeoutError: { URLError(.timedOut) }
            ) { () async throws -> Data? in
                await sharedEntry.wait()
            }) ?? nil
        } else {
            resolvedData = await sharedEntry.wait()
        }
        guard !Task.isCancelled, let data = resolvedData else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func acquireOrJoinInFlightImagesEntry(forKey cacheKey: String) -> (CoalescedTaskEntry<Data>, Bool) {
        lock.lock()
        defer { lock.unlock() }
        if let existing = inFlightImagesTasks[cacheKey], existing.tryJoin() {
            return (existing, false)
        }
        let newEntry = CoalescedTaskEntry<Data>()
        inFlightImagesTasks[cacheKey] = newEntry
        return (newEntry, true)
    }

    private static func remainingTimeoutSeconds(until deadline: CFAbsoluteTime?) -> TimeInterval? {
        guard let deadline = deadline else { return nil }
        return max(0.0, deadline - CFAbsoluteTimeGetCurrent())
    }

    private func fetchSharedImagesJsonInternal(
        title: String,
        year: String?,
        apiKey: String,
        session: URLSession,
        storage: IOSStorageManager,
        includeImageLanguage: String,
        overrideTimeoutSeconds: TimeInterval? = nil,
        preferAnime: Bool = false
    ) async -> [String: Any]? {
        if Task.isCancelled { return nil }
        let clampedOverride = overrideTimeoutSeconds.map { max(0.1, $0) }
        let deadline: CFAbsoluteTime? = clampedOverride.map { CFAbsoluteTimeGetCurrent() + $0 }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCustomMirror = hasCustomApiMirror(storage: storage)
        let allowReadOnly = supportsReadOnlyFallback

        guard canAttemptApi(storage: storage) else {
            return nil
        }
        if trimmedKey.isEmpty && !hasCustomMirror && !allowReadOnly {
            return nil
        }

        let cleaned = EpisodeScraperService.cleanSeriesTitle(title)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveTitle = cleaned.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : cleaned
        guard !effectiveTitle.isEmpty else { return nil }

        let normTitleRaw = CuratedDiscoveryService.normalizeMatchKey(effectiveTitle)
        let normTitle = normTitleRaw.isEmpty ? effectiveTitle.lowercased() : normTitleRaw
        let yearKey = Self.extractFourDigitYear(year).map(String.init) ?? ""
        let apiBase = effectiveApiBaseUrl(storage: storage).lowercased()
        let modeTag: String
        if !trimmedKey.isEmpty {
            modeTag = "api"
        } else if hasCustomMirror {
            modeTag = "keyless-mirror"
        } else {
            modeTag = "web-readonly"
        }
        let animeTag = preferAnime ? "|an1" : ""
        let cacheKey = "\(apiBase)|\(modeTag)|\(normTitle)|\(yearKey)\(animeTag)"

        if let cachedData = readSharedImagesCache(forKey: cacheKey) {
            return (try? JSONSerialization.jsonObject(with: cachedData)) as? [String: Any]
        }

        let (sharedEntry, shouldStart) = acquireOrJoinInFlightImagesEntry(forKey: cacheKey)

        if shouldStart {
            sharedEntry.start { [weak self] in
                guard let self = self else { return nil }
                defer { self.removeInFlightImagesTask(forKey: cacheKey, entry: sharedEntry) }

                var finalData: Data?
                if !trimmedKey.isEmpty {
                    finalData = await self.performWithSeasonFallback(
                        effectiveTitle: effectiveTitle,
                        year: year
                    ) { queryTitle, queryYear in
                        await self.performSearchAndFetchImages(
                            queryTitle: queryTitle,
                            year: queryYear,
                            apiKey: trimmedKey,
                            session: session,
                            storage: storage,
                            includeImageLanguage: includeImageLanguage,
                            deadline: deadline,
                            preferAnime: preferAnime
                        )
                    }
                } else if hasCustomMirror {
                    // Keyless reverse-proxy mirror path (server injects API key)
                    finalData = await self.performWithSeasonFallback(
                        effectiveTitle: effectiveTitle,
                        year: year
                    ) { queryTitle, queryYear in
                        await self.performSearchAndFetchImages(
                            queryTitle: queryTitle,
                            year: queryYear,
                            apiKey: "",
                            session: session,
                            storage: storage,
                            includeImageLanguage: includeImageLanguage,
                            deadline: deadline,
                            preferAnime: preferAnime
                        )
                    }
                    // If keyless custom mirror returned no data, fall back to built-in read-only web channel
                    if finalData == nil,
                       !Task.isCancelled,
                       self.supportsReadOnlyFallback,
                       self.canAttemptDirect(host: .api)
                    {
                        finalData = await self.performWithSeasonFallback(
                            effectiveTitle: effectiveTitle,
                            year: year
                        ) { queryTitle, queryYear in
                            await self.performReadOnlyWebSearchAndFetchImages(
                                queryTitle: queryTitle,
                                year: queryYear,
                                includePosters: true,
                                session: session,
                                deadline: deadline,
                                preferAnime: preferAnime
                            )
                        }
                    }
                } else if self.supportsReadOnlyFallback && self.canAttemptDirect(host: .api) {
                    finalData = await self.performWithSeasonFallback(
                        effectiveTitle: effectiveTitle,
                        year: year
                    ) { queryTitle, queryYear in
                        await self.performReadOnlyWebSearchAndFetchImages(
                            queryTitle: queryTitle,
                            year: queryYear,
                            includePosters: true,
                            session: session,
                            deadline: deadline,
                            preferAnime: preferAnime
                        )
                    }
                }

                guard let dataToStore = finalData else { return nil }
                self.writeSharedImagesCache(dataToStore, forKey: cacheKey)
                return dataToStore
            }
        }

        let resolvedData: Data?
        if let cap = clampedOverride {
            resolvedData = (try? await marcoWithHardTimeout(
                seconds: cap,
                timeoutError: { URLError(.timedOut) }
            ) { () async throws -> Data? in
                await sharedEntry.wait()
            }) ?? nil
        } else {
            resolvedData = await sharedEntry.wait()
        }
        guard !Task.isCancelled, let data = resolvedData else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func performWithSeasonFallback(
        effectiveTitle: String,
        year: String?,
        fetcher: @Sendable (String, String?) async -> Data?
    ) async -> Data? {
        let primaryData = await fetcher(effectiveTitle, year)
        guard !Task.isCancelled else { return nil }

        let primaryRoot = primaryData.flatMap {
            (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any]
        }
        let primaryLogosEmpty = ((primaryRoot?["logos"] as? [[String: Any]]) ?? []).isEmpty
        let primaryBackdropsEmpty = ((primaryRoot?["backdrops"] as? [[String: Any]]) ?? []).isEmpty

        var finalData: Data? = primaryData

        if (primaryData == nil || primaryLogosEmpty || primaryBackdropsEmpty),
           let parentTitle = Self.stripSeasonSuffix(from: effectiveTitle),
           !Task.isCancelled
        {
            if let parentData = await fetcher(parentTitle, nil) {
                if var mergedRoot = primaryRoot,
                   let parentRoot = (try? JSONSerialization.jsonObject(with: parentData)) as? [String: Any]
                {
                    if primaryLogosEmpty,
                       let parentLogos = parentRoot["logos"] as? [[String: Any]],
                       !parentLogos.isEmpty
                    {
                        mergedRoot["logos"] = parentLogos
                    }
                    if ((mergedRoot["posters"] as? [[String: Any]]) ?? []).isEmpty,
                       let parentPosters = parentRoot["posters"] as? [[String: Any]],
                       !parentPosters.isEmpty
                    {
                        mergedRoot["posters"] = parentPosters
                    }
                    if ((mergedRoot["backdrops"] as? [[String: Any]]) ?? []).isEmpty,
                       let parentBackdrops = parentRoot["backdrops"] as? [[String: Any]],
                       !parentBackdrops.isEmpty
                    {
                        mergedRoot["backdrops"] = parentBackdrops
                    }
                    let curOrigLang = (mergedRoot["_marco_original_language"] as? String) ?? ""
                    if curOrigLang.isEmpty,
                       let parentOrigLang = parentRoot["_marco_original_language"] as? String,
                       !parentOrigLang.isEmpty
                    {
                        mergedRoot["_marco_original_language"] = parentOrigLang
                    }
                    let curCountries = (mergedRoot["_marco_origin_country"] as? [String]) ?? []
                    if curCountries.isEmpty,
                       let parentCountries = parentRoot["_marco_origin_country"] as? [String],
                       !parentCountries.isEmpty
                    {
                        mergedRoot["_marco_origin_country"] = parentCountries
                    }
                    let curOrigTitle = (mergedRoot["_marco_original_title"] as? String) ?? ""
                    if curOrigTitle.isEmpty,
                       let parentOrigTitle = parentRoot["_marco_original_title"] as? String,
                       !parentOrigTitle.isEmpty
                    {
                        mergedRoot["_marco_original_title"] = parentOrigTitle
                    }
                    let curMatchedTitle = (mergedRoot["_marco_matched_title"] as? String) ?? ""
                    if curMatchedTitle.isEmpty,
                       let parentMatchedTitle = parentRoot["_marco_matched_title"] as? String,
                       !parentMatchedTitle.isEmpty
                    {
                        mergedRoot["_marco_matched_title"] = parentMatchedTitle
                    }
                    let curMediaType = (mergedRoot["_marco_media_type"] as? String) ?? ""
                    if curMediaType.isEmpty,
                       let parentMediaType = parentRoot["_marco_media_type"] as? String,
                       !parentMediaType.isEmpty
                    {
                        mergedRoot["_marco_media_type"] = parentMediaType
                    }
                    let curGenreIds = (mergedRoot["_marco_genre_ids"] as? [Int])
                        ?? ((mergedRoot["_marco_genre_ids"] as? [NSNumber])?.map(\.intValue) ?? [])
                    if curGenreIds.isEmpty {
                        let parentGenreIds = (parentRoot["_marco_genre_ids"] as? [Int])
                            ?? ((parentRoot["_marco_genre_ids"] as? [NSNumber])?.map(\.intValue) ?? [])
                        if !parentGenreIds.isEmpty {
                            mergedRoot["_marco_genre_ids"] = parentGenreIds
                        }
                    }
                    let curOfficialPoster = (mergedRoot["_marco_official_poster_path"] as? String) ?? ""
                    if curOfficialPoster.isEmpty,
                       let parentOfficialPoster = parentRoot["_marco_official_poster_path"] as? String,
                       !parentOfficialPoster.isEmpty
                    {
                        mergedRoot["_marco_official_poster_path"] = parentOfficialPoster
                    }
                    let curOfficialBackdrop = (mergedRoot["_marco_official_backdrop_path"] as? String) ?? ""
                    if curOfficialBackdrop.isEmpty,
                       let parentOfficialBackdrop = parentRoot["_marco_official_backdrop_path"] as? String,
                       !parentOfficialBackdrop.isEmpty
                    {
                        mergedRoot["_marco_official_backdrop_path"] = parentOfficialBackdrop
                    }
                    if let mergedData = try? JSONSerialization.data(withJSONObject: mergedRoot) {
                        finalData = mergedData
                    }
                } else {
                    finalData = parentData
                }
            }
        }
        return finalData
    }

    /// Builds the TMDB `include_image_language` query value, appending `originalLanguage` when
    /// known and not already included (e.g., `ko`, `fr`, `de`, `es`, `th`) so foreign works
    /// can retrieve their official original-language ClearLogo and artwork.
    public static func effectiveIncludeImageLanguage(
        base: String = sharedIncludeImageLanguage,
        originalLanguage: String?
    ) -> String {
        var parts = base
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        if let rawOrig = originalLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !rawOrig.isEmpty,
           rawOrig != "null",
           rawOrig != "xx"
        {
            let baseCode = rawOrig.split(separator: "-").first.map(String.init) ?? rawOrig
            if !baseCode.isEmpty && !parts.contains(baseCode) {
                parts.append(baseCode)
            }
            if rawOrig != baseCode && !parts.contains(rawOrig) {
                parts.append(rawOrig)
            }
        }
        return parts.joined(separator: ",")
    }

    private func performSearchAndFetchImages(
        queryTitle: String,
        year: String?,
        apiKey: String,
        session: URLSession,
        storage: IOSStorageManager,
        includeImageLanguage: String,
        deadline: CFAbsoluteTime? = nil,
        preferAnime: Bool = false
    ) async -> Data? {
        guard !Task.isCancelled,
              var searchComps = URLComponents(string: "\(Self.officialApiBaseUrl)/3/search/multi")
        else {
            return nil
        }

        let searchTimeout = Self.remainingTimeoutSeconds(until: deadline)
        if let rem = searchTimeout, rem <= 0.08 {
            return nil
        }

        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let bearerToken: String? = Self.isV4BearerToken(trimmedKey) ? trimmedKey : nil

        var searchQueryItems: [URLQueryItem] = []
        if !trimmedKey.isEmpty && bearerToken == nil {
            searchQueryItems.append(URLQueryItem(name: "api_key", value: trimmedKey))
        }
        searchQueryItems.append(contentsOf: [
            URLQueryItem(name: "query", value: queryTitle),
            URLQueryItem(name: "language", value: "zh-CN"),
            URLQueryItem(name: "include_adult", value: "false"),
        ])
        searchComps.queryItems = searchQueryItems
        guard let searchUrlString = searchComps.url?.absoluteString else { return nil }

        guard let searchData = await self.fetchApiData(
            urlString: searchUrlString,
            bearerToken: bearerToken,
            session: session,
            storage: storage,
            overrideTimeoutSeconds: searchTimeout
        ), !Task.isCancelled else {
            return nil
        }

        guard let match = Self.pickBestMultiSearchMatch(
            from: searchData,
            title: queryTitle,
            year: year,
            preferAnime: preferAnime
        ) else {
            return nil
        }

        let imagesTimeout = Self.remainingTimeoutSeconds(until: deadline)
        if let rem = imagesTimeout, rem <= 0.08 {
            return nil
        }

        guard var imagesComps = URLComponents(
            string: "\(Self.officialApiBaseUrl)/3/\(match.mediaType)/\(match.id)/images"
        ) else {
            return nil
        }
        var imagesQueryItems: [URLQueryItem] = []
        if !trimmedKey.isEmpty && bearerToken == nil {
            imagesQueryItems.append(URLQueryItem(name: "api_key", value: trimmedKey))
        }
        let effectiveImageLang = Self.effectiveIncludeImageLanguage(
            base: includeImageLanguage,
            originalLanguage: match.originalLanguage
        )
        imagesQueryItems.append(URLQueryItem(name: "include_image_language", value: effectiveImageLang))
        imagesComps.queryItems = imagesQueryItems
        guard let imagesUrlString = imagesComps.url?.absoluteString else { return nil }

        guard let imagesData = await self.fetchApiData(
            urlString: imagesUrlString,
            bearerToken: bearerToken,
            session: session,
            storage: storage,
            overrideTimeoutSeconds: imagesTimeout
        ), !Task.isCancelled else {
            return nil
        }

        guard var root = (try? JSONSerialization.jsonObject(with: imagesData)) as? [String: Any] else {
            return nil
        }
        var existingPosters = (root["posters"] as? [[String: Any]]) ?? []
        if !match.posterPath.isEmpty {
            let alreadyContainsOfficial = existingPosters.contains { entry in
                guard let raw = (entry["file_path"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !raw.isEmpty
                else { return false }
                let normalized = raw.hasPrefix("/") ? raw : "/\(raw)"
                return normalized == match.posterPath
            }
            if !alreadyContainsOfficial {
                existingPosters.append([
                    "file_path": match.posterPath,
                    "iso_639_1": match.originalLanguage.isEmpty ? "zh" : match.originalLanguage,
                    "aspect_ratio": 0.667,
                    "width": 1000,
                    "height": 1500,
                    "vote_average": 6.0,
                    "vote_count": 3,
                ])
                root["posters"] = existingPosters
            }
            root["_marco_official_poster_path"] = match.posterPath
        }
        let existingBackdrops = (root["backdrops"] as? [[String: Any]]) ?? []
        if existingBackdrops.isEmpty && !match.backdropPath.isEmpty {
            root["backdrops"] = [[
                "file_path": match.backdropPath,
                "iso_639_1": NSNull(),
                "aspect_ratio": 1.778,
                "width": 1920,
                "height": 1080,
                "vote_average": 5.0,
                "vote_count": 1,
            ]]
        }
        if !match.backdropPath.isEmpty {
            root["_marco_official_backdrop_path"] = match.backdropPath
        }
        root["_marco_original_language"] = match.originalLanguage
        root["_marco_origin_country"] = match.originCountries
        root["_marco_media_type"] = match.mediaType
        if !match.genreIds.isEmpty {
            root["_marco_genre_ids"] = match.genreIds
        }
        if !match.originalTitle.isEmpty {
            root["_marco_original_title"] = match.originalTitle
        }
        if !match.matchedTitle.isEmpty {
            root["_marco_matched_title"] = match.matchedTitle
        }
        return (try? JSONSerialization.data(withJSONObject: root)) ?? imagesData
    }

    private func performReadOnlyWebSearchAndFetchImages(
        queryTitle: String,
        year: String?,
        includePosters: Bool,
        session: URLSession,
        deadline: CFAbsoluteTime? = nil,
        preferAnime: Bool = false
    ) async -> Data? {
        guard !Task.isCancelled, canAttemptDirect(host: .api) else { return nil }

        let searchTimeout = Self.remainingTimeoutSeconds(until: deadline)
        if let rem = searchTimeout, rem <= 0.08 {
            return nil
        }

        guard let searchUrl = Self.makeOfficialWebUrl(
            path: "/search",
            queryItems: [URLQueryItem(name: "query", value: queryTitle)]
        ) else {
            return nil
        }

        guard let searchHtml = await fetchReadOnlyWebHtml(
            url: searchUrl,
            session: session,
            overrideTimeoutSeconds: searchTimeout
        ), !Task.isCancelled else {
            return nil
        }

        guard let match = Self.parseReadOnlyTmdbSearchMatchDetailed(
            from: searchHtml,
            title: queryTitle,
            year: year,
            preferAnime: preferAnime
        ) else {
            return nil
        }

        let imagesTimeout = Self.remainingTimeoutSeconds(until: deadline)
        if let rem = imagesTimeout, rem <= 0.08 {
            return nil
        }

        let logosUrl = Self.makeOfficialWebUrl(path: "/\(match.mediaType)/\(match.id)/images/logos")
        let postersUrl = includePosters
            ? Self.makeOfficialWebUrl(path: "/\(match.mediaType)/\(match.id)/images/posters")
            : nil
        let backdropsUrl = includePosters
            ? Self.makeOfficialWebUrl(path: "/\(match.mediaType)/\(match.id)/images/backdrops")
            : nil

        let (logosHtml, postersHtml, backdropsHtml): (String?, String?, String?) = await withTaskGroup(
            of: (String, String?).self
        ) { group in
            if let lUrl = logosUrl {
                group.addTask { [self] in
                    let html = await self.fetchReadOnlyWebHtml(
                        url: lUrl,
                        session: session,
                        overrideTimeoutSeconds: imagesTimeout
                    )
                    return ("logos", html)
                }
            }
            if let pUrl = postersUrl {
                group.addTask { [self] in
                    let html = await self.fetchReadOnlyWebHtml(
                        url: pUrl,
                        session: session,
                        overrideTimeoutSeconds: imagesTimeout
                    )
                    return ("posters", html)
                }
            }
            if let bUrl = backdropsUrl {
                group.addTask { [self] in
                    let html = await self.fetchReadOnlyWebHtml(
                        url: bUrl,
                        session: session,
                        overrideTimeoutSeconds: imagesTimeout
                    )
                    return ("backdrops", html)
                }
            }
            var lRes: String?
            var pRes: String?
            var bRes: String?
            for await (kind, html) in group {
                if kind == "logos" { lRes = html }
                if kind == "posters" { pRes = html }
                if kind == "backdrops" { bRes = html }
            }
            return (lRes, pRes, bRes)
        }

        guard !Task.isCancelled else { return nil }

        let logos: [[String: Any]] = logosHtml.map { Self.parseReadOnlyTmdbImagesPage(html: $0, kind: "logos") } ?? []
        let posters: [[String: Any]] = postersHtml.map { Self.parseReadOnlyTmdbImagesPage(html: $0, kind: "posters") } ?? []
        var backdrops: [[String: Any]] = backdropsHtml.map { Self.parseReadOnlyTmdbImagesPage(html: $0, kind: "backdrops") } ?? []

        let detailTimeout = Self.remainingTimeoutSeconds(until: deadline)
        let hasDetailBudget = detailTimeout.map { $0 > 0.1 } ?? true
        if includePosters && backdrops.isEmpty && !Task.isCancelled && hasDetailBudget {
            if let detailUrl = Self.makeOfficialWebUrl(path: "/\(match.mediaType)/\(match.id)"),
               let detailHtml = await self.fetchReadOnlyWebHtml(
                   url: detailUrl,
                   session: session,
                   overrideTimeoutSeconds: detailTimeout
               ),
               !Task.isCancelled
            {
                backdrops = Self.parseReadOnlyTmdbDetailPageBackdrops(html: detailHtml)
            }
        }

        guard !logos.isEmpty || !posters.isEmpty || !backdrops.isEmpty else {
            return nil
        }

        var synthesized: [String: Any] = [
            "id": match.id,
            "logos": logos,
            "posters": posters,
            "backdrops": backdrops,
            "_marco_media_type": match.mediaType,
            "_marco_original_language": match.inferredOriginalLanguage,
            "_marco_origin_country": match.inferredOriginCountries,
        ]
        if !match.inferredGenreIds.isEmpty {
            synthesized["_marco_genre_ids"] = match.inferredGenreIds
        }
        if !match.originalTitle.isEmpty {
            synthesized["_marco_original_title"] = match.originalTitle
        }
        if !match.matchedTitle.isEmpty {
            synthesized["_marco_matched_title"] = match.matchedTitle
        }
        return try? JSONSerialization.data(withJSONObject: synthesized)
    }

    private func fetchReadOnlyWebHtml(
        url: URL,
        session: URLSession,
        overrideTimeoutSeconds: TimeInterval? = nil
    ) async -> String? {
        if Task.isCancelled { return nil }
        guard canAttemptDirect(host: .api) else { return nil }
        ensurePathMonitorStarted()

        let clampedOverride = overrideTimeoutSeconds.map { max(0.1, $0) }
        let vpnActive = networkCoordinator.isVpnOrProxyActive
        let baseProbeTimeout = effectiveDirectProbeTimeoutSeconds(
            hasConfiguredApiKey: false,
            includeRecentApiSuccess: false
        )
        let probeTimeout = clampedOverride.map { min(baseProbeTimeout, $0) } ?? baseProbeTimeout
        let directStart = CFAbsoluteTimeGetCurrent()
        var req = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData,
            timeoutInterval: probeTimeout
        )
        req.httpMethod = "GET"
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("zh-CN,zh;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")

        do {
            let (data, resp) = try await Self.performTimedRequest(
                req,
                session: session,
                timeoutSeconds: probeTimeout
            )
            if let http = resp as? HTTPURLResponse {
                if (200...299).contains(http.statusCode), !data.isEmpty {
                    recordSuccess(for: .api)
                    return String(decoding: data, as: UTF8.self)
                }
                if Self.isReachableHttpClientStatus(http.statusCode) {
                    recordReachableHttpResponse(for: .api)
                } else if (500...599).contains(http.statusCode) {
                    noteTransportFailureEvent()
                }
                return nil
            }
            return nil
        } catch is CancellationError {
            return nil
        } catch {
            if Task.isCancelled { return nil }

            let directElapsed = CFAbsoluteTimeGetCurrent() - directStart
            let remainingOverrideBudget = clampedOverride.map { $0 - directElapsed }
            let hasOverrideBudget = remainingOverrideBudget.map { $0 >= 0.2 } ?? true
            let allowSecondaryFallback = hasOverrideBudget
            let eligible = Self.isFallbackEligibleError(error) || allowDohFallbackWithCustomProtocol
            let maxFallbackTimeout = (vpnActive || baseProbeTimeout >= Self.directProbeTimeoutSeconds)
                ? Self.dohFallbackTimeoutSeconds
                : Self.noVpnDirectProbeTimeoutSeconds
            let dohTimeout = remainingOverrideBudget.map { max(0.2, min(maxFallbackTimeout, $0)) }
                ?? maxFallbackTimeout
            var sawReachableWebClientStatus = false
            if allowSecondaryFallback && eligible && shouldAttemptDohFallback(for: session) {
                if let (fallbackData, fallbackHttp) = await fetchViaDohFallback(
                    request: req,
                    host: Self.officialWebHost,
                    connectTimeoutSeconds: dohTimeout
                ) {
                    if (200...299).contains(fallbackHttp.statusCode), !fallbackData.isEmpty {
                        recordSuccess(for: .api)
                        return String(decoding: fallbackData, as: UTF8.self)
                    }
                    if Self.isReachableHttpClientStatus(fallbackHttp.statusCode) {
                        sawReachableWebClientStatus = true
                    }
                }
            }

            if sawReachableWebClientStatus {
                recordReachableHttpResponse(for: .api)
            } else if !Task.isCancelled {
                recordFailure(for: .api)
            }
            return nil
        }
    }

    private struct ReadOnlyWebSearchMatch {
        let mediaType: String
        let id: Int
        let matchedTitle: String
        let originalTitle: String
        let inferredOriginalLanguage: String
        let inferredOriginCountries: [String]
        let inferredGenreIds: [Int]
    }

    /// Parses a `www.themoviedb.org/search?query=...` HTML page to pick the best `/movie/<id>` or `/tv/<id>` match.
    public static func parseReadOnlyTmdbSearchMatch(
        from html: String,
        title: String,
        year: String? = nil
    ) -> (mediaType: String, id: Int, originalTitle: String)? {
        guard let detailed = parseReadOnlyTmdbSearchMatchDetailed(
            from: html,
            title: title,
            year: year,
            preferAnime: false
        ) else {
            return nil
        }
        return (detailed.mediaType, detailed.id, detailed.originalTitle)
    }

    private static func parseReadOnlyTmdbSearchMatchDetailed(
        from html: String,
        title: String,
        year: String? = nil,
        preferAnime: Bool = false
    ) -> ReadOnlyWebSearchMatch? {
        guard !html.isEmpty else { return nil }
        let fullRange = NSRange(html.startIndex..., in: html)
        let matches = webSearchLinkRegex.matches(in: html, range: fullRange)
        guard !matches.isEmpty else { return nil }

        let targetYear = extractFourDigitYear(year)
        var cardOrder: [String] = []
        var candidatesByKey: [String: (mediaType: String, id: Int, snippets: [String])] = [:]

        for match in matches {
            guard let typeRange = Range(match.range(at: 1), in: html),
                  let idRange = Range(match.range(at: 2), in: html),
                  let id = Int(html[idRange]),
                  id > 0
            else {
                continue
            }
            let mediaType = String(html[typeRange]).lowercased()
            let key = "\(mediaType)|\(id)"

            let matchStart = Range(match.range, in: html)?.lowerBound ?? html.startIndex
            let matchEnd = Range(match.range, in: html)?.upperBound ?? html.endIndex
            let windowStart = html.index(matchStart, offsetBy: -220, limitedBy: html.startIndex) ?? html.startIndex
            let windowEnd = html.index(matchEnd, offsetBy: 680, limitedBy: html.endIndex) ?? html.endIndex
            let snippet = String(html[windowStart..<windowEnd])

            if var existing = candidatesByKey[key] {
                if existing.snippets.count < 3 {
                    existing.snippets.append(snippet)
                    candidatesByKey[key] = existing
                }
            } else {
                cardOrder.append(key)
                candidatesByKey[key] = (mediaType, id, [snippet])
            }
        }

        var best: (match: ReadOnlyWebSearchMatch, score: Double)?

        for (idx, key) in cardOrder.prefix(16).enumerated() {
            guard let entry = candidatesByKey[key] else { continue }
            let combinedSnippet = entry.snippets.joined(separator: "\n")
            let snippetRange = NSRange(combinedSnippet.startIndex..., in: combinedSnippet)

            var candidateTitles: [String] = []
            var parsedOriginalTitle = ""
            var parsedMatchedTitle = ""

            for h2Match in webTitleHeadingRegex.matches(in: combinedSnippet, range: snippetRange) {
                if let innerRange = Range(h2Match.range(at: 1), in: combinedSnippet) {
                    let rawH2 = String(combinedSnippet[innerRange])
                    let rawH2Range = NSRange(rawH2.startIndex..., in: rawH2)
                    if let origMatch = webOriginalTitleSpanRegex.firstMatch(in: rawH2, range: rawH2Range),
                       let origRange = Range(origMatch.range(at: 1), in: rawH2)
                    {
                        let origText = decodeBasicHtmlEntities(stripWebHtmlTags(String(rawH2[origRange])))
                        if !origText.isEmpty {
                            candidateTitles.append(origText)
                            if parsedOriginalTitle.isEmpty {
                                parsedOriginalTitle = origText
                            }
                        }
                    }
                    let cleanedH2 = decodeBasicHtmlEntities(stripWebHtmlTags(rawH2))
                    if !cleanedH2.isEmpty {
                        candidateTitles.append(cleanedH2)
                        if parsedMatchedTitle.isEmpty {
                            parsedMatchedTitle = cleanedH2
                        }
                    }
                }
            }

            for attrMatch in webAttrTitleRegex.matches(in: combinedSnippet, range: snippetRange) {
                if let attrRange = Range(attrMatch.range(at: 1), in: combinedSnippet) {
                    let val = decodeBasicHtmlEntities(String(combinedSnippet[attrRange]))
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !val.isEmpty {
                        candidateTitles.append(val)
                        if parsedMatchedTitle.isEmpty {
                            parsedMatchedTitle = val
                        }
                    }
                }
            }

            var titleScore = 0
            for candTitle in candidateTitles {
                let s = CuratedDiscoveryService.titleMatchScore(
                    targetTitle: title,
                    candidateTitle: candTitle
                )
                if s > titleScore {
                    titleScore = s
                }
            }

            var candYear: Int?
            if let dateMatch = webReleaseDateSpanRegex.firstMatch(in: combinedSnippet, range: snippetRange),
               let dateRange = Range(dateMatch.range(at: 1), in: combinedSnippet)
            {
                candYear = extractFourDigitYear(stripWebHtmlTags(String(combinedSnippet[dateRange])))
            }

            var yearBonus = 0.0
            if let ty = targetYear, let cy = candYear {
                let delta = abs(cy - ty)
                if delta == 0 {
                    yearBonus = 50.0
                } else if delta == 1 {
                    yearBonus = 15.0
                } else if delta > 2 {
                    if titleScore == 0 {
                        continue
                    }
                    yearBonus = -25.0
                }
            }

            let snippetLower = combinedSnippet.lowercased()
            let hasWebAnimationCue = snippetLower.contains("/genre/16")
                || snippetLower.contains("animation")
                || snippetLower.contains("动画")
                || snippetLower.contains("动漫")
                || AnimeContextResolver.containsJapaneseKana(parsedOriginalTitle)
            let animeBonus: Double = (preferAnime && hasWebAnimationCue && titleScore > 0) ? 20.0 : 0.0

            let orderBonus = max(0.0, 6.0 - Double(idx) * 0.5)
            let totalScore = Double(titleScore) + yearBonus + animeBonus + orderBonus

            if best == nil || totalScore > best!.score {
                let inferredLang: String
                let inferredCountries: [String]
                if AnimeContextResolver.containsJapaneseKana(parsedOriginalTitle) {
                    inferredLang = "ja"
                    inferredCountries = ["JP"]
                } else {
                    inferredLang = ""
                    inferredCountries = []
                }
                let inferredGenres: [Int] = hasWebAnimationCue ? [16] : []
                let effectiveMatchedTitle = parsedMatchedTitle.isEmpty ? title : parsedMatchedTitle
                best = (
                    ReadOnlyWebSearchMatch(
                        mediaType: entry.mediaType,
                        id: entry.id,
                        matchedTitle: effectiveMatchedTitle,
                        originalTitle: parsedOriginalTitle,
                        inferredOriginalLanguage: inferredLang,
                        inferredOriginCountries: inferredCountries,
                        inferredGenreIds: inferredGenres
                    ),
                    totalScore
                )
            }
        }

        return best?.match
    }

    /// Parses a `www.themoviedb.org/{movie|tv}/{id}/images/{logos|posters|backdrops}` HTML page and synthesizes
    /// standard TMDB `/images` JSON entries (`file_path`, `iso_639_1`, optional `iso_3166_1`, `width`, `height`).
    public static func parseReadOnlyTmdbImagesPage(
        html: String,
        kind: String
    ) -> [[String: Any]] {
        guard !html.isEmpty else { return [] }
        let kindLower = kind.lowercased()
        let skipVectorAssets = (kindLower == "posters" || kindLower == "backdrops")

        let fullRange = NSRange(html.startIndex..., in: html)
        let rawMatches = webImageFilePathRegex.matches(in: html, range: fullRange)
        guard !rawMatches.isEmpty else { return [] }

        // Group occurrences by normalized file_path while preserving discovery order,
        // preferring `/t/p/original/` over `/t/p/w.../` and merging surrounding card metadata.
        var orderedPaths: [String] = []
        var byPath: [String: (isOriginal: Bool, snippet: String, compositeDims: (Int, Int)?)] = [:]

        for (matchIdx, match) in rawMatches.enumerated() {
            guard let sizeRange = Range(match.range(at: 1), in: html),
                  let fileRange = Range(match.range(at: 2), in: html),
                  let wholeRange = Range(match.range, in: html)
            else {
                continue
            }
            let sizeBucket = String(html[sizeRange]).lowercased()
            let fileName = String(html[fileRange])
            let normalizedPath = "/\(fileName)"
            if skipVectorAssets && normalizedPath.lowercased().hasSuffix(".svg") {
                continue
            }

            let rawPrevFloor: String.Index
            if matchIdx > 0, let prevWhole = Range(rawMatches[matchIdx - 1].range, in: html) {
                let prevFileSame: Bool = {
                    guard let pfRange = Range(rawMatches[matchIdx - 1].range(at: 2), in: html) else { return false }
                    return "/\(html[pfRange])" == normalizedPath
                }()
                if prevFileSame {
                    rawPrevFloor = html.index(wholeRange.lowerBound, offsetBy: -220, limitedBy: html.startIndex) ?? html.startIndex
                } else {
                    rawPrevFloor = max(
                        prevWhole.upperBound,
                        html.index(wholeRange.lowerBound, offsetBy: -220, limitedBy: html.startIndex) ?? html.startIndex
                    )
                }
            } else {
                rawPrevFloor = html.index(wholeRange.lowerBound, offsetBy: -220, limitedBy: html.startIndex) ?? html.startIndex
            }
            let prefixSlice = html[rawPrevFloor..<wholeRange.lowerBound]
            let prevBoundary: String.Index = {
                for marker in ["<li", "<article", "class=\"card", "class='card"] {
                    if let r = prefixSlice.range(of: marker, options: [.backwards, .caseInsensitive]) {
                        return r.lowerBound
                    }
                }
                if let closeLi = prefixSlice.range(of: "</li>", options: [.backwards, .caseInsensitive]) {
                    return closeLi.upperBound
                }
                if let tagOpen = prefixSlice.range(of: "<", options: .backwards) {
                    return tagOpen.lowerBound
                }
                return wholeRange.lowerBound
            }()

            let rawNextCeil: String.Index
            if matchIdx + 1 < rawMatches.count, let nextWhole = Range(rawMatches[matchIdx + 1].range, in: html) {
                let candidateNext = html.index(wholeRange.upperBound, offsetBy: 900, limitedBy: html.endIndex) ?? html.endIndex
                let nextFileSame: Bool = {
                    guard let nfRange = Range(rawMatches[matchIdx + 1].range(at: 2), in: html) else { return false }
                    return "/\(html[nfRange])" == normalizedPath
                }()
                if nextFileSame {
                    rawNextCeil = candidateNext
                } else {
                    let beforeNextFile = html[wholeRange.upperBound..<min(candidateNext, nextWhole.lowerBound)]
                    if let nextTagOpen = beforeNextFile.range(of: "<", options: .backwards) {
                        rawNextCeil = nextTagOpen.lowerBound
                    } else {
                        rawNextCeil = min(candidateNext, nextWhole.lowerBound)
                    }
                }
            } else {
                rawNextCeil = html.index(wholeRange.upperBound, offsetBy: 900, limitedBy: html.endIndex) ?? html.endIndex
            }
            let suffixSlice = html[wholeRange.upperBound..<rawNextCeil]
            let nextBoundary: String.Index = {
                var earliest = rawNextCeil
                for marker in ["</li>", "</article>", "<li ", "<li>", "<article"] {
                    if let r = suffixSlice.range(of: marker, options: .caseInsensitive), r.lowerBound < earliest {
                        earliest = r.lowerBound
                    }
                }
                return earliest
            }()

            let snippet = prevBoundary <= nextBoundary ? String(html[prevBoundary..<nextBoundary]) : ""
            let isOriginal = (sizeBucket == "original")
            let bucketDims = parseCompositeSizeBucketDimensions(sizeBucket)

            if let existing = byPath[normalizedPath] {
                let mergedSnippet = existing.snippet.count < 1600
                    ? (existing.snippet + "\n" + snippet)
                    : existing.snippet
                let mergedDims: (Int, Int)?
                switch (existing.compositeDims, bucketDims) {
                case let (a?, b?):
                    mergedDims = (b.0 * b.1 > a.0 * a.1) ? b : a
                case let (a?, nil):
                    mergedDims = a
                case let (nil, b?):
                    mergedDims = b
                case (nil, nil):
                    mergedDims = nil
                }
                byPath[normalizedPath] = (existing.isOriginal || isOriginal, mergedSnippet, mergedDims)
            } else {
                orderedPaths.append(normalizedPath)
                byPath[normalizedPath] = (isOriginal, snippet, bucketDims)
            }
        }

        var entries: [[String: Any]] = []
        entries.reserveCapacity(orderedPaths.count)

        for path in orderedPaths {
            guard let info = byPath[path] else { continue }
            let lang = extractReadOnlyImageLanguage(from: info.snippet)
            let dims = extractReadOnlyImageDimensions(from: info.snippet) ?? info.compositeDims

            var entry: [String: Any] = [
                "file_path": path,
                "iso_639_1": lang.iso639 ?? NSNull(),
                "vote_average": 5.0,
                "vote_count": 1,
            ]
            if let region = lang.iso3166, !region.isEmpty {
                entry["iso_3166_1"] = region
            }
            if let (w, h) = dims {
                entry["width"] = w
                entry["height"] = h
                entry["aspect_ratio"] = Double(w) / Double(h)
            }
            entries.append(entry)
        }
        return entries
    }

    /// Extracts landscape backdrop candidates from a `www.themoviedb.org/{movie|tv}/{id}` detail page
    /// when `/images/backdrops` returns empty, checking inline `"backdrop_path"`, composite landscape
    /// hero paths (`w1920_and_h800_multi_faces`, `w1066_and_h600_bestv2`, etc.), and landscape `og:image`.
    public static func parseReadOnlyTmdbDetailPageBackdrops(html: String) -> [[String: Any]] {
        guard !html.isEmpty else { return [] }
        let fullRange = NSRange(html.startIndex..., in: html)
        var seen = Set<String>()
        var entries: [[String: Any]] = []

        func appendBackdrop(rawPath: String, width: Int, height: Int) {
            let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return }
            let lower = trimmed.lowercased()
            guard !lower.hasSuffix(".svg") else { return }
            guard width > 0, height > 0, Double(width) >= Double(height) * 1.35 else { return }
            let normalizedPath = trimmed.hasPrefix("/") ? trimmed : "/\(trimmed)"
            guard seen.insert(normalizedPath).inserted else { return }
            entries.append([
                "file_path": normalizedPath,
                "iso_639_1": NSNull(),
                "width": width,
                "height": height,
                "aspect_ratio": Double(width) / Double(height),
                "vote_average": 5.0,
                "vote_count": 1,
            ])
        }

        // 1. Inline JSON `"backdrop_path": "/..."`
        for match in webJsonBackdropPathRegex.matches(in: html, range: fullRange) {
            if let pathRange = Range(match.range(at: 1), in: html) {
                appendBackdrop(rawPath: String(html[pathRange]), width: 1920, height: 1080)
            }
        }

        // 2. Composite landscape backdrop paths such as `w1920_and_h800_multi_faces` / `w1066_and_h600_bestv2`
        for match in webImageFilePathRegex.matches(in: html, range: fullRange) {
            guard let sizeRange = Range(match.range(at: 1), in: html),
                  let fileRange = Range(match.range(at: 2), in: html)
            else {
                continue
            }
            let sizeBucket = String(html[sizeRange]).lowercased()
            guard let (w, h) = parseCompositeSizeBucketDimensions(sizeBucket),
                  Double(w) >= Double(h) * 1.35
            else {
                continue
            }
            appendBackdrop(rawPath: "/\(html[fileRange])", width: w, height: h)
        }

        // 3. Landscape `og:image` meta tag fallback (rejects portrait sizes like w300_and_h450 / w500)
        for match in webOgImageMetaRegex.matches(in: html, range: fullRange) {
            let capRange = match.range(at: 1).location != NSNotFound
                ? match.range(at: 1)
                : match.range(at: 2)
            guard let contentRange = Range(capRange, in: html) else { continue }
            let contentUrl = decodeBasicHtmlEntities(String(html[contentRange]))
            let contentNsRange = NSRange(contentUrl.startIndex..., in: contentUrl)
            guard let imgMatch = webImageFilePathRegex.firstMatch(in: contentUrl, range: contentNsRange),
                  let sizeRange = Range(imgMatch.range(at: 1), in: contentUrl),
                  let fileRange = Range(imgMatch.range(at: 2), in: contentUrl)
            else {
                continue
            }
            let sizeBucket = String(contentUrl[sizeRange]).lowercased()
            if let (w, h) = parseCompositeSizeBucketDimensions(sizeBucket) {
                if Double(w) >= Double(h) * 1.35 {
                    appendBackdrop(rawPath: "/\(contentUrl[fileRange])", width: w, height: h)
                }
            } else if sizeBucket == "w1280" || sizeBucket == "original" || sizeBucket == "w780" {
                appendBackdrop(rawPath: "/\(contentUrl[fileRange])", width: 1920, height: 1080)
            }
        }

        return entries
    }

    private static func parseCompositeSizeBucketDimensions(_ sizeBucket: String) -> (Int, Int)? {
        let range = NSRange(sizeBucket.startIndex..., in: sizeBucket)
        guard let match = webCompositeSizeRegex.firstMatch(in: sizeBucket, range: range),
              let wRange = Range(match.range(at: 1), in: sizeBucket),
              let hRange = Range(match.range(at: 2), in: sizeBucket),
              let w = Int(sizeBucket[wRange]),
              let h = Int(sizeBucket[hRange]),
              w >= 100, h >= 40, w <= 8192, h <= 8192
        else {
            return nil
        }
        return (w, h)
    }

    private static func extractReadOnlyImageLanguage(
        from snippet: String
    ) -> (iso639: String?, iso3166: String?) {
        let range = NSRange(snippet.startIndex..., in: snippet)

        if let optMatch = webSelectedOptionRegex.firstMatch(in: snippet, range: range) {
            let capRange = optMatch.range(at: 1).location != NSNotFound
                ? optMatch.range(at: 1)
                : optMatch.range(at: 2)
            if let swiftRange = Range(capRange, in: snippet) {
                return mapLanguageTag(String(snippet[swiftRange]))
            }
        }

        if let attrMatch = webDataLangAttrRegex.firstMatch(in: snippet, range: range),
           let swiftRange = Range(attrMatch.range(at: 1), in: snippet)
        {
            return mapLanguageTag(String(snippet[swiftRange]))
        }

        let plainLower = decodeBasicHtmlEntities(stripWebHtmlTags(snippet)).lowercased()
        if plainLower.contains("no language") || plainLower.contains("无语言") {
            return (nil, nil)
        }
        if plainLower.contains("zh-cn") || plainLower.contains("zh_cn") || plainLower.contains("简体中文") {
            return ("zh", "CN")
        }
        if plainLower.contains("zh-sg") || plainLower.contains("zh_sg") {
            return ("zh", "SG")
        }
        if plainLower.contains("zh-tw") || plainLower.contains("zh_tw") || plainLower.contains("繁体中文") {
            return ("zh", "TW")
        }
        if plainLower.contains("zh-hk") || plainLower.contains("zh_hk") || plainLower.contains("cantonese") || plainLower.contains("粤语") {
            return ("zh", "HK")
        }
        if plainLower.contains("chinese") || plainLower.contains("mandarin") || plainLower.contains("中文") {
            return ("zh", nil)
        }
        if plainLower.contains("english") || plainLower.contains("英语") {
            return ("en", nil)
        }
        if plainLower.contains("japanese") || plainLower.contains("日语") {
            return ("ja", nil)
        }
        if plainLower.contains("korean") || plainLower.contains("韩语") {
            return ("ko", nil)
        }

        let plainRange = NSRange(plainLower.startIndex..., in: plainLower)
        if let tokenMatch = webIsoWordTokenRegex.firstMatch(in: plainLower, range: plainRange),
           let tokenRange = Range(tokenMatch.range(at: 1), in: plainLower)
        {
            return mapLanguageTag(String(plainLower[tokenRange]))
        }
        return (nil, nil)
    }

    private static func mapLanguageTag(_ raw: String) -> (iso639: String?, iso3166: String?) {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.isEmpty || cleaned == "xx" || cleaned == "null" || cleaned == "none"
            || cleaned == "no language" || cleaned == "无语言"
        {
            return (nil, nil)
        }
        if cleaned == "zh-cn" || cleaned == "zh_cn" || cleaned == "cn" {
            return ("zh", "CN")
        }
        if cleaned == "zh-sg" || cleaned == "zh_sg" {
            return ("zh", "SG")
        }
        if cleaned == "zh-tw" || cleaned == "zh_tw" || cleaned == "tw" {
            return ("zh", "TW")
        }
        if cleaned == "zh-hk" || cleaned == "zh_hk" || cleaned == "hk" || cleaned == "yue" {
            return ("zh", "HK")
        }
        if cleaned == "zh" || cleaned.hasPrefix("zh-") || cleaned == "chinese" || cleaned == "mandarin" {
            return ("zh", nil)
        }
        if cleaned == "en" || cleaned.hasPrefix("en-") || cleaned == "english" {
            return ("en", nil)
        }
        if cleaned == "ja" || cleaned.hasPrefix("ja-") || cleaned == "japanese" {
            return ("ja", nil)
        }
        if cleaned == "ko" || cleaned.hasPrefix("ko-") || cleaned == "korean" {
            return ("ko", nil)
        }
        if cleaned.count == 2 && cleaned.allSatisfy({ $0.isASCII && $0.isLetter }) {
            return (cleaned, nil)
        }
        return (nil, nil)
    }

    private static func extractReadOnlyImageDimensions(from snippet: String) -> (Int, Int)? {
        let range = NSRange(snippet.startIndex..., in: snippet)
        for match in webDimensionRegex.matches(in: snippet, range: range) {
            if let wRange = Range(match.range(at: 1), in: snippet),
               let hRange = Range(match.range(at: 2), in: snippet),
               let w = Int(snippet[wRange]),
               let h = Int(snippet[hRange]),
               w >= 100, h >= 40, w <= 8192, h <= 8192
            {
                return (w, h)
            }
        }
        return nil
    }

    private static func makeOfficialWebUrl(
        path: String,
        queryItems: [URLQueryItem]? = nil
    ) -> URL? {
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = officialWebHost
        comps.path = path.hasPrefix("/") ? path : "/\(path)"
        if let queryItems = queryItems, !queryItems.isEmpty {
            comps.queryItems = queryItems
        }
        return comps.url
    }

    private static func stripWebHtmlTags(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        return webHtmlTagRegex.stringByReplacingMatches(
            in: raw,
            range: NSRange(raw.startIndex..., in: raw),
            withTemplate: " "
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func decodeBasicHtmlEntities(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private func readSharedImagesCache(forKey key: String) -> Data? {
        let now = Date()
        lock.lock()
        defer { lock.unlock() }
        guard let entry = imagesJsonCache[key] else { return nil }
        if now.timeIntervalSince(entry.storedAt) >= Self.sharedImagesCacheTtlSeconds {
            imagesJsonCache.removeValue(forKey: key)
            imagesJsonCacheOrder.removeAll { $0 == key }
            return nil
        }
        imagesJsonCacheOrder.removeAll { $0 == key }
        imagesJsonCacheOrder.append(key)
        return entry.data
    }

    private func writeSharedImagesCache(_ data: Data, forKey key: String) {
        let now = Date()
        lock.lock()
        defer { lock.unlock() }
        imagesJsonCache[key] = CachedImagesJsonEntry(data: data, storedAt: now)
        imagesJsonCacheOrder.removeAll { $0 == key }
        imagesJsonCacheOrder.append(key)
        while imagesJsonCacheOrder.count > Self.sharedImagesCacheLimit {
            let oldest = imagesJsonCacheOrder.removeFirst()
            imagesJsonCache.removeValue(forKey: oldest)
        }
    }

    private func removeInFlightImagesTask(forKey key: String, entry: CoalescedTaskEntry<Data>) {
        lock.lock()
        if let existing = inFlightImagesTasks[key], existing === entry {
            inFlightImagesTasks.removeValue(forKey: key)
        }
        lock.unlock()
    }

    /// Pure, deterministic selector for clean textless TMDB key-art (`posters` & `backdrops`)
    /// with V25 Poster-First Anti-Still & Bayesian popularity matching (`HeroArtworkAspectBucket` + logarithmic crop loss):
    /// - When `targetAspectRatio` is `nil`: preserves strict legacy orientation gating (`.portrait` -> `posters[]`
    ///   ONLY; `.landscape` -> `backdrops[]` with `aspect >= 1.35` ONLY).
    /// - When `targetAspectRatio` is provided:
    ///   - `.portrait` (`< 0.82`): selects from `posters[]` scored by `abs(log(imgAspect / targetAspect))`.
    ///   - `.nearSquare` (`0.82...1.22`, e.g. Duo outer/inner portrait `0.90–0.98`, Book detail `1.10`): strictly
    ///     evaluates `posters[]` FIRST by logarithmic aspect fit (NEVER mixing `backdrops[]` ahead of or alongside
    ///     `posters[]`), falling back to `backdrops[]` ONLY when `posters[]` yields zero valid candidates.
    ///   - `.landscape` (`> 1.22`, e.g. iPad portrait `1.46`, Tabletop `1.47`, landscape stages): selects from
    ///     `backdrops[]` (`aspect >= 1.25`) scored by `abs(log(imgAspect / targetAspect))` + Bayesian `vote_count` popularity.
    /// - When `preferPortrait == true && requirePureTextlessPortrait == true`: ONLY selects entries
    ///   in `posters[]` where `iso_639_1` is `nil`/`NSNull`/empty (pure textless) AND
    ///   `Double(height) >= Double(width) * 1.12` (never returns text-bearing posters or landscape stills).
    public static func selectBestTextlessKeyArtPath(
        fromImagesJson root: [String: Any],
        preferPortrait: Bool,
        requirePureTextlessPortrait: Bool = false,
        preferAnime: Bool = false,
        targetAspectRatio: Double? = nil
    ) -> String? {
        let rawPosters = (root["posters"] as? [[String: Any]]) ?? []
        let rawBackdrops = (root["backdrops"] as? [[String: Any]]) ?? []
        let officialPosterPath = (root["_marco_official_poster_path"] as? String)
        let officialBackdropPath = (root["_marco_official_backdrop_path"] as? String)

        let hasExplicitAspect = (targetAspectRatio != nil && targetAspectRatio!.isFinite && targetAspectRatio! > 0.0)
        let resolvedBucket: HeroArtworkAspectBucket = hasExplicitAspect
            ? HeroArtworkAspectBucket.classify(aspectRatio: targetAspectRatio!)
            : (preferPortrait ? .portrait : .landscape)
        let resolvedTargetAspect: Double = hasExplicitAspect
            ? min(max(targetAspectRatio!, 0.25), 4.0)
            : (preferPortrait ? (2.0 / 3.0) : (16.0 / 9.0))

        if preferPortrait && requirePureTextlessPortrait {
            let posterCandidates = extractKeyArtCandidates(
                from: rawPosters,
                isBackdrop: false,
                targetAspect: resolvedTargetAspect,
                allowNearSquareRange: false,
                minLandscapeAspect: 1.35,
                officialMainPath: officialPosterPath
            )
            let strictTextlessPosters = posterCandidates.filter { $0.isTextless && $0.isStrictPortraitAspect }
            return pickHighestQualityCandidate(in: strictTextlessPosters)?.filePath
        }

        switch resolvedBucket {
        case .portrait:
            let posterCandidates = extractKeyArtCandidates(
                from: rawPosters,
                isBackdrop: false,
                targetAspect: resolvedTargetAspect,
                allowNearSquareRange: false,
                minLandscapeAspect: 1.35,
                officialMainPath: officialPosterPath
            )
            let textlessPosters = posterCandidates.filter { $0.isTextless }
            let taggedPosters = posterCandidates.filter { !$0.isTextless }
            if preferAnime {
                return pickBestAnimeCandidate(in: posterCandidates)?.filePath
            }
            let hasVerifiedTextless = textlessPosters.contains { $0.voteCount > 0 || $0.isOfficialMain }
            if hasVerifiedTextless, let best = pickHighestQualityCandidate(in: textlessPosters) {
                return best.filePath
            }
            // Anti-actor-solo protection: when ALL textless posters have 0 votes (frequently fan-uploaded
            // single-actor character posters on Asian TV dramas), prefer TMDB's official main poster or
            // a multi-vote official poster before falling back to unvoted textless uploads.
            let verifiedOfficialTagged = taggedPosters.filter { $0.isOfficialMain || $0.voteCount >= 3 }
            if let bestOfficial = pickBestTaggedCandidate(in: verifiedOfficialTagged) {
                return bestOfficial.filePath
            }
            if let best = pickHighestQualityCandidate(in: textlessPosters) {
                return best.filePath
            }
            if let best = pickBestTaggedCandidate(in: taggedPosters) {
                return best.filePath
            }
            return nil

        case .nearSquare:
            // V25 Poster-First Anti-Still: NEVER mix `rawBackdrops` ahead of (or alongside) `rawPosters`.
            // Evaluate `rawPosters` first by logarithmic aspect fit, falling back to `rawBackdrops`
            // ONLY when `rawPosters` yields zero valid candidates.
            let posterCandidates = extractKeyArtCandidates(
                from: rawPosters,
                isBackdrop: false,
                targetAspect: resolvedTargetAspect,
                allowNearSquareRange: true,
                minLandscapeAspect: 1.25,
                officialMainPath: officialPosterPath
            )
            if !posterCandidates.isEmpty {
                let textlessPosters = posterCandidates.filter { $0.isTextless }
                let taggedPosters = posterCandidates.filter { !$0.isTextless }
                if preferAnime {
                    return pickBestAnimeCandidate(in: posterCandidates)?.filePath
                }
                let hasVerifiedTextless = textlessPosters.contains { $0.voteCount > 0 || $0.isOfficialMain }
                if hasVerifiedTextless, let best = pickHighestQualityCandidate(in: textlessPosters) {
                    return best.filePath
                }
                let verifiedOfficialTagged = taggedPosters.filter { $0.isOfficialMain || $0.voteCount >= 3 }
                if let bestOfficial = pickBestTaggedCandidate(in: verifiedOfficialTagged) {
                    return bestOfficial.filePath
                }
                if let best = pickHighestQualityCandidate(in: textlessPosters) {
                    return best.filePath
                }
                if let best = pickBestTaggedCandidate(in: taggedPosters) {
                    return best.filePath
                }
            }

            let fallbackBackdropCandidates = extractKeyArtCandidates(
                from: rawBackdrops,
                isBackdrop: true,
                targetAspect: resolvedTargetAspect,
                allowNearSquareRange: true,
                minLandscapeAspect: 1.25,
                officialMainPath: officialBackdropPath
            )
            let textlessBackdrops = fallbackBackdropCandidates.filter { $0.isTextless }
            let taggedBackdrops = fallbackBackdropCandidates.filter { !$0.isTextless }
            if preferAnime {
                return pickBestAnimeCandidate(in: fallbackBackdropCandidates)?.filePath
            }
            if let best = pickHighestQualityCandidate(in: textlessBackdrops) {
                return best.filePath
            }
            if let best = pickBestTaggedCandidate(in: taggedBackdrops) {
                return best.filePath
            }
            return nil

        case .landscape:
            let minLandscape = hasExplicitAspect ? 1.25 : 1.35
            let backdropCandidates = extractKeyArtCandidates(
                from: rawBackdrops,
                isBackdrop: true,
                targetAspect: resolvedTargetAspect,
                allowNearSquareRange: false,
                minLandscapeAspect: minLandscape,
                officialMainPath: officialBackdropPath
            )
            let textlessBackdrops = backdropCandidates.filter { $0.isTextless }
            let taggedBackdrops = backdropCandidates.filter { !$0.isTextless }
            if let best = pickHighestQualityCandidate(in: textlessBackdrops) {
                return best.filePath
            }
            if preferAnime {
                return pickBestAnimeCandidate(in: taggedBackdrops)?.filePath
            }
            if let best = pickBestTaggedCandidate(in: taggedBackdrops) {
                return best.filePath
            }
            return nil
        }
    }

    /// Queries TMDB `/3/search/multi` + `/3/{movie|tv}/{id}/images?include_image_language=zh,cn,null,en,ja`
    /// (or built-in read-only web fallback / keyless custom mirror when `apiKey` is empty)
    /// via the shared `/images` cache and returns a `/t/p/<preferredImageSize>` clean textless key-art URL
    /// (mirror-rewritten when configured). Immediately returns `nil` in 0ms when either `.api`/`.image`
    /// circuit is open (and no custom mirror overrides it).
    public func fetchTmdbCleanTextlessKeyArtUrl(
        title: String,
        year: String? = nil,
        preferPortrait: Bool = true,
        requirePureTextlessPortrait: Bool = false,
        preferredImageSize: TmdbImageSize = .hero,
        apiKey: String,
        session: URLSession,
        storage: IOSStorageManager = .shared,
        preferAnime: Bool = false,
        targetAspectRatio: Double? = nil
    ) async -> String? {
        if Task.isCancelled { return nil }
        let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let canUseKeyless = hasCustomApiMirror(storage: storage) || supportsReadOnlyFallback
        guard (!trimmedKey.isEmpty || canUseKeyless),
              canAttemptApi(storage: storage),
              isImageLikelyReachable(storage: storage)
        else {
            return nil
        }

        guard let imagesRoot = await fetchSharedImagesJson(
            title: title,
            year: year,
            apiKey: trimmedKey,
            session: session,
            storage: storage,
            preferAnime: preferAnime
        ), !Task.isCancelled else {
            return nil
        }

        guard let filePath = Self.selectBestTextlessKeyArtPath(
            fromImagesJson: imagesRoot,
            preferPortrait: preferPortrait,
            requirePureTextlessPortrait: requirePureTextlessPortrait,
            preferAnime: preferAnime,
            targetAspectRatio: targetAspectRatio
        ) else {
            return nil
        }

        let normalizedPath = filePath.hasPrefix("/") ? filePath : "/\(filePath)"
        let rawHeroUrl = "\(Self.officialImageBaseUrl)/t/p/\(preferredImageSize.rawValue)\(normalizedPath)"
        let normalizedUrl = normalizeTmdbImageUrl(rawHeroUrl, preferredSize: preferredImageSize, storage: storage)
        return normalizedUrl.isEmpty ? nil : normalizedUrl
    }

    private struct KeyArtCandidate {
        let filePath: String
        let language: String?
        let isTextless: Bool
        let isStrictPortraitAspect: Bool
        let width: Int
        let voteCount: Int
        let isOfficialMain: Bool
        let qualityScore: Double
        let index: Int
    }

    private struct MultiSearchMatch {
        let mediaType: String
        let id: Int
        let originalLanguage: String
        let originCountries: [String]
        let genreIds: [Int]
        let matchedTitle: String
        let originalTitle: String
        let posterPath: String
        let backdropPath: String
    }

    private static func normalizedIso639Language(_ raw: Any?) -> String? {
        guard let raw = raw, !(raw is NSNull) else { return nil }
        guard let str = raw as? String else { return nil }
        let cleaned = str.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cleaned.isEmpty || cleaned == "xx" || cleaned == "null" {
            return nil
        }
        return cleaned
    }

    private static func keyArtLanguageFallbackRank(_ language: String?) -> Int {
        guard let lang = language else { return 0 }
        if lang == "zh" || lang == "cn" || lang == "tw" || lang.hasPrefix("zh-") {
            return 3
        }
        if lang == "en" || lang.hasPrefix("en-") {
            return 2
        }
        return 1
    }

    /// Anime key-art language rank: `zh/zh-*/cn` (4) > `ja/ja-*` (3) > `null/xx`/textless (2) > `en/en-*` (1) > other (0).
    private static func animeKeyArtLanguageRank(_ language: String?) -> Int {
        guard let lang = language else { return 2 }
        if lang == "zh" || lang == "cn" || lang == "tw" || lang == "hk" || lang == "yue" || lang.hasPrefix("zh-") {
            return 4
        }
        if lang == "ja" || lang.hasPrefix("ja-") {
            return 3
        }
        if lang == "en" || lang.hasPrefix("en-") {
            return 1
        }
        return 0
    }

    /// Bayesian popularity score for TMDB key-art (`posters[]` / `backdrops[]`) combining
    /// shrunk rating (`m = 6.0`, `prior = 5.0`) with logarithmic `vote_count` volume weight so
    /// high-vote official 1080p key-art beats 0-vote and 1-vote `10.0` 4K random stills.
    public static func tmdbKeyArtBayesianPopularityScore(
        voteAverage: Double,
        voteCount: Int
    ) -> Double {
        let v = Double(max(0, voteCount))
        let r = min(max(voteAverage.isFinite ? voteAverage : 0.0, 0.0), 10.0)
        if v <= 0.0 {
            return r * 0.4
        }
        let m = 6.0
        let prior = 5.0
        let bayesianRating = (v / (v + m)) * r + (m / (v + m)) * prior
        let voteVolumeBonus = min(log10(v + 1.0) * 16.0, 30.0)
        return bayesianRating * 2.2 + voteVolumeBonus
    }

    private static func extractKeyArtCandidates(
        from entries: [[String: Any]],
        isBackdrop: Bool,
        targetAspect: Double,
        allowNearSquareRange: Bool,
        minLandscapeAspect: Double,
        officialMainPath: String? = nil
    ) -> [KeyArtCandidate] {
        let pixelCap: Double = 4_000_000.0
        let normalizedOfficialMain: String? = {
            guard let raw = officialMainPath?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty
            else { return nil }
            return raw.hasPrefix("/") ? raw : "/\(raw)"
        }()
        var seen = Set<String>()
        var out: [KeyArtCandidate] = []

        for (idx, entry) in entries.enumerated() {
            guard let rawPath = entry["file_path"] as? String else { continue }
            let trimmedPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedPath.isEmpty else { continue }
            let lowerPath = trimmedPath.lowercased()
            guard !lowerPath.hasSuffix(".svg") else { continue }

            let normalizedPath = trimmedPath.hasPrefix("/") ? trimmedPath : "/\(trimmedPath)"
            guard seen.insert(normalizedPath).inserted else { continue }

            let lang = normalizedIso639Language(entry["iso_639_1"])
            let isTextless = (lang == nil)

            let width = max(0, (entry["width"] as? NSNumber)?.intValue ?? 0)
            let height = max(0, (entry["height"] as? NSNumber)?.intValue ?? 0)
            let explicitAspect = (entry["aspect_ratio"] as? NSNumber)?.doubleValue ?? 0.0

            let computedAspect: Double
            if explicitAspect > 0.0 {
                computedAspect = explicitAspect
            } else if width > 0 && height > 0 {
                computedAspect = Double(width) / Double(height)
            } else {
                computedAspect = 0.0
            }

            if allowNearSquareRange {
                if computedAspect > 0.0 {
                    guard computedAspect >= 0.55 && computedAspect <= 2.0 else { continue }
                }
            } else if isBackdrop {
                if width > 0 && height > 0 {
                    guard Double(width) >= Double(height) * minLandscapeAspect else { continue }
                } else if explicitAspect > 0.0 {
                    guard explicitAspect >= minLandscapeAspect else { continue }
                }
            } else {
                if width > 0 && height > 0 {
                    guard height > width else { continue }
                } else if explicitAspect > 0.0 {
                    guard explicitAspect < 1.0 else { continue }
                }
            }

            let isStrictPortraitAspect: Bool
            if isBackdrop {
                isStrictPortraitAspect = false
            } else if width > 0 && height > 0 {
                isStrictPortraitAspect = Double(height) >= Double(width) * 1.12
            } else if explicitAspect > 0.0 {
                isStrictPortraitAspect = (1.0 / explicitAspect) >= 1.12
            } else {
                isStrictPortraitAspect = false
            }

            let pixels = Double(width) * Double(height)
            let cappedPixels = min(pixels, pixelCap)
            let resolutionScore: Double = (cappedPixels / pixelCap) * 22.0

            let aspectScore: Double
            if computedAspect > 0.0 {
                let cropLoss = HeroArtworkAspectBucket.logarithmicCropLoss(
                    imageAspect: computedAspect,
                    targetAspect: targetAspect
                )
                aspectScore = max(0.0, 55.0 - cropLoss * 75.0)
            } else {
                aspectScore = 0.0
            }

            let rawVoteAvg = (entry["vote_average"] as? NSNumber)?.doubleValue ?? 0.0
            let rawVoteCount = max(0, (entry["vote_count"] as? NSNumber)?.intValue ?? 0)
            let voteScore = tmdbKeyArtBayesianPopularityScore(
                voteAverage: rawVoteAvg,
                voteCount: rawVoteCount
            )
            let isOfficialMain = (normalizedOfficialMain != nil && normalizedPath == normalizedOfficialMain)
            let officialMainBonus: Double = isOfficialMain ? 18.0 : 0.0

            let qualityScore = resolutionScore + aspectScore + voteScore + officialMainBonus
            out.append(
                KeyArtCandidate(
                    filePath: normalizedPath,
                    language: lang,
                    isTextless: isTextless,
                    isStrictPortraitAspect: isStrictPortraitAspect,
                    width: width,
                    voteCount: rawVoteCount,
                    isOfficialMain: isOfficialMain,
                    qualityScore: qualityScore,
                    index: idx
                )
            )
        }
        return out
    }

    private static func pickHighestQualityCandidate(in candidates: [KeyArtCandidate]) -> KeyArtCandidate? {
        candidates.min { lhs, rhs in
            if lhs.qualityScore != rhs.qualityScore {
                return lhs.qualityScore > rhs.qualityScore
            }
            if lhs.width != rhs.width {
                return lhs.width > rhs.width
            }
            return lhs.index < rhs.index
        }
    }

    private static func pickBestTaggedCandidate(in candidates: [KeyArtCandidate]) -> KeyArtCandidate? {
        candidates.min { lhs, rhs in
            let lhsRank = keyArtLanguageFallbackRank(lhs.language)
            let rhsRank = keyArtLanguageFallbackRank(rhs.language)
            if lhsRank != rhsRank {
                return lhsRank > rhsRank
            }
            if lhs.qualityScore != rhs.qualityScore {
                return lhs.qualityScore > rhs.qualityScore
            }
            if lhs.width != rhs.width {
                return lhs.width > rhs.width
            }
            return lhs.index < rhs.index
        }
    }

    private static func pickBestAnimeCandidate(in candidates: [KeyArtCandidate]) -> KeyArtCandidate? {
        candidates.min { lhs, rhs in
            let lhsRank = animeKeyArtLanguageRank(lhs.language)
            let rhsRank = animeKeyArtLanguageRank(rhs.language)
            if lhsRank != rhsRank {
                return lhsRank > rhsRank
            }
            if lhs.qualityScore != rhs.qualityScore {
                return lhs.qualityScore > rhs.qualityScore
            }
            if lhs.width != rhs.width {
                return lhs.width > rhs.width
            }
            return lhs.index < rhs.index
        }
    }

    private static func pickBestMultiSearchMatch(
        from data: Data,
        title: String,
        year: String?,
        preferAnime: Bool = false
    ) -> MultiSearchMatch? {
        guard let decoded = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let results = decoded["results"] as? [[String: Any]]
        else {
            return nil
        }

        let targetYear = extractFourDigitYear(year)
        var best: (match: MultiSearchMatch, score: Double)?

        for (idx, item) in results.enumerated() {
            let mediaType = ((item["media_type"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
            guard mediaType == "movie" || mediaType == "tv",
                  let id = (item["id"] as? NSNumber)?.intValue,
                  id > 0
            else {
                continue
            }

            let candidateTitles = [
                item["title"] as? String,
                item["name"] as? String,
                item["original_title"] as? String,
                item["original_name"] as? String,
            ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }

            var titleScore = 0
            for candTitle in candidateTitles {
                let score = CuratedDiscoveryService.titleMatchScore(
                    targetTitle: title,
                    candidateTitle: candTitle
                )
                if score > titleScore {
                    titleScore = score
                }
            }

            let rawDate = (item["release_date"] as? String) ?? (item["first_air_date"] as? String)
            let candYear = extractFourDigitYear(rawDate)
            var yearBonus = 0.0
            if let ty = targetYear, let cy = candYear {
                let delta = abs(cy - ty)
                if delta == 0 {
                    yearBonus = 50.0
                } else if delta == 1 {
                    yearBonus = 15.0
                } else if delta > 2 {
                    if titleScore == 0 {
                        continue
                    }
                    yearBonus = -25.0
                }
            }

            let genreIds: [Int] = ((item["genre_ids"] as? [NSNumber]) ?? []).map(\.intValue)
            let animeGenreBonus: Double
            if preferAnime && genreIds.contains(16) {
                animeGenreBonus = titleScore > 0 ? 35.0 : 5.0
            } else {
                animeGenreBonus = 0.0
            }

            let popularity = max(0.0, (item["popularity"] as? NSNumber)?.doubleValue ?? 0.0)
            let popularityBonus = min(popularity, 200.0) * 0.05
            let orderBonus = max(0.0, 4.0 - Double(idx) * 0.4)
            let totalScore = Double(titleScore) + yearBonus + animeGenreBonus + popularityBonus + orderBonus

            if best == nil || totalScore > best!.score {
                let origLang = ((item["original_language"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                let originCountries = ((item["origin_country"] as? [String]) ?? [])
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
                    .filter { !$0.isEmpty }
                let origTitle = (
                    (item["original_title"] as? String)
                        ?? (item["original_name"] as? String)
                        ?? ""
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                let matchedTitle = (
                    (item["title"] as? String)
                        ?? (item["name"] as? String)
                        ?? origTitle
                ).trimmingCharacters(in: .whitespacesAndNewlines)
                let rawPoster = ((item["poster_path"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedPoster = rawPoster.isEmpty
                    ? ""
                    : (rawPoster.hasPrefix("/") ? rawPoster : "/\(rawPoster)")
                let rawBackdrop = ((item["backdrop_path"] as? String) ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let normalizedBackdrop = rawBackdrop.isEmpty
                    ? ""
                    : (rawBackdrop.hasPrefix("/") ? rawBackdrop : "/\(rawBackdrop)")
                let match = MultiSearchMatch(
                    mediaType: mediaType,
                    id: id,
                    originalLanguage: origLang,
                    originCountries: originCountries,
                    genreIds: genreIds,
                    matchedTitle: matchedTitle,
                    originalTitle: origTitle,
                    posterPath: normalizedPoster,
                    backdropPath: normalizedBackdrop
                )
                best = (match, totalScore)
            }
        }

        return best?.match
    }

    private static func extractFourDigitYear(_ raw: String?) -> Int? {
        guard let raw = raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(trimmed)
        guard chars.count >= 4 else { return nil }
        var i = 0
        while i + 3 < chars.count {
            if chars[i].isASCII && chars[i].isNumber,
               chars[i + 1].isASCII && chars[i + 1].isNumber,
               chars[i + 2].isASCII && chars[i + 2].isNumber,
               chars[i + 3].isASCII && chars[i + 3].isNumber
            {
                let yearStr = String(chars[i...(i + 3)])
                if let parsed = Int(yearStr), (1900...2099).contains(parsed) {
                    return parsed
                }
            }
            i += 1
        }
        return nil
    }

    // MARK: - Private Network & Path Monitor Helpers

    private func ensurePathMonitorStarted() {
        guard enablePathMonitor else { return }
        lock.lock()
        if pathMonitorStarted {
            lock.unlock()
            return
        }
        pathMonitorStarted = true
        let monitor = NWPathMonitor()
        pathMonitor = monitor
        lock.unlock()

        monitor.pathUpdateHandler = { [weak self] path in
            self?.handleNetworkPathUpdate(path)
        }
        monitor.start(queue: pathMonitorQueue)
    }

    private func handleNetworkPathUpdate(_ path: NWPath) {
        let fingerprint = Self.pathFingerprint(for: path)
        lock.lock()
        guard let previous = lastPathFingerprint else {
            // Ignore first initial path callback.
            lastPathFingerprint = fingerprint
            lock.unlock()
            return
        }
        if previous != fingerprint {
            lastPathFingerprint = fingerprint
            apiCircuitOpenUntil = nil
            imageCircuitOpenUntil = nil
            apiConsecutiveFailures = 0
            imageConsecutiveFailures = 0
            lastApiSuccessAt = nil
        }
        lock.unlock()
    }

    private static func makeBackupApiUrl(from originalUrl: URL) -> URL? {
        guard var comps = URLComponents(url: originalUrl, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.scheme = "https"
        comps.host = officialApiBackupHost
        return comps.url
    }

    private static func makeBackupImageUrl(from originalUrl: URL) -> URL? {
        guard var comps = URLComponents(url: originalUrl, resolvingAgainstBaseURL: false) else {
            return nil
        }
        comps.scheme = "https"
        comps.host = officialImageBackupHost
        return comps.url
    }

    private static func isFallbackEligibleError(_ error: Error) -> Bool {
        if error is CancellationError { return false }
        if ResilientHttpClient.isDnsResolutionError(error) {
            return true
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .cancelled, .notConnectedToInternet:
                return false
            case .timedOut,
                 .cannotConnectToHost,
                 .networkConnectionLost,
                 .cannotFindHost,
                 .dnsLookupFailed,
                 .secureConnectionFailed,
                 .serverCertificateHasBadDate,
                 .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot,
                 .serverCertificateNotYetValid,
                 .clientCertificateRejected,
                 .clientCertificateRequired,
                 .cannotLoadFromNetwork:
                return true
            default:
                return false
            }
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorCancelled, NSURLErrorNotConnectedToInternet:
                return false
            case NSURLErrorTimedOut,
                 NSURLErrorCannotConnectToHost,
                 NSURLErrorNetworkConnectionLost,
                 NSURLErrorCannotFindHost,
                 NSURLErrorDNSLookupFailed,
                 NSURLErrorSecureConnectionFailed,
                 NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid,
                 NSURLErrorClientCertificateRejected,
                 NSURLErrorClientCertificateRequired,
                 NSURLErrorCannotLoadFromNetwork:
                return true
            default:
                return false
            }
        }
        return false
    }

    private static func pathFingerprint(for path: NWPath) -> String {
        let statusTag: String
        switch path.status {
        case .satisfied:
            statusTag = "satisfied"
        case .unsatisfied:
            statusTag = "unsatisfied"
        case .requiresConnection:
            statusTag = "requiresConnection"
        @unknown default:
            statusTag = "unknown"
        }
        let interfaces = path.availableInterfaces
            .map { "\($0.name):\($0.type)" }
            .sorted()
            .joined(separator: ",")
        return "\(statusTag)|\(interfaces)|exp:\(path.isExpensive)"
    }

    private func shouldAttemptDohFallback(for session: URLSession) -> Bool {
        if allowDohFallbackWithCustomProtocol {
            return true
        }
        return !Self.hasCustomProtocolClasses(session)
    }

    private static func hasCustomProtocolClasses(_ session: URLSession) -> Bool {
        guard let classes = session.configuration.protocolClasses, !classes.isEmpty else {
            return false
        }
        for cls in classes {
            let name = NSStringFromClass(cls)
            if !name.hasPrefix("NS")
                && !name.hasPrefix("_NS")
                && !name.hasPrefix("CF")
                && !name.hasPrefix("_CF")
            {
                return true
            }
        }
        return false
    }

    private func fetchViaDohFallback(
        request: URLRequest,
        host: String,
        connectTimeoutSeconds: TimeInterval
    ) async -> (Data, HTTPURLResponse)? {
        guard !Task.isCancelled else { return nil }
        let resolver = self.dohResolver
        // Step 1: DoH resolution has its own independent bounded 1.5s cap (`DohResolver.dohOnlyTotalCapSeconds`).
        let ips = await resolver.resolveViaDohOnly(host: host)
        guard !ips.isEmpty, !Task.isCancelled else { return nil }

        // Step 2: Direct-IP TLS/HTTP fetch gets its full dedicated connect/read timeout budget.
        let timeoutNs = UInt64(max(0.2, connectTimeoutSeconds) * 1_000_000_000)
        return await withTaskGroup(of: (Data, HTTPURLResponse)?.self) { group in
            group.addTask {
                try? await resolver.fetchOverResolvedIp(
                    request: request,
                    ips: ips,
                    timeoutSeconds: connectTimeoutSeconds
                )
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNs)
                return nil
            }
            defer { group.cancelAll() }
            guard let first = await group.next() else { return nil }
            return first
        }
    }

    private static func performTimedRequest(
        _ request: URLRequest,
        session: URLSession,
        timeoutSeconds: TimeInterval
    ) async throws -> (Data, URLResponse) {
        try Task.checkCancellation()
        var timedRequest = request
        timedRequest.timeoutInterval = timeoutSeconds
        let reqCopy = timedRequest
        return try await marcoWithHardTimeout(
            seconds: max(0.1, timeoutSeconds),
            timeoutError: { URLError(.timedOut) }
        ) {
            try await session.marcoData(for: reqCopy)
        }
    }

    /// Normalizes a user-configured TMDB reverse-proxy mirror base URL:
    /// - Auto-prepends `https://` when scheme is omitted (`tmdb.proxy.example` -> `https://tmdb.proxy.example`).
    /// - Strips accidental trailing `/3` (for `.api`) or `/t/p` / `/t/p/<size>` (for `.image`) so callers never
    ///   produce doubled `/3/3/` or `/t/p/t/p/` 404 paths.
    /// - Returns `""` when empty, invalid, or pointing at the official TMDB host itself.
    public static func normalizeMirrorBaseUrl(_ raw: String, for hostKind: TmdbHostKind) -> String {
        let officialBase = (hostKind == .api) ? officialApiBaseUrl : officialImageBaseUrl
        return normalizeMirrorBaseUrl(raw, officialBase: officialBase)
    }

    private static func normalizeMirrorBaseUrl(_ raw: String, officialBase: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        var candidate = trimmed
        if !candidate.contains("://") {
            candidate = "https://\(candidate)"
        }
        guard var comps = URLComponents(string: candidate),
              let scheme = comps.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = comps.host,
              !host.isEmpty
        else {
            return ""
        }

        comps.query = nil
        comps.fragment = nil

        var path = comps.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        let isApiOfficial = officialBase.lowercased() == officialApiBaseUrl
        let isImageOfficial = officialBase.lowercased() == officialImageBaseUrl
        if isApiOfficial {
            let lowerPath = path.lowercased()
            if lowerPath == "/3" {
                path = ""
            } else if lowerPath.hasSuffix("/3") {
                path = String(path.dropLast(2))
            }
        } else if isImageOfficial {
            let lowerPath = path.lowercased()
            if let tpRange = lowerPath.range(of: "/t/p", options: .backwards) {
                let tail = lowerPath[tpRange.upperBound...]
                let isPlainTp = tail.isEmpty
                let isTpWithSize: Bool = {
                    guard tail.hasPrefix("/") else { return false }
                    let seg = tail.dropFirst()
                    return !seg.isEmpty && !seg.contains("/")
                }()
                if isPlainTp || isTpWithSize {
                    let offset = lowerPath.distance(from: lowerPath.startIndex, to: tpRange.lowerBound)
                    let prefixEnd = path.index(path.startIndex, offsetBy: offset)
                    path = String(path[..<prefixEnd])
                }
            }
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }
        comps.path = path

        guard var normalized = comps.url?.absoluteString else { return "" }
        while normalized.hasSuffix("/") {
            normalized.removeLast()
        }
        if normalized.lowercased() == officialBase.lowercased() {
            return ""
        }
        return normalized
    }
}
