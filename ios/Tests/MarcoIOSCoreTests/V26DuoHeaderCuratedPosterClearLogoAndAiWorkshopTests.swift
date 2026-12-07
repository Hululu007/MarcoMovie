// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import CryptoKit
import Foundation
import XCTest
@testable import MarcoIOSCore

#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(CoreText)
import CoreText
#endif
#if canImport(Vision)
import Vision
#endif

// MARK: - Concurrency & Mock Transport Helpers

private final class V26LockedBox<Value>: @unchecked Sendable {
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

private struct V26MockHTTPResponse: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data

    static func json(_ obj: Any, statusCode: Int = 200) -> V26MockHTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        return V26MockHTTPResponse(
            statusCode: statusCode,
            headers: ["Content-Type": "application/json; charset=utf-8"],
            body: data
        )
    }
}

private final class V26MockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let handlerBox = V26LockedBox<(@Sendable (URLRequest) -> V26MockHTTPResponse)?>(nil)

    static func setHandler(_ handler: (@Sendable (URLRequest) -> V26MockHTTPResponse)?) {
        handlerBox.value = handler
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let responseSpec = Self.handlerBox.value?(request) ?? V26MockHTTPResponse(
            statusCode: 404,
            headers: [:],
            body: Data()
        )
        let http = HTTPURLResponse(
            url: url,
            statusCode: responseSpec.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: responseSpec.headers
        )!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: responseSpec.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

// MARK: - V26 Comprehensive Core Regression Suite

final class V26DuoHeaderCuratedPosterClearLogoAndAiWorkshopTests: XCTestCase {

    override func tearDown() {
        V26MockURLProtocol.setHandler(nil)
        super.tearDown()
    }

    private func makeTempDirectory(prefix: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(prefix)_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeMockSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [V26MockURLProtocol.self]
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 20
        return URLSession(configuration: cfg)
    }

    private func makeUnlockedAiEnvironment(
        tempDir: URL,
        session: URLSession? = nil,
        configureModel: Bool = false
    ) throws -> (storage: IOSStorageManager, aiService: AiService) {
        let storage = IOSStorageManager(
            storageDirectory: tempDir,
            keychain: InMemoryKeychainStore()
        )
        if configureModel {
            storage.saveAiConfig(
                AiConfig(
                    enabled: true,
                    authMode: .apiKey,
                    protocolType: .openaiCompatible,
                    baseUrl: "https://ai-v26.marco.test/v1",
                    model: "marco-v26-test",
                    fastModel: "marco-v26-test",
                    subtitleTranslateEnabled: true,
                    subtitleRefinementMode: .alwaysRefine,
                    subtitleDisplayStyle: .bilingualZhTop,
                    autoOverwriteIncompleteSubtitles: true
                )
            )
            try storage.setAiSecret("sk-v26-unit-secret")
        }

        let aiService = AiService(storage: storage, session: session)
        let privateKey = Curve25519.Signing.PrivateKey()
        let publicKeyHex = privateKey.publicKey.rawRepresentation
            .map { String(format: "%02x", $0) }
            .joined()
        aiService.labPasscodePublicKeyHex = publicKeyHex
        let token = try AiLabPasscodeVerifier.signForTesting(
            payload: ["v": 1, "tag": "v26-unit", "plat": "ios", "exp_oauth": true],
            privateKey: privateKey
        )
        _ = try aiService.saveLabPasscode(token, publicKeyHex: publicKeyHex)
        return (storage, aiService)
    }

    private func makeStoredGzipPayload(for payload: Data) -> Data {
        precondition(payload.count <= 65_535)
        var out = Data([
            0x1F, 0x8B, // GZIP magic
            0x08,       // DEFLATE
            0x00,       // FLG
            0x00, 0x00, 0x00, 0x00, // MTIME
            0x00,       // XFL
            0xFF,       // OS (unknown)
        ])
        // Single final stored DEFLATE block (BFINAL=1, BTYPE=00 -> 0x01)
        out.append(0x01)
        let len = UInt16(payload.count)
        let nlen = ~len
        out.append(UInt8(len & 0xFF))
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(nlen & 0xFF))
        out.append(UInt8((nlen >> 8) & 0xFF))
        out.append(payload)
        let crc = MarcoZipArchiveReader.crc32(payload)
        out.append(UInt8(crc & 0xFF))
        out.append(UInt8((crc >> 8) & 0xFF))
        out.append(UInt8((crc >> 16) & 0xFF))
        out.append(UInt8((crc >> 24) & 0xFF))
        let isize = UInt32(truncatingIfNeeded: payload.count)
        out.append(UInt8(isize & 0xFF))
        out.append(UInt8((isize >> 8) & 0xFF))
        out.append(UInt8((isize >> 16) & 0xFF))
        out.append(UInt8((isize >> 24) & 0xFF))
        return out
    }

    private func makeHttpResponse(url: URL, statusCode: Int = 200, headers: [String: String] = [:]) -> HTTPURLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }

    private func extractRequestBody(_ request: URLRequest) -> Data {
        if let direct = request.httpBody {
            return direct
        }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var out = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let readCount = stream.read(&buffer, maxLength: buffer.count)
            if readCount <= 0 { break }
            out.append(buffer, count: readCount)
        }
        return out
    }

    #if canImport(CoreGraphics) && canImport(CoreText)
    private func makeSyntheticPosterImage(
        lines: [String],
        width: Int = 540,
        height: Int = 780
    ) throws -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            )
        )
        // High-contrast light poster background for reliable Vision OCR
        ctx.setFillColor(red: 0.96, green: 0.96, blue: 0.98, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, 48.0, nil)
        let fgColor = try XCTUnwrap(CGColor(colorSpace: colorSpace, components: [0.05, 0.05, 0.08, 1.0]))
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(rawValue: kCTFontAttributeName as String): font,
            NSAttributedString.Key(rawValue: kCTForegroundColorAttributeName as String): fgColor,
        ]

        ctx.textMatrix = .identity
        for (idx, text) in lines.enumerated() {
            let ctLine = CTLineCreateWithAttributedString(
                NSAttributedString(string: text, attributes: attrs) as CFAttributedString
            )
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            var leading: CGFloat = 0
            let lineWidth = CGFloat(CTLineGetTypographicBounds(ctLine, &ascent, &descent, &leading))
            let drawX = max(20.0, (CGFloat(width) - lineWidth) * 0.5)
            let drawY = CGFloat(height) - 160.0 - CGFloat(idx) * 100.0
            ctx.textPosition = CGPoint(x: drawX, y: drawY)
            CTLineDraw(ctLine, ctx)
        }

        return try XCTUnwrap(ctx.makeImage())
    }
    #endif

    // MARK: - 1. Home Non-Directory Dirty "folder"/"dir"/"directory" Label Sanitization

    func testHomeNonDirectoryDirtyFolderRemarksAndTagsAreSanitized() {
        XCTAssertEqual(CmsVideo.nonDirectoryDirtyRemarkTokens, ["folder", "dir", "directory"])

        let dirtyPlayables: [(remarks: String, tag: String)] = [
            ("folder", "dir"),
            ("  FOLDER  ", "Directory"),
            ("Dir", "folder"),
            ("DIRECTORY", "directory"),
        ]
        for pair in dirtyPlayables {
            let video = CmsVideo(
                id: "v1",
                title: "繁花",
                remarks: pair.remarks,
                tag: pair.tag
            )
            XCTAssertFalse(video.isDirectoryItem)
            XCTAssertEqual(video.sanitizedRemarks, "", "Non-directory dirty remarks '\(pair.remarks)' must be stripped")
            XCTAssertEqual(video.sanitizedTag, "", "Non-directory dirty tag '\(pair.tag)' must be stripped")
        }

        // Legitimate playable remarks & tags must remain intact
        let normalVideo = CmsVideo(
            id: "v2",
            title: "三体",
            remarks: "全30集",
            tag: "科幻"
        )
        XCTAssertFalse(normalVideo.isDirectoryItem)
        XCTAssertEqual(normalVideo.sanitizedRemarks, "全30集")
        XCTAssertEqual(normalVideo.sanitizedTag, "科幻")

        // Directory items (tag == "media-folder") must keep directory semantics intact
        let dirItem = CmsVideo(
            id: "d1",
            title: "4K 原盘目录",
            remarks: "folder",
            tag: "media-folder"
        )
        XCTAssertTrue(dirItem.isDirectoryItem)
        XCTAssertEqual(dirItem.sanitizedRemarks, "folder")
        XCTAssertEqual(dirItem.sanitizedTag, "media-folder")
        XCTAssertEqual(CmsVideo.sanitizeNonDirectoryLabel("dir", isDirectory: true), "dir")
        XCTAssertEqual(CmsVideo.sanitizeNonDirectoryLabel("dir", isDirectory: false), "")
    }

    // MARK: - 2. Duo Top Header Tight Camera Avoidance & Side-Rail Occlusion Separation

    func testDuoTopHeaderTightCameraAvoidanceAndSideRailOcclusionSeparation() {
        // V26 tightened baselines
        XCTAssertEqual(DuoPostureLayoutMath.duoOuterPortraitTopRightAvoidance, 88.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoOuterLandscapeTopRightAvoidance, 88.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoInnerTopRightAvoidance, 116.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoInnerPortraitTopRightAvoidance, 116.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoOuterPortraitContentBelowStatusMinY, 76.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoInnerContentBelowStatusMinY, 76.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoSideRailOcclusionEdgeBand, 92.0, accuracy: 1e-6)
        XCTAssertEqual(DuoPostureLayoutMath.duoRow1OcclusionPadding, 10.0, accuracy: 1e-6)

        // Side-rail vertical occlusion on right edge (minX = 414 >= 482 - 92 = 390, maxY = 172):
        // MUST expand verticalRailTopClearance, and MUST NOT inflate full-width contentBelowStatusMinY!
        let rightRailOcc = DuoLayoutRect(x: 414.0, y: 8.0, width: 62.0, height: 164.0)
        XCTAssertTrue(DuoPostureLayoutMath.isSideRailVerticalOcclusion(rightRailOcc, boundsWidth: 482.0))

        let outerWithRightRailOcc = DuoPostureLayoutMath.resolvePosture(
            boundsWidth: 482.0,
            boundsHeight: 716.0,
            isPadIdiom: false,
            horizontalRegular: false,
            verticalCompact: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 0.0,
            safeAreaRight: 84.0,
            detectedReservedRegions: [DuoReservedRegion(kind: .topRightCameraOrDynamicIsland, rect: rightRailOcc)],
            simulatedOverride: .duoOuter
        )
        let outerHeader = outerWithRightRailOcc.statusHeaderGeometry
        XCTAssertEqual(
            outerHeader.contentBelowStatusMinY,
            76.0,
            accuracy: 1e-6,
            "Side-rail vertical occlusion (minX >= W-92) must NEVER push full-width contentBelowStatusMinY into a 110pt void"
        )
        XCTAssertGreaterThanOrEqual(
            outerHeader.verticalRailTopClearance,
            182.0,
            "Side-rail vertical occlusion must still protect verticalRailTopClearance"
        )
        XCTAssertEqual(
            outerHeader.topRowTrailingAvoidance,
            88.0,
            accuracy: 1e-6,
            "With only side-rail occlusion (minX=414 -> 482-414+10=78 <= 88), outer Row-1 hugs camera at 88pt"
        )

        // Mirror check: left-edge side-rail vertical occlusion (maxX = 82 <= 92, maxY = 170)
        let leftRailOcc = DuoLayoutRect(x: 12.0, y: 8.0, width: 70.0, height: 162.0)
        XCTAssertTrue(DuoPostureLayoutMath.isSideRailVerticalOcclusion(leftRailOcc, boundsWidth: 716.0))
        let outerLandLeadingOcc = DuoPostureLayoutMath.resolvePosture(
            boundsWidth: 716.0,
            boundsHeight: 482.0,
            isPadIdiom: false,
            horizontalRegular: false,
            verticalCompact: true,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 84.0,
            safeAreaRight: 0.0,
            detectedReservedRegions: [DuoReservedRegion(kind: .topRightCameraOrDynamicIsland, rect: leftRailOcc)],
            simulatedOverride: .duoOuterLandscape
        )
        XCTAssertEqual(
            outerLandLeadingOcc.statusHeaderGeometry.contentBelowStatusMinY,
            76.0,
            accuracy: 1e-6,
            "Leading side-rail vertical occlusion (maxX <= 92) must NEVER inflate contentBelowStatusMinY"
        )
        XCTAssertGreaterThanOrEqual(
            outerLandLeadingOcc.statusHeaderGeometry.verticalRailTopClearance,
            leftRailOcc.maxY + 12.0
        )

        // Wide horizontal Row-1 occlusion (Wi-Fi / clock / Dynamic Island: minX = 760 < 950 - 92 = 858, maxY = 66):
        // MUST trigger dynamic Row-1 trailing avoidance = (W - occ.minX) + 10pt = (950 - 760) + 10 = 200pt!
        let wideRow1Occ = DuoLayoutRect(x: 760.0, y: 20.0, width: 170.0, height: 46.0)
        XCTAssertFalse(DuoPostureLayoutMath.isSideRailVerticalOcclusion(wideRow1Occ, boundsWidth: 950.0))

        let innerWithWideOcc = DuoPostureLayoutMath.resolvePosture(
            boundsWidth: 950.0,
            boundsHeight: 678.0,
            isPadIdiom: false,
            horizontalRegular: true,
            verticalCompact: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 0.0,
            safeAreaRight: 84.0,
            detectedReservedRegions: [DuoReservedRegion(kind: .topRightCameraOrDynamicIsland, rect: wideRow1Occ)],
            simulatedOverride: .duoInnerLandscape
        )
        XCTAssertEqual(
            innerWithWideOcc.statusHeaderGeometry.topRowTrailingAvoidance,
            (950.0 - 760.0) + 10.0,
            accuracy: 1e-6,
            "Wide Row-1 horizontal occlusion must compute dynamic (W - occ.minX) + 10pt trailing avoidance"
        )
        XCTAssertEqual(
            innerWithWideOcc.statusHeaderGeometry.contentBelowStatusMinY,
            76.0,
            accuracy: 1e-6,
            "Row-1 occlusion at maxY=66 (+8=74 <= 76) keeps compact 76pt content top"
        )

        // Inner without wide occlusion stays tightly at 116pt baseline
        let innerClean = DuoPostureLayoutMath.resolvePosture(
            boundsWidth: 950.0,
            boundsHeight: 678.0,
            isPadIdiom: false,
            horizontalRegular: true,
            verticalCompact: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 0.0,
            safeAreaRight: 84.0,
            simulatedOverride: .duoInnerLandscape
        )
        XCTAssertEqual(innerClean.statusHeaderGeometry.topRowTrailingAvoidance, 116.0, accuracy: 1e-6)
        XCTAssertEqual(innerClean.statusHeaderGeometry.contentBelowStatusMinY, 76.0, accuracy: 1e-6)
    }

    // MARK: - 3. Curated Discovery Full-Bleed Coaxial Centering & 3D Perspective Anti-Clipping

    func testCuratedDuoCoaxialStageLayoutAnd3DDeckAntiClipping() {
        // Inner landscape (trailing standard vertical rail -> 80pt net clearance)
        let innerMetrics = DuoPostureLayoutMath.resolvePosture(
            boundsWidth: 950.0,
            boundsHeight: 678.0,
            isPadIdiom: false,
            horizontalRegular: true,
            verticalCompact: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 0.0,
            safeAreaRight: 84.0,
            simulatedOverride: .duoInnerLandscape
        )
        let innerStage = DuoPostureLayoutMath.curatedDuoStageLayout(
            for: innerMetrics,
            boundsWidth: 950.0,
            captionHeight: 42.0
        )
        XCTAssertEqual(innerStage.railNetClearance, 80.0, accuracy: 1e-6)
        XCTAssertEqual(innerStage.stageLeadingInset, 0.0, accuracy: 1e-6)
        XCTAssertEqual(innerStage.stageTrailingInset, 80.0, accuracy: 1e-6)
        XCTAssertEqual(innerStage.stageCenterX, innerStage.captionCenterX, accuracy: 1e-6)
        XCTAssertEqual(innerStage.stageCenterX, (950.0 - 80.0) * 0.5, accuracy: 1e-6)
        XCTAssertEqual(innerStage.stageTop, 124.0, accuracy: 1e-6)

        // Outer landscape with mirrored leading compact rail -> 68pt net clearance on leading edge
        let outerLandLeading = DuoPostureLayoutMath.resolvePosture(
            boundsWidth: 716.0,
            boundsHeight: 482.0,
            isPadIdiom: false,
            horizontalRegular: false,
            verticalCompact: true,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 84.0,
            safeAreaRight: 0.0,
            simulatedOverride: .duoOuterLandscape
        )
        let outerLandStage = DuoPostureLayoutMath.curatedDuoStageLayout(
            for: outerLandLeading,
            boundsWidth: 716.0,
            captionHeight: 30.0
        )
        XCTAssertEqual(outerLandStage.railNetClearance, 68.0, accuracy: 1e-6)
        XCTAssertEqual(outerLandStage.stageLeadingInset, 68.0, accuracy: 1e-6)
        XCTAssertEqual(outerLandStage.stageTrailingInset, 0.0, accuracy: 1e-6)
        XCTAssertEqual(outerLandStage.stageCenterX, outerLandStage.captionCenterX, accuracy: 1e-6)
        XCTAssertEqual(outerLandStage.stageCenterX, 68.0 + (716.0 - 68.0) * 0.5, accuracy: 1e-6)
        XCTAssertLessThanOrEqual(outerLandStage.stageTop, 124.0)

        // Gold Chronicle 3D perspective width guard (posZ = +44pt, persp = 1000/956):
        // projectedFocusWidth must NEVER clip left/right stage edges even on narrow screens.
        for stageW in [320.0, 390.0, 402.0, 482.0, 870.0] {
            let gold = DuoPostureLayoutMath.curatedGoldChronicleCardLayout(
                stageWidth: stageW,
                perspectiveDistance: 1000.0,
                focusZ: 44.0,
                horizontalBreathingMargin: 24.0
            )
            XCTAssertEqual(gold.centerX, stageW * 0.5, accuracy: 1e-6)
            XCTAssertLessThanOrEqual(
                gold.projectedFocusWidth,
                stageW - 24.0 + 0.01,
                "Gold Chronicle 3D projected width must never clip stageWidth=\(stageW)"
            )
            XCTAssertLessThan(gold.cardWidth, gold.projectedFocusWidth)
        }

        // Hardcover Deck narrow-screen symmetric centering & overflow guard
        for stageW in [320.0, 360.0, 402.0, 648.0] {
            let deck = DuoPostureLayoutMath.curatedHardcoverDeckHorizontalLayout(
                stageWidth: stageW,
                cardWidth: 190.0,
                stackSpread: 0.65,
                itemCount: 8
            )
            XCTAssertLessThanOrEqual(
                deck.totalGroupWidth,
                stageW - 24.0 + 0.01,
                "Hardcover deck group width must fit inside stageWidth=\(stageW) with >=24pt horizontal breathing"
            )
            let expectedLeft = max(12.0, (stageW - deck.totalGroupWidth) * 0.5)
            XCTAssertEqual(deck.startLeftX, expectedLeft, accuracy: 1e-6)
            XCTAssertLessThanOrEqual(deck.startLeftX + deck.totalGroupWidth, stageW - 11.99)
            if stageW < 380.0 {
                XCTAssertLessThanOrEqual(deck.visibleCascadeCount, 3)
            }
        }
    }

    // MARK: - 4. Official Poster Purity Gate & Anti-Corporate ClearLogo Verification

    func testBaiduBaikeFilmTvEntityGateAndPolysemyJump() {
        // 1. Reject Chinese idiom / pinyin / dictionary Baike page
        let idiomHtml = """
        <html><head>
        <meta name="description" content="风声鹤唳，汉语成语，拼音是 fēng shēng hè lì，释义为形容惊慌失措，出处《晋书·谢玄传》，近义词草木皆兵。">
        </head><body><div class="lemma-summary">成语词典 基本解释 米字格 田字格 造句</div></body></html>
        """
        XCTAssertFalse(
            BookCoverArtworkFilter.isBaiduBaikeFilmTvEntityPage(
                pageTitle: "风声鹤唳（汉语成语）_百度百科",
                htmlPrefix: idiomHtml
            ),
            "Baidu Baike Chinese idiom/pinyin entry must be rejected"
        )

        // 2. Accept genuine film/TV Baike page
        let filmHtml = """
        <html><head>
        <meta name="description" content="《风声》是由陈国富、高群书联合执导，周迅、李冰冰、张涵予领衔主演的谍战电影，于2009年9月30日上映。">
        </head><body><dl><dt>导演</dt><dd>陈国富</dd><dt>上映时间</dt><dd>2009年</dd><dt>片长</dt><dd>118分钟</dd></dl></body></html>
        """
        XCTAssertTrue(
            BookCoverArtworkFilter.isBaiduBaikeFilmTvEntityPage(
                pageTitle: "风声（2009年陈国富执导电影）_百度百科",
                htmlPrefix: filmHtml
            ),
            "Genuine film/TV Baidu Baike entry must pass positive entity validation"
        )

        // 3. Extract film/TV polysemy jump URL from disambiguation HTML (ignoring novel/idiom links)
        let polysemyHtml = """
        <html><body>
        <div class="polysemantList-wrapper">
          <a href="/item/%E7%8B%82%E9%A3%99/10001" title="狂飙（汉语词语）">狂飙（汉语词语）</a>
          <a href="/item/%E7%8B%82%E9%A3%99/10002" title="狂飙（同名长篇小说）">狂飙（长篇小说）</a>
          <a href="/item/%E7%8B%82%E9%A3%99/62019888" title="狂飙（2023年徐纪周执导的电视剧）">狂飙（2023年电视剧）</a>
        </div>
        </body></html>
        """
        let jumped = BookCoverArtworkFilter.extractBaiduBaikeFilmTvPolysemyUrl(
            from: polysemyHtml,
            targetTitle: "狂飙",
            year: "2023"
        )
        XCTAssertEqual(jumped, "https://baike.baidu.com/item/%E7%8B%82%E9%A3%99/62019888")

        // 4. SSR JSON polysemantList extraction fallback
        let ssrJsonHtml = """
        <script>window.__DATA__ = {"polysemantList":[
          {"isCurrent":true,"lemmaTitle":"长相思","lemmaDesc":"汉语词语","lemmaId":"11111"},
          {"isCurrent":false,"lemmaTitle":"长相思","lemmaDesc":"桐华创作长篇小说","lemmaId":"22222"},
          {"isCurrent":false,"lemmaTitle":"长相思","lemmaDesc":"2023年杨紫主演的古装电视剧","lemmaId":"33333"}
        ]};</script>
        """
        let ssrJump = BookCoverArtworkFilter.extractBaiduBaikeFilmTvPolysemyUrl(
            from: ssrJsonHtml,
            targetTitle: "长相思",
            year: "2023"
        )
        XCTAssertNotNil(ssrJump)
        XCTAssertTrue(ssrJump?.hasSuffix("/33333") == true, "SSR JSON polysemy must pick film/TV lemmaId 33333")
    }

    func testSocialGossipWeiboXiaohongshuUrlAndVisionOcrPurityGate() throws {
        // Dynamically assembled blocked social-media URLs (avoids static host literals)
        let weiboHost = "wx2." + "sinaimg.cn"
        let xhsHost = "sns-webpic." + "xhscdn.com"
        let weiboUrl = "https://" + weiboHost + "/mw690/007testposter.jpg"
        let xhsUrl = "https://" + xhsHost + "/1040g00830abc_poster.webp"
        let gossipQueryUrl = "https://cdn.marco.test/img?tag=%E5%BE%AE%E5%8D%9A%E8%BF%BD%E5%89%A7%E5%9B%A2_%E8%B7%AF%E9%80%8F%E7%94%9F%E5%9B%BE.jpg"
        let idiomUrl = "https://cdn.marco.test/sheet/米字格_汉语成语_拼音.png"
        let cleanUrl = "https://cdn.marco.test/official/poster_2025_vertical.jpg"

        XCTAssertTrue(BookCoverArtworkFilter.isSocialGossipOrIdiomUrl(weiboUrl))
        XCTAssertTrue(BookCoverArtworkFilter.isSocialGossipOrIdiomUrl(xhsUrl))
        XCTAssertTrue(BookCoverArtworkFilter.isSocialGossipOrIdiomUrl(gossipQueryUrl))
        XCTAssertTrue(BookCoverArtworkFilter.isSocialGossipOrIdiomUrl(idiomUrl))
        XCTAssertFalse(BookCoverArtworkFilter.isSocialGossipOrIdiomUrl(cleanUrl))

        // Text marker verification
        XCTAssertTrue(BookCoverArtworkFilter.containsSocialGossipOrIdiomMarker(in: "微博追剧团 现场路透生图"))
        XCTAssertTrue(BookCoverArtworkFilter.containsSocialGossipOrIdiomMarker(in: "新剧发布会 红毯"))
        XCTAssertTrue(BookCoverArtworkFilter.containsSocialGossipOrIdiomMarker(in: "汉语成语 拼音 米字格"))
        XCTAssertTrue(BookCoverArtworkFilter.containsImpurePosterOcrMarker(in: "人民文学出版社 精装版"))
        XCTAssertFalse(BookCoverArtworkFilter.containsImpurePosterOcrMarker(in: "繁花 2023 王家卫作品"))

        XCTAssertTrue(BookCoverArtworkFilter.bingGossipAndIdiomNegativeQuerySuffix.contains("-微博"))
        XCTAssertTrue(BookCoverArtworkFilter.bingGossipAndIdiomNegativeQuerySuffix.contains("-小红书"))
        XCTAssertTrue(BookCoverArtworkFilter.bingGossipAndIdiomNegativeQuerySuffix.contains("-米字格"))

        // Live Vision OCR test on synthetic PNGs (macOS / iOS CoreGraphics + CoreText + Vision)
        #if canImport(CoreGraphics) && canImport(CoreText) && canImport(Vision)
        let gossipPoster = try makeSyntheticPosterImage(lines: ["微博追剧团", "路透生图", "发布会"])
        XCTAssertTrue(
            BookCoverArtworkFilter.isImpurePosterByVisionOcr(cgImage: gossipPoster),
            "Vision OCR must reject Weibo fan-still / press-event gossip poster"
        )

        let idiomPoster = try makeSyntheticPosterImage(lines: ["汉语成语", "拼音释义", "米字格"])
        XCTAssertTrue(
            BookCoverArtworkFilter.isImpurePosterByVisionOcr(cgImage: idiomPoster),
            "Vision OCR must reject Chinese idiom / pinyin / writing-grid sheet"
        )

        let cleanFilmPoster = try makeSyntheticPosterImage(lines: ["繁花", "王家卫作品", "2023"])
        XCTAssertFalse(
            BookCoverArtworkFilter.isImpurePosterByVisionOcr(cgImage: cleanFilmPoster),
            "Vision OCR must NOT reject a clean official film/TV poster"
        )
        #endif
    }

    func testClearLogoShortTitleZeroUnknownIndustryWordAndCorporateAntiHijack() {
        // 1. Short <=2-word title: ZERO tolerance for unknown extra industry words ("FJORD MARITIME" for "Fjord")
        let fjordMaritime = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "FJORD MARITIME",
            targetTitle: "Fjord"
        )
        XCTAssertFalse(fjordMaritime.accepted, "'FJORD MARITIME' must be rejected for short title 'Fjord'")
        XCTAssertTrue(
            fjordMaritime.reason.contains("corporate_trademark_rejected")
                || fjordMaritime.reason.contains("short_title_unknown_extra_word"),
            "Unexpected rejection reason: \(fjordMaritime.reason)"
        )

        let fjordCustomWord = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "FJORD NORDICS",
            targetTitle: "Fjord"
        )
        XCTAssertFalse(fjordCustomWord.accepted, "Unknown extra word 'NORDICS' must be rejected for 1-word title 'Fjord'")
        XCTAssertTrue(fjordCustomWord.reason.contains("short_title_unknown_extra_word"))

        // Clean exact short title & genuine film/TV qualifier must pass
        let fjordExact = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "FJORD",
            targetTitle: "Fjord"
        )
        XCTAssertTrue(fjordExact.accepted)

        let fjordSeries = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "FJORD SERIES",
            targetTitle: "Fjord"
        )
        XCTAssertTrue(fjordSeries.accepted, "Whitelisted film/TV qualifier 'SERIES' should remain allowed")

        // 2. Corporate trademark blacklist (EN + ZH)
        let holdings = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "DARK HOLDINGS",
            targetTitle: "Dark"
        )
        XCTAssertFalse(holdings.accepted)

        let zhCorp = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "狂飙科技有限公司",
            targetTitle: "狂飙"
        )
        XCTAssertFalse(zhCorp.accepted, "Chinese corporate entity '有限公司' must be rejected")
        XCTAssertTrue(zhCorp.reason.contains("corporate_trademark_rejected"))

        let zhGroup = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "三体集团",
            targetTitle: "三体"
        )
        XCTAssertFalse(zhGroup.accepted, "Chinese corporate entity '集团' must be rejected")

        // 3. Word-boundary safety & target-title exception
        let inception = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "INCEPTION",
            targetTitle: "Inception"
        )
        XCTAssertTrue(inception.accepted, "'INCEPTION' must NOT be falsely flagged by corporate term 'inc'")

        let monstersInc = LogoTitleContentVerifier.evaluateTitleMatch(
            recognizedText: "MONSTERS, INC.",
            targetTitle: "Monsters, Inc."
        )
        XCTAssertTrue(monstersInc.accepted, "'Monsters, Inc.' contains 'inc' in target title and must be allowed")

        // 4. Wikimedia film/TV disambiguated page titles & Commons search qualifiers
        let zhWikiCandidates = StylizedTitleLogoService.buildWikimediaWikipediaTitleCandidates(
            for: "狂飙",
            isChineseWiki: true,
            year: "2023"
        )
        XCTAssertTrue(zhWikiCandidates.contains("狂飙 (电视剧)"))
        XCTAssertTrue(zhWikiCandidates.contains("狂飙 (电影)"))
        XCTAssertTrue(zhWikiCandidates.contains("狂飙 (2023年电视剧)"))

        let enWikiCandidates = StylizedTitleLogoService.buildWikimediaWikipediaTitleCandidates(
            for: "Fjord",
            isChineseWiki: false,
            year: "2024"
        )
        XCTAssertTrue(enWikiCandidates.contains("Fjord (film)"))
        XCTAssertTrue(enWikiCandidates.contains("Fjord (TV series)"))

        let commonsQuery = StylizedTitleLogoService.buildWikimediaCommonsSearchQuery(
            for: "Fjord",
            wantMotionComic: false,
            englishOnlyQualifiers: true
        )
        XCTAssertTrue(commonsQuery.contains("film"))
        XCTAssertTrue(commonsQuery.contains("series"))
    }

    // MARK: - 5. Player Transparent ClearLogo Overlay Enums, Preferences & Collision Avoidance

    func testPlayerClearLogoEnumsPreferencesAndOverlayAvoidanceMath() throws {
        // Enum parsing & Chinese labels
        XCTAssertEqual(PlayerClearLogoPosition.allCases, [.topLeft, .bottomLeft, .bottomRight])
        XCTAssertEqual(PlayerClearLogoPosition.fromId("top_left"), .topLeft)
        XCTAssertEqual(PlayerClearLogoPosition.fromId("bottom_left"), .bottomLeft)
        XCTAssertEqual(PlayerClearLogoPosition.fromId("bottom_right"), .bottomRight)
        XCTAssertEqual(PlayerClearLogoPosition.fromId("unknown"), .topLeft)
        XCTAssertFalse(PlayerClearLogoPosition.topLeft.labelZh.isEmpty)
        XCTAssertFalse(PlayerClearLogoPosition.bottomLeft.labelZh.isEmpty)
        XCTAssertFalse(PlayerClearLogoPosition.bottomRight.labelZh.isEmpty)

        XCTAssertEqual(PlayerClearLogoVisibilityMode.allCases, [.alwaysVisible, .fadeWithHud, .hidden])
        XCTAssertEqual(PlayerClearLogoVisibilityMode.fromId("always"), .alwaysVisible)
        XCTAssertEqual(PlayerClearLogoVisibilityMode.fromId("fade_with_hud"), .fadeWithHud)
        XCTAssertEqual(PlayerClearLogoVisibilityMode.fromId("hidden"), .hidden)
        XCTAssertEqual(PlayerClearLogoVisibilityMode.fromId(nil), .fadeWithHud)
        XCTAssertFalse(PlayerClearLogoVisibilityMode.alwaysVisible.labelZh.isEmpty)
        XCTAssertFalse(PlayerClearLogoVisibilityMode.fadeWithHud.labelZh.isEmpty)
        XCTAssertFalse(PlayerClearLogoVisibilityMode.hidden.labelZh.isEmpty)

        // Legacy `{}` JSON decode must default safely to (.topLeft, .fadeWithHud)
        let legacyDecoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyDecoded.playerClearLogoPosition, .topLeft)
        XCTAssertEqual(legacyDecoded.playerClearLogoVisibilityMode, .fadeWithHud)

        // Full Codable round-trip
        var prefs = PlaybackPreferences()
        prefs.playerClearLogoPosition = .bottomRight
        prefs.playerClearLogoVisibilityMode = .alwaysVisible
        let encoded = try JSONEncoder().encode(prefs)
        let roundTripped = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertEqual(roundTripped.playerClearLogoPosition, .bottomRight)
        XCTAssertEqual(roundTripped.playerClearLogoVisibilityMode, .alwaysVisible)

        // Avoidance math: topLeft avoids top HUD & top-left Dynamic Island / Duo camera occlusion
        let stage = DuoLayoutRect(x: 0.0, y: 0.0, width: 852.0, height: 393.0)
        let topHudMaxY = 74.0
        let bottomHudMinY = 292.0
        let topLeftWithHud = DuoPostureLayoutMath.playerClearLogoOverlayRect(
            position: .topLeft,
            stageRect: stage,
            logoAspectRatio: 3.2,
            isPad: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 21.0,
            safeAreaLeft: 59.0,
            safeAreaRight: 59.0,
            isHudVisible: true,
            topHudMaxY: topHudMaxY,
            bottomHudMinY: bottomHudMinY
        )
        XCTAssertGreaterThanOrEqual(topLeftWithHud.minY, topHudMaxY + 10.0 - 0.01)
        XCTAssertGreaterThanOrEqual(topLeftWithHud.minX, 59.0 + 16.0 - 0.01)

        // Top-left Duo camera occlusion avoidance
        let topCameraOcc = DuoLayoutRect(x: 12.0, y: 12.0, width: 92.0, height: 54.0)
        let topLeftAvoidCam = DuoPostureLayoutMath.playerClearLogoOverlayRect(
            position: .topLeft,
            stageRect: stage,
            logoAspectRatio: 3.0,
            isPad: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 0.0,
            safeAreaRight: 0.0,
            isHudVisible: false,
            topHudMaxY: 0.0,
            bottomHudMinY: stage.height,
            topOcclusionRect: topCameraOcc
        )
        XCTAssertFalse(topLeftAvoidCam.intersects(topCameraOcc), "Top-left ClearLogo must clear top camera occlusion")

        // Bottom-left avoids active subtitle box (lifts cleanly above subtitleRect)
        let subtitleBox = DuoLayoutRect(x: 40.0, y: 318.0, width: 772.0, height: 48.0)
        let bottomLeftAvoidSub = DuoPostureLayoutMath.playerClearLogoOverlayRect(
            position: .bottomLeft,
            stageRect: stage,
            logoAspectRatio: 3.2,
            isPad: false,
            safeAreaTop: 0.0,
            safeAreaBottom: 21.0,
            safeAreaLeft: 59.0,
            safeAreaRight: 59.0,
            isHudVisible: false,
            topHudMaxY: 0.0,
            bottomHudMinY: stage.height,
            subtitleRect: subtitleBox
        )
        XCTAssertFalse(bottomLeftAvoidSub.intersects(subtitleBox), "Bottom-left ClearLogo must avoid subtitle rect")
        XCTAssertLessThanOrEqual(bottomLeftAvoidSub.maxY, subtitleBox.minY - 10.0 + 0.01)

        // Bottom-right avoids Duo bottom-right camera occlusion & vertical Book hinge
        let bookStage = DuoLayoutRect(x: 0.0, y: 0.0, width: 950.0, height: 678.0)
        let bottomCamOcc = DuoLayoutRect(x: 848.0, y: 580.0, width: 92.0, height: 84.0)
        let verticalHinge = DuoLayoutRect(x: 455.0, y: 0.0, width: 40.0, height: 678.0)
        let bottomRightAvoidCam = DuoPostureLayoutMath.playerClearLogoOverlayRect(
            position: .bottomRight,
            stageRect: bookStage,
            logoAspectRatio: 3.0,
            isPad: true,
            safeAreaTop: 0.0,
            safeAreaBottom: 0.0,
            safeAreaLeft: 0.0,
            safeAreaRight: 0.0,
            isHudVisible: false,
            topHudMaxY: 0.0,
            bottomHudMinY: bookStage.height,
            bottomOcclusionRect: bottomCamOcc,
            hingeOcclusionRect: verticalHinge
        )
        XCTAssertFalse(bottomRightAvoidCam.intersects(bottomCamOcc), "Bottom-right ClearLogo must avoid bottom camera occlusion")
        XCTAssertFalse(bottomRightAvoidCam.intersects(verticalHinge), "Bottom-right ClearLogo must stay clear of Book vertical hinge")
        XCTAssertGreaterThanOrEqual(bottomRightAvoidCam.minX, verticalHinge.maxX)
    }

    // MARK: - 6. AI Lab Gates + Smart Danmu Hunter + Smart Subtitle Hunter + Multi-Format Source Workshop

    func testAllThreeAiServicesEnforceEd25519PasscodeAndPrivacySpaceMeltdown() async throws {
        let tempDir = try makeTempDirectory(prefix: "marco_v26_gates")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. Locked (no Ed25519 passcode) -> all 3 services must throw immediately
        let lockedStorage = IOSStorageManager(storageDirectory: tempDir, keychain: InMemoryKeychainStore())
        let lockedAi = AiService(storage: lockedStorage)
        let lockedDanmu = AiSmartDanmuHunterService(aiService: lockedAi)
        let lockedSub = AiSmartSubtitleHunterService(aiService: lockedAi, outputDirectory: tempDir)
        let lockedWorkshop = AiMultiFormatSourceBuilderService(
            aiService: lockedAi,
            storage: lockedStorage,
            sandboxBaseDirectory: tempDir
        )

        do {
            _ = try await lockedDanmu.normalizeQuery(rawTitle: "三体", episodeIndex: 1)
            XCTFail("Locked AiSmartDanmuHunterService must reject calls without valid Ed25519 passcode")
        } catch {}

        do {
            _ = try await lockedSub.buildQuery(rawTitle: "Dune", year: "2024")
            XCTFail("Locked AiSmartSubtitleHunterService must reject calls without valid Ed25519 passcode")
        } catch {}

        do {
            _ = try await lockedWorkshop.ingestAndMaterialize(files: [], pastedText: "https://sub.marco.test/api.json")
            XCTFail("Locked AiMultiFormatSourceBuilderService must reject calls without valid Ed25519 passcode")
        } catch {}

        // 2. Unlocked Ed25519, but Privacy Space meltdown active -> all 3 services MUST still reject!
        let (unlockedStorage, unlockedAi) = try makeUnlockedAiEnvironment(tempDir: tempDir)
        let unlockedDanmu = AiSmartDanmuHunterService(aiService: unlockedAi)
        let unlockedSub = AiSmartSubtitleHunterService(aiService: unlockedAi, outputDirectory: tempDir)
        let unlockedWorkshop = AiMultiFormatSourceBuilderService(
            aiService: unlockedAi,
            storage: unlockedStorage,
            sandboxBaseDirectory: tempDir
        )

        do {
            _ = try await unlockedDanmu.normalizeQuery(rawTitle: "三体", episodeIndex: 1, isPrivateSpace: true)
            XCTFail("Privacy Space meltdown must block AiSmartDanmuHunterService")
        } catch {}

        do {
            _ = try await unlockedSub.buildQuery(rawTitle: "Dune", year: "2024", isPrivateSpace: true)
            XCTFail("Privacy Space meltdown must block AiSmartSubtitleHunterService")
        } catch {}

        do {
            _ = try await unlockedWorkshop.ingestAndMaterialize(
                files: [],
                pastedText: "https://sub.marco.test/api.json",
                isPrivateSpace: true
            )
            XCTFail("Privacy Space meltdown must block AiMultiFormatSourceBuilderService")
        } catch {}
    }

    func testAiSmartDanmuHunterMultiSourceHuntAndCommentMounting() async throws {
        let tempDir = try makeTempDirectory(prefix: "marco_v26_danmu")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (_, aiService) = try makeUnlockedAiEnvironment(tempDir: tempDir)
        let publicDandanHadAuthHeader = V26LockedBox(false)

        let hunter = AiSmartDanmuHunterService(
            aiService: aiService,
            httpFetcher: { [self] req in
                let url = req.url ?? URL(string: "https://api.dandanplay.net/")!
                let urlStr = url.absoluteString
                if urlStr.contains("api.dandanplay.net") {
                    if req.value(forHTTPHeaderField: "X-AppId") != nil
                        || req.value(forHTTPHeaderField: "X-Signature") != nil
                    {
                        publicDandanHadAuthHeader.value = true
                    }
                    if urlStr.contains("/api/v2/search/episodes") {
                        let payload: [String: Any] = [
                            "animes": [[
                                "animeTitle": "凡人修仙传",
                                "episodes": [
                                    ["episodeId": "10001", "episodeTitle": "第1集 七玄门", "commentCount": 820],
                                    ["episodeId": "10002", "episodeTitle": "第2集 墨大夫", "commentCount": 1450],
                                ],
                            ]]
                        ]
                        let data = try JSONSerialization.data(withJSONObject: payload)
                        return (data, makeHttpResponse(url: url))
                    }
                    if urlStr.contains("/api/v2/comment/10002") {
                        let payload: [String: Any] = [
                            "comments": [
                                ["p": "12.5,1,16777215,u1", "m": "韩老魔上线了"],
                                ["p": "28.0,5,16711680,u2", "m": "高能预警"],
                                ["p": "35.0,1,16777215,u3", "m": "剧透屏蔽词测试"],
                            ]
                        ]
                        let data = try JSONSerialization.data(withJSONObject: payload)
                        return (data, makeHttpResponse(url: url))
                    }
                }
                if urlStr.contains("api.bilibili.com") {
                    if urlStr.contains("/x/web-interface/search/type") {
                        let payload: [String: Any] = [
                            "data": [
                                "result": [[
                                    "title": "<em class=\"keyword\">凡人修仙传</em>",
                                    "season_id": "28747",
                                    "eps": [
                                        ["id": "501", "cid": "90001", "title": "1", "long_title": "第1集 七玄门", "dm": 500],
                                        ["id": "502", "cid": "90002", "title": "2", "long_title": "第2集 墨大夫", "dm": 900],
                                    ],
                                ]]
                            ]
                        ]
                        let data = try JSONSerialization.data(withJSONObject: payload)
                        return (data, makeHttpResponse(url: url))
                    }
                    if urlStr.contains("/x/v1/dm/list.so?oid=90002") {
                        let xml = """
                        <?xml version="1.0" encoding="UTF-8"?><i>
                        <d p="15.0,1,25,16777215,1700000000,0,abc,1">B站番剧弹幕来打卡</d>
                        <d p="42.5,4,25,65280,1700000001,0,def,2">名场面</d>
                        </i>
                        """
                        return (Data(xml.utf8), makeHttpResponse(url: url))
                    }
                }
                return (Data("{}".utf8), makeHttpResponse(url: url, statusCode: 404))
            }
        )

        var danmuSettings = DanmuSettings()
        danmuSettings.blockRules = ["剧透屏蔽词"]

        let result = try await hunter.huntAndMountComments(
            rawTitle: "凡人修仙传.S01E02.4K.HDR.2024",
            episodeIndex: 2,
            episodeName: "第2集 墨大夫",
            year: "2024",
            settings: danmuSettings,
            includePublicFallback: true
        )

        XCTAssertEqual(result.plan.canonicalTitle, "凡人修仙传")
        XCTAssertEqual(result.plan.episodeIndex, 2)
        XCTAssertFalse(result.candidates.isEmpty)
        XCTAssertTrue(
            result.candidates.contains(where: { $0.sourceKind == .publicDandan })
                && result.candidates.contains(where: { $0.sourceKind == .bilibiliPgc }),
            "Multi-source hunt should collect candidates from both public DandanPlay and Bilibili PGC"
        )
        XCTAssertFalse(publicDandanHadAuthHeader.value, "Public DandanPlay fallback must stay strictly credential-free")
        XCTAssertFalse(result.comments.isEmpty)
        XCTAssertFalse(
            result.comments.contains(where: { $0.text.contains("剧透屏蔽词") }),
            "Block keyword filter must be applied to mounted comments"
        )

        // Verify explicit Bilibili XML fetch path too
        let biliEp2 = try XCTUnwrap(result.candidates.first(where: { $0.sourceKind == .bilibiliPgc && $0.cid == "90002" }))
        let biliComments = try await hunter.fetchComments(for: biliEp2, settings: danmuSettings)
        XCTAssertEqual(biliComments.count, 2)
        XCTAssertEqual(biliComments.first?.text, "B站番剧弹幕来打卡")
    }

    func testMarcoZipArchiveReaderAndAiSmartSubtitleHunterUnpackTranscodeAndRefine() async throws {
        let tempDir = try makeTempDirectory(prefix: "marco_v26_sub")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 1. MarcoZipArchiveReader Stored + Deflate round-trip and path-traversal rejection
        let samplePayload = Data("1\n00:00:01,000 --> 00:00:03,000\nHello Marco Movie\n".utf8)
        let deflatedZip = MarcoZipArchiveReader.makeDeflatedZip(entries: [
            "subs/ep02.srt": samplePayload,
            "__MACOSX/._ep02.srt": Data([0x00, 0x01, 0x02]),
        ])
        XCTAssertTrue(MarcoZipArchiveReader.isZipData(deflatedZip))
        let extracted = try MarcoZipArchiveReader.extractAll(from: deflatedZip)
        XCTAssertEqual(extracted.count, 1, "__MACOSX metadata entries must be skipped")
        XCTAssertEqual(extracted.first?.name, "subs/ep02.srt")
        XCTAssertEqual(extracted.first?.data, samplePayload)

        let traversalZip = MarcoZipArchiveReader.makeStoredZip(entries: [
            "../../etc/evil.srt": samplePayload
        ])
        XCTAssertThrowsError(try MarcoZipArchiveReader.extractAll(from: traversalZip))

        // 2. Non-UTF-8 GB18030 Chinese SRT + English SRT inside Deflated ZIP + standalone GZIP subtitle decoding
        let gbEncoding = String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(
                CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
            )
        )
        let gbChineseSrt = """
        1
        00:00:01,000 --> 00:00:03,000
        沙丘第二部 中文字幕测试

        2
        00:00:04,000 --> 00:00:06,500
        欢迎来到马可影院
        """
        let gbChineseBytes = try XCTUnwrap(gbChineseSrt.data(using: gbEncoding))
        XCTAssertNil(String(data: gbChineseBytes, encoding: .utf8), "GB18030 bytes must be genuine non-UTF-8")

        let enSrtText = """
        1
        00:00:01,000 --> 00:00:03,000
        Hello world from episode two

        2
        00:00:04,000 --> 00:00:06,500
        Welcome back to Marco Cinema
        """
        let gbZipBytes = MarcoZipArchiveReader.makeDeflatedZip(entries: [
            "Dune.S01E01.srt": Data("1\n00:00:01,000 --> 00:00:02,000\nEpisode one\n".utf8),
            "Dune.S01E02.EN.srt": Data(enSrtText.utf8),
        ])

        // Configure mock OpenAI-compatible bilingual refinement response
        V26MockURLProtocol.setHandler { [self] req in
            let bodyData = extractRequestBody(req)
            var userContent = String(decoding: bodyData, as: UTF8.self)
            if let reqObj = (try? JSONSerialization.jsonObject(with: bodyData)) as? [String: Any],
               let messages = reqObj["messages"] as? [[String: Any]],
               let lastMsg = messages.last?["content"] as? String
            {
                userContent = lastMsg
            }
            var items: [[String: Any]] = []
            if let startBracket = userContent.firstIndex(of: "["),
               let endBracket = userContent.lastIndex(of: "]"),
               startBracket <= endBracket
            {
                let jsonSlice = String(userContent[startBracket...endBracket])
                if let parsed = (try? JSONSerialization.jsonObject(with: Data(jsonSlice.utf8))) as? [[String: Any]] {
                    for entry in parsed {
                        if let idxVal = (entry["i"] as? NSNumber)?.intValue {
                            items.append(["i": idxVal, "t": "AI精译双语第\(idxVal + 1)句"])
                        }
                    }
                }
            }
            let contentJson = (try? JSONSerialization.data(withJSONObject: ["items": items])) ?? Data("{\"items\":[]}".utf8)
            return .json([
                "choices": [["message": ["content": String(decoding: contentJson, as: UTF8.self)]]],
                "usage": ["prompt_tokens": 30, "completion_tokens": 25],
            ])
        }

        let (_, aiService) = try makeUnlockedAiEnvironment(
            tempDir: tempDir,
            session: makeMockSession(),
            configureModel: true
        )

        let subtitleHunter = AiSmartSubtitleHunterService(
            aiService: aiService,
            httpFetcher: { [self] req in
                let url = req.url ?? URL(string: "https://sub.marco.test/ep02.zip")!
                return (gbZipBytes, makeHttpResponse(url: url))
            },
            customSearchProvider: { _ in
                [
                    AiSubtitleRemoteCandidate(
                        id: "sub-zip-ep2",
                        provider: "ASSRT",
                        title: "Dune.Part.Two.S01E02.zip",
                        language: "zh-en",
                        format: "zip",
                        downloadUrl: "https://sub.marco.test/ep02.zip",
                        score: 0.95
                    )
                ]
            },
            outputDirectory: tempDir
        )

        // Verify genuine GB18030 ZIP transcode to UTF-8
        let gbOnlyZip = MarcoZipArchiveReader.makeDeflatedZip(entries: [
            "Dune.GB18030.srt": gbChineseBytes
        ])
        let gbUnpacked = try subtitleHunter.unpackAndDecodeSubtitlePayload(
            data: gbOnlyZip,
            fileNameHint: "dune_gb.zip"
        )
        XCTAssertTrue(gbUnpacked.wasArchiveUnpacked)
        XCTAssertTrue(
            gbUnpacked.detectedEncoding.uppercased().contains("GB"),
            "Expected GB18030/GBK encoding label, got \(gbUnpacked.detectedEncoding)"
        )
        XCTAssertEqual(gbUnpacked.cues.count, 2)
        XCTAssertTrue(gbUnpacked.rawText.contains("沙丘第二部"))

        // Verify standalone .gz subtitle unpack path
        let gzPayload = makeStoredGzipPayload(for: Data(enSrtText.utf8))
        let gzUnpacked = try subtitleHunter.unpackAndDecodeSubtitlePayload(
            data: gzPayload,
            fileNameHint: "dune.srt.gz"
        )
        XCTAssertTrue(gzUnpacked.wasArchiveUnpacked)
        XCTAssertEqual(gzUnpacked.cues.count, 2)
        XCTAssertEqual(gzUnpacked.format, "srt")

        // End-to-end hunt -> ZIP unpack (picking S01E02!) -> AI bilingual refine -> local UTF-8 file
        let huntResult = try await subtitleHunter.huntAndRefineSubtitle(
            rawTitle: "Dune Part Two",
            year: "2024",
            seasonNumber: 1,
            episodeIndex: 2,
            episodeName: "S01E02",
            videoDurationMs: 120_000,
            enableBilingualRefinement: true,
            displayStyle: .bilingualZhTop,
            refinementMode: .alwaysRefine
        )

        XCTAssertTrue(huntResult.wasArchiveUnpacked)
        XCTAssertTrue(huntResult.wasAiRefined)
        XCTAssertEqual(huntResult.cues.count, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: huntResult.localUtf8FileUrl.path))
        let persistedText = try String(contentsOf: huntResult.localUtf8FileUrl, encoding: .utf8)
        XCTAssertTrue(persistedText.contains("AI精译双语第1句"))
        XCTAssertTrue(persistedText.contains("Hello world from episode two"))
        XCTAssertEqual(huntResult.track.url, huntResult.localUtf8FileUrl.absoluteString)
    }

    func testAiMultiFormatSourceWorkshopIngestConcurrency6ProbeAndImport() async throws {
        let tempDir = try makeTempDirectory(prefix: "marco_v26_workshop")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let (storage, aiService) = try makeUnlockedAiEnvironment(tempDir: tempDir)

        // Prepare multi-format bundle: .zip (with .py + .js), .json, .m3u, .md, .txt
        let pyScript = Data("class Spider:\n    def getName(self): return 'DemoPySpider'\n".utf8)
        let jsScript = Data("export default { init() {}, home() { return { class: [] }; } };\n".utf8)
        let bundleZip = MarcoZipArchiveReader.makeDeflatedZip(entries: [
            "spiders/demo_spider.py": pyScript,
            "js/demo_rule.js": jsScript,
        ])

        let jsonConfig = Data("""
        {
          "sites": [
            {"key":"vod_fast_1","name":"极速一号线","type":1,"api":"https://vod1.marco.test/api.php/provide/vod/"},
            {"key":"vod_fast_2","name":"极速二号线","type":1,"api":"https://vod2.marco.test/api.php/provide/vod/"},
            {"key":"vod_fast_3","name":"极速三号线","type":1,"api":"https://vod3.marco.test/api.php/provide/vod/"},
            {"key":"vod_fast_4","name":"极速四号线","type":1,"api":"https://vod4.marco.test/api.php/provide/vod/"},
            {"key":"vod_fast_5","name":"极速五号线","type":1,"api":"https://vod5.marco.test/api.php/provide/vod/"},
            {"key":"vod_fast_6","name":"极速六号线","type":1,"api":"https://vod6.marco.test/api.php/provide/vod/"},
            {"key":"vod_slow_7","name":"慢速七号线","type":1,"api":"https://vod7.marco.test/api.php/provide/vod/"},
            {"key":"vod_dead_8","name":"失效八号线","type":1,"api":"https://vod8.marco.test/api.php/provide/vod/"}
          ]
        }
        """.utf8)

        let m3uPlaylist = Data("""
        #EXTM3U
        #EXTINF:-1 group-title="央视",CCTV-1 综合
        https://live.marco.test/cctv1.m3u8
        #EXTINF:-1 group-title="卫视",湖南卫视
        https://live.marco.test/hunan.m3u8
        """.utf8)

        let mdNotes = Data("""
        # 观影源笔记
        - 备用源接口：https://note-vod.marco.test/api.php/provide/vod/
        """.utf8)

        let txtNotes = Data("直播备用,https://live.marco.test/extra.m3u8\n".utf8)

        // Track peak active concurrency across 12+ candidates to prove strict <= 6 sliding window
        let activeCount = V26LockedBox(0)
        let peakConcurrency = V26LockedBox(0)

        let builder = AiMultiFormatSourceBuilderService(
            aiService: aiService,
            storage: storage,
            probeHandler: { candidate in
                activeCount.withLock { current in
                    current += 1
                    peakConcurrency.withLock { peak in
                        if current > peak { peak = current }
                    }
                }
                defer {
                    activeCount.withLock { $0 -= 1 }
                }
                try? await Task.sleep(nanoseconds: 25_000_000)

                if candidate.key == "vod_dead_8" {
                    return AiWorkshopProbeOutcome(
                        candidateId: candidate.id,
                        reachable: false,
                        latencyMs: 3200,
                        itemCount: 0,
                        statusLabel: "不可达",
                        errorDetail: "HTTP 502"
                    )
                }
                let latency: Int
                if candidate.key == "vod_fast_2" {
                    latency = 38
                } else if candidate.key == "vod_slow_7" {
                    latency = 680
                } else {
                    latency = 120
                }
                return AiWorkshopProbeOutcome(
                    candidateId: candidate.id,
                    reachable: true,
                    latencyMs: latency,
                    itemCount: 18,
                    statusLabel: "可用 (\(latency)ms)"
                )
            },
            sandboxBaseDirectory: tempDir
        )

        let ingest = try await builder.ingestAndMaterialize(
            files: [
                AiSourceWorkshopInputFile(fileName: "pack.zip", data: bundleZip),
                AiSourceWorkshopInputFile(fileName: "sites.json", data: jsonConfig),
                AiSourceWorkshopInputFile(fileName: "tv.m3u", data: m3uPlaylist),
                AiSourceWorkshopInputFile(fileName: "notes.md", data: mdNotes),
                AiSourceWorkshopInputFile(fileName: "backup.txt", data: txtNotes),
            ],
            enableAiSemanticExtraction: false
        )

        XCTAssertGreaterThanOrEqual(ingest.materializedScriptPaths.count, 2, "Both .py and .js scripts must materialize to sandbox disk")
        for scriptPath in ingest.materializedScriptPaths {
            XCTAssertTrue(FileManager.default.fileExists(atPath: scriptPath), "Materialized sandbox script missing: \(scriptPath)")
        }
        XCTAssertGreaterThanOrEqual(ingest.candidates.count, 10)
        XCTAssertTrue(ingest.candidates.contains(where: { $0.kind == .pythonScript }))
        XCTAssertTrue(ingest.candidates.contains(where: { $0.kind == .jsScript || $0.kind == .drpyRule }))
        XCTAssertTrue(ingest.candidates.contains(where: { $0.kind == .livePlaylist }))

        // Probe with maxConcurrency requested as 12 -> service MUST cap strictly at 6!
        let probed = try await builder.probeCandidatesConcurrently(
            ingest.candidates,
            maxConcurrency: 12,
            perCandidateTimeoutSeconds: 3.0
        )

        XCTAssertEqual(probed.count, ingest.candidates.count)
        XCTAssertGreaterThanOrEqual(peakConcurrency.value, 2, "Probe must run concurrently")
        XCTAssertLessThanOrEqual(
            peakConcurrency.value,
            AiMultiFormatSourceBuilderService.maxProbeConcurrency,
            "Concurrent probe peak must NEVER exceed 6"
        )
        // Fastest reachable candidate (vod_fast_2, 38ms) must rank first, dead candidate must rank last & auto-deselect
        XCTAssertEqual(probed.first?.candidate.key, "vod_fast_2")
        let deadItem = try XCTUnwrap(probed.first(where: { $0.candidate.key == "vod_dead_8" }))
        XCTAssertFalse(deadItem.outcome.reachable)
        XCTAssertFalse(deadItem.candidate.selected, "Unreachable candidates should be auto-deselected")

        // Synthesize MarcoMovie JSON & import into IOSStorageManager
        let synthesis = try builder.synthesizeAndImport(
            probedCandidates: probed,
            subscriptionName: "V26 工坊自有源",
            sandboxDirectory: ingest.sandboxDirectory
        )
        storage.flushPendingDiskWrites()

        XCTAssertGreaterThanOrEqual(synthesis.siteCount, 8)
        XCTAssertGreaterThanOrEqual(synthesis.liveCount, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: synthesis.outputFileUrl.path))
        XCTAssertTrue(synthesis.configJson.contains("vod_fast_2"))
        XCTAssertFalse(synthesis.configJson.contains("vod_dead_8"))

        let merged = storage.mergedConfig()
        XCTAssertTrue(merged.sites.contains(where: { $0.rawKey == "vod_fast_2" || $0.key == "vod_fast_2" }))
        XCTAssertTrue(merged.sites.contains(where: { $0.api.hasSuffix("demo_spider.py") || $0.ext.contains("demo_spider.py") || $0.name.contains("demo_spider") }))
        XCTAssertFalse(merged.lives.isEmpty, "Imported M3U live channels must be present in mergedConfig().lives")
    }

    // MARK: - 7. Version Propagation 0.8.7 (114)

    func testVersion087PropagationInClientUserAgentsAndCopilotHeaders() {
        let bundled = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let expectedClientVersion = bundled.isEmpty ? "0.8.8" : bundled
        XCTAssertEqual(ExternalMediaLibraryDispatcher.clientAppVersion, expectedClientVersion)
        let copilot = AiOAuthCoordinator.copilotHeaders()
        XCTAssertEqual(copilot["Editor-Version"], "MarcoMovie/0.8.8")
        XCTAssertEqual(copilot["Editor-Plugin-Version"], "MarcoMovie/0.8.8")
    }
}
