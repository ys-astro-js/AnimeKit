import CoreGraphics
import UIKit
import XCTest
@testable import AnimeAlbum

@MainActor
final class DomainModelTests: XCTestCase {
    func testNormalizedBoxPaddingClampsToImage() {
        let box = NormalizedBox(minX: 0.02, minY: 0.02, maxX: 0.5, maxY: 0.5).padded(by: 0.1)
        XCTAssertEqual(box.minX, 0)
        XCTAssertEqual(box.minY, 0)
        XCTAssertGreaterThan(box.maxX, 0.5)
    }

    func testConstantsMatchPinnedModelContract() {
        XCTAssertEqual(AppConstants.embeddingDimensions, 768)
        XCTAssertEqual(AppConstants.detectorConfidence, 0.368)
        XCTAssertEqual(AppConstants.ccipThreshold, 0.1784751, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMaxEpsilon, 0.1836454, accuracy: 0.000001)
        XCTAssertEqual(AppConstants.opticsMinimumSamples, 5)
    }

    func testDuplicateCharacterRegistrationRequestsExistingAlbum() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let character = makeCharacter(
            id: 7,
            label: "Existing",
            embeddingIndex: 0
        )
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: try ObjectBoxCharacterRepository(directory: directory),
            photos: DeletedAssetTestPhotoLibrary(existingIdentifiers: [])
        )
        store.characters = [character]
        store.errorMessage = "이전 오류"

        let didRegister = await store.registerCharacter(
            headIDs: [],
            label: "  EXISTING  "
        )

        XCTAssertFalse(didRegister)
        XCTAssertNil(store.errorMessage)
        XCTAssertEqual(
            store.characterAlbumNavigationRequest?.characterID,
            character.id
        )
    }

    func testUnresolvedClusteringOnlyUsesUnassignedCompleteEmbeddings() {
        let unresolvedID = UUID()
        let heads = [
            HeadDetection(
                id: unresolvedID,
                assetIdentifier: "unresolved",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                characterID: nil
            ),
            HeadDetection(
                id: UUID(),
                assetIdentifier: "registered",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                characterID: 1
            ),
            HeadDetection(
                id: UUID(),
                assetIdentifier: "incomplete",
                box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                confidence: 1,
                embedding: [],
                characterID: nil
            ),
        ]

        let candidates = UnresolvedClustering.candidates(in: heads)

        XCTAssertEqual(candidates.map(\.id), [unresolvedID])
    }

    func testUnresolvedClusterMatchesNearestCharacterWithinThreshold() {
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Match", embeddingIndex: 0),
        ]

        let match = UnresolvedClustering.characterMatch(
            for: basisEmbedding(at: 0),
            among: characters
        )

        XCTAssertEqual(match?.characterID, 2)
        XCTAssertEqual(match?.matchPercentage, 100)
    }

    func testUnresolvedClusterRejectsCharacterOutsideThreshold() {
        let match = UnresolvedClustering.characterMatch(
            for: basisEmbedding(at: 0),
            among: [
                makeCharacter(id: 1, label: "Far", embeddingIndex: 1)
            ]
        )

        XCTAssertNil(match)
    }

    func testUnresolvedClustersGroupByMatchingCharacter() {
        let first = makeCluster(id: 0, matching: 10)
        let unmatched = makeCluster(id: 1)
        let second = makeCluster(id: 2, matching: 10)
        let different = makeCluster(id: 3, matching: 20)

        let groups = UnresolvedClustering.groupsByCharacterMatch(
            in: [first, unmatched, second, different]
        )

        XCTAssertEqual(groups.map { $0.map(\.id) }, [[0, 2], [1], [3]])
    }

    func testManuallySeparatedClusterIsNotAutomaticallyMergedBySuggestion() {
        let first = makeCluster(id: 0, matching: 10)
        let separated = makeCluster(id: 1, matching: 10)
        let second = makeCluster(id: 2, matching: 10)

        let groups = UnresolvedClustering.groupsByCharacterMatch(
            in: [first, separated, second],
            manuallyGroupedHeadIDs: Set(separated.headIDs)
        )

        XCTAssertEqual(groups.map { $0.map(\.id) }, [[0, 2], [1]])
    }

    func testUnresolvedClusterSuggestionsSortFirstAndOrdersOthersBySimilarity() {
        var nearFirst = basisEmbedding(at: 0)
        nearFirst[1] = 0.1
        var nearSecond = basisEmbedding(at: 2)
        nearSecond[3] = 0.1
        let clusters = [
            makeCluster(id: 0, embedding: basisEmbedding(at: 0)),
            makeCluster(id: 1, embedding: basisEmbedding(at: 2)),
            makeCluster(id: 2, embedding: nearFirst),
            makeCluster(id: 3, embedding: nearSecond),
            makeCluster(id: 4, matching: 10),
        ]

        let sorted = UnresolvedClustering.suggestionsFirstBySimilarity(
            clusters
        )

        XCTAssertEqual(sorted.map(\.id), [4, 0, 2, 1, 3])
    }

    func testCharacterListSorterSortsAlphabetically() {
        let characters = [
            makeCharacter(id: 1, label: "Charlie", embeddingIndex: 0),
            makeCharacter(id: 2, label: "Alpha", embeddingIndex: 1),
            makeCharacter(id: 3, label: "Bravo", embeddingIndex: 2),
        ]

        let sorted = CharacterListSorter.sorted(
            characters,
            by: .alphabetical,
            referenceEmbedding: []
        )

        XCTAssertEqual(sorted.map(\.id), [2, 3, 1])
    }

    func testCharacterListSorterSortsBySimilarityThenAlphabetically() {
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 3, label: "Alpha", embeddingIndex: 0),
        ]
        let referenceEmbedding = basisEmbedding(at: 0)

        let sorted = CharacterListSorter.sorted(
            characters,
            by: .similarity,
            referenceEmbedding: referenceEmbedding
        )

        XCTAssertEqual(sorted.map(\.id), [3, 2, 1])
    }

    func testCharacterListRankingsReuseSimilarityForDisplay() {
        let characters = [
            makeCharacter(id: 1, label: "Far", embeddingIndex: 1),
            makeCharacter(id: 2, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 3, label: "Alpha", embeddingIndex: 0),
        ]

        let rankings = CharacterListSorter.rankings(
            characters,
            by: .similarity,
            referenceEmbedding: basisEmbedding(at: 0)
        )

        XCTAssertEqual(rankings.map(\.id), [3, 2, 1])
        XCTAssertEqual(rankings.map(\.matchPercentage), [100, 100, 50])
    }

    func testCharacterListSorterFallsBackToAlphabeticalWithoutReferenceEmbedding() {
        let characters = [
            makeCharacter(id: 1, label: "Zulu", embeddingIndex: 0),
            makeCharacter(id: 2, label: "Alpha", embeddingIndex: 1),
        ]

        let sorted = CharacterListSorter.sorted(
            characters,
            by: .similarity,
            referenceEmbedding: []
        )

        XCTAssertEqual(sorted.map(\.id), [2, 1])
    }

    func testCharacterMatchPercentageUsesCCIPSimilarityScale() {
        let reference = basisEmbedding(at: 0)

        XCTAssertEqual(
            CharacterListSorter.matchPercentage(
                referenceEmbedding: reference,
                candidateEmbedding: reference
            ),
            100
        )
        XCTAssertEqual(
            CharacterListSorter.matchPercentage(
                referenceEmbedding: reference,
                candidateEmbedding: basisEmbedding(at: 1)
            ),
            50
        )
    }

    func testCharacterMatchPercentageRejectsInvalidEmbedding() {
        XCTAssertNil(
            CharacterListSorter.matchPercentage(
                referenceEmbedding: [],
                candidateEmbedding: basisEmbedding(at: 0)
            )
        )
    }

    func testDuplicateImageDetectorGroupsOnlyEmbeddingsAtOrAbove98Percent() {
        var belowThreshold = basisEmbedding(at: 0)
        belowThreshold[0] = 0.949
        belowThreshold[1] = sqrt(1 - 0.949 * 0.949)
        var roundsTo98Percent = basisEmbedding(at: 0)
        roundsTo98Percent[0] = 0.95
        roundsTo98Percent[1] = sqrt(1 - 0.95 * 0.95)
        let heads = [
            makeHead(assetIdentifier: "duplicate-a", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "duplicate-b", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "rounds-to-98", embedding: roundsTo98Percent),
            makeHead(assetIdentifier: "similar-but-not-duplicate", embedding: belowThreshold),
            makeHead(assetIdentifier: "different", embedding: basisEmbedding(at: 1)),
        ]

        let groups = DuplicateImageDetector.groups(in: heads)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(
            groups[0].assetIdentifiers,
            ["duplicate-a", "duplicate-b", "rounds-to-98"]
        )
        XCTAssertEqual(groups[0].minimumMatchPercentage, 98)
    }

    func testDuplicateImageDetectorCombinesMultipleExistingHeadEmbeddings() {
        let heads = [
            makeHead(assetIdentifier: "first", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "first", embedding: basisEmbedding(at: 1)),
            makeHead(assetIdentifier: "second", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "second", embedding: basisEmbedding(at: 1)),
        ]

        let groups = DuplicateImageDetector.groups(in: heads)

        XCTAssertEqual(groups.map(\.assetIdentifiers), [["first", "second"]])
    }

    func testDuplicateImageDetectorRequiresMatchingAspectRatio() {
        let heads = [
            makeHead(assetIdentifier: "wide-a", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "wide-b", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "almost-wide", embedding: basisEmbedding(at: 0)),
            makeHead(assetIdentifier: "different-aspect", embedding: basisEmbedding(at: 0)),
        ]
        let details = [
            makeAssetDetails(
                assetIdentifier: "wide-a",
                pixelWidth: 1_920,
                pixelHeight: 1_080
            ),
            makeAssetDetails(
                assetIdentifier: "wide-b",
                pixelWidth: 1_280,
                pixelHeight: 720
            ),
            makeAssetDetails(
                assetIdentifier: "almost-wide",
                pixelWidth: 1_919,
                pixelHeight: 1_080
            ),
            makeAssetDetails(
                assetIdentifier: "different-aspect",
                pixelWidth: 1_900,
                pixelHeight: 1_080
            ),
        ]

        let groups = DuplicateImageDetector.groups(
            in: heads,
            assetDetails: details
        )

        XCTAssertEqual(
            groups.map(\.assetIdentifiers),
            [["almost-wide", "wide-a", "wide-b"]]
        )
    }

    func testDuplicateImageGroupRecommendsHighestResolutionThenOldestAsset() {
        let olderDate = Date(timeIntervalSince1970: 100)
        let newerDate = Date(timeIntervalSince1970: 200)
        let group = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "low-resolution",
                    pixelWidth: 1_000,
                    pixelHeight: 1_000,
                    format: "JPG",
                    creationDate: olderDate
                ),
                PhotoAssetDetails(
                    assetIdentifier: "high-resolution-newer",
                    pixelWidth: 2_000,
                    pixelHeight: 2_000,
                    format: "PNG",
                    creationDate: newerDate
                ),
                PhotoAssetDetails(
                    assetIdentifier: "high-resolution-older",
                    pixelWidth: 2_000,
                    pixelHeight: 2_000,
                    format: "HEIC",
                    creationDate: olderDate
                ),
            ],
            minimumSimilarity: 1
        )

        XCTAssertEqual(
            group.recommendedKeeperIdentifier,
            "high-resolution-older"
        )
    }

    func testBoundingBoxMappingAccountsForAspectFitLetterboxing() {
        let box = NormalizedBox(minX: 0.25, minY: 0.2, maxX: 0.75, maxY: 0.8)
        let rect = ImageGeometry.displayedRect(
            for: box,
            imageSize: CGSize(width: 200, height: 100),
            containerSize: CGSize(width: 100, height: 100)
        )
        XCTAssertEqual(rect.minX, 25, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 35, accuracy: 0.001)
        XCTAssertEqual(rect.width, 50, accuracy: 0.001)
        XCTAssertEqual(rect.height, 30, accuracy: 0.001)
    }

    func testBoundingBoxMappingPreservesPortraitAspectRatio() {
        let box = NormalizedBox(minX: 0.1, minY: 0.25, maxX: 0.6, maxY: 0.75)
        let rect = ImageGeometry.displayedRect(
            for: box,
            imageSize: CGSize(width: 1_000, height: 2_000),
            containerSize: CGSize(width: 300, height: 200)
        )

        XCTAssertEqual(rect.minX, 110, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 50, accuracy: 0.001)
        XCTAssertEqual(rect.width, 50, accuracy: 0.001)
        XCTAssertEqual(rect.height, 100, accuracy: 0.001)
    }

    func testTensorRendererKeepsTopScanlineAtTop() throws {
        let sourcePixels: [UInt8] = [
            255, 0, 0, 255, 255, 0, 0, 255,
            0, 0, 255, 255, 0, 0, 255, 255,
        ]
        let provider = CGDataProvider(data: Data(sourcePixels) as CFData)!
        let source = CGImage(
            width: 2,
            height: 2,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: 8,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )!

        let rendered = try ImageTensorFactory.renderRGBA(width: 2, height: 2, background: 0) { context in
            context.draw(source, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        }

        XCTAssertEqual(Array(rendered[0..<8]), Array(sourcePixels[0..<8]))
        XCTAssertEqual(Array(rendered[8..<16]), Array(sourcePixels[8..<16]))
    }

    func testTensorRendererCreatesOpaqueBackgroundWithoutDrawing() throws {
        let rendered = try ImageTensorFactory.renderRGBA(width: 1, height: 1, background: 114) { _ in }

        XCTAssertEqual(rendered, [114, 114, 114, 255])
    }

    func testStagedEmbeddingInputMatchesCombinedPreprocessing() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8))
        let image = renderer.image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 8))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 4, y: 0, width: 4, height: 8))
        }
        let box = NormalizedBox(minX: 0.25, minY: 0, maxX: 0.75, maxY: 1)

        let combined = try ImageTensorFactory.ccipTensor(image: image, normalizedBox: box, size: 4)
        let crop = try ImageTensorFactory.croppedImage(image: image, normalizedBox: box)
        let staged = try ImageTensorFactory.ccipTensor(croppedImage: crop, size: 4)

        XCTAssertEqual(staged, combined)
    }

    func testYOLOTensorConversionKeepsRGBAChannelOrder() throws {
        let rgba: [UInt8] = [
            255, 128, 0, 255,
            0, 64, 255, 255,
        ]

        let tensor = try ImageTensorFactory.yoloNCHW(rgba: rgba, width: 2, height: 1)

        XCTAssertEqual(tensor[0], 1, accuracy: 0.000_001)
        XCTAssertEqual(tensor[1], 0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[2], 128.0 / 255.0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[3], 64.0 / 255.0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[4], 0, accuracy: 0.000_001)
        XCTAssertEqual(tensor[5], 1, accuracy: 0.000_001)
    }

    func testCCIPTensorConversionMatchesChannelNormalization() throws {
        let rgba: [UInt8] = [255, 128, 0, 255]
        let mean: [Float] = [0.48145466, 0.4578275, 0.40821073]
        let standardDeviation: [Float] = [0.26862954, 0.26130258, 0.27577711]

        let tensor = try ImageTensorFactory.ccipNCHW(rgba: rgba, width: 1, height: 1)

        XCTAssertEqual(tensor[0], (1 - mean[0]) / standardDeviation[0], accuracy: 0.000_001)
        XCTAssertEqual(tensor[1], (128.0 / 255.0 - mean[1]) / standardDeviation[1], accuracy: 0.000_001)
        XCTAssertEqual(tensor[2], -mean[2] / standardDeviation[2], accuracy: 0.000_001)
    }

    func testDirectTensorWritesMatchArrayPreprocessing() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 6, height: 4))
        let image = renderer.image { context in
            UIColor.orange.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 3, height: 4))
            UIColor.cyan.setFill()
            context.fill(CGRect(x: 3, y: 0, width: 3, height: 4))
        }

        let expectedYOLO = try ImageTensorFactory.yoloTensor(image: image, size: 8)
        var directYOLO = [Float](repeating: 0, count: 3 * 8 * 8)
        let directTransform = try directYOLO.withUnsafeMutableBufferPointer { buffer in
            try ImageTensorFactory.yoloTensor(
                image: image,
                size: 8,
                into: buffer.baseAddress!
            )
        }
        XCTAssertEqual(directYOLO, expectedYOLO.tensor)
        XCTAssertEqual(directTransform.scale, expectedYOLO.transform.scale)
        XCTAssertEqual(directTransform.padX, expectedYOLO.transform.padX)
        XCTAssertEqual(directTransform.padY, expectedYOLO.transform.padY)

        let box = NormalizedBox(minX: 0.2, minY: 0, maxX: 0.8, maxY: 1)
        let expectedCCIP = try ImageTensorFactory.ccipTensor(
            image: image,
            normalizedBox: box,
            size: 4
        )
        var directCCIP = [Float](repeating: 0, count: 3 * 4 * 4)
        try directCCIP.withUnsafeMutableBufferPointer { buffer in
            try ImageTensorFactory.ccipTensor(
                image: image,
                normalizedBox: box,
                size: 4,
                into: buffer.baseAddress!
            )
        }
        XCTAssertEqual(directCCIP, expectedCCIP)
    }

    func testPhotoSyncCursorKeepsIdentifiersAtSameTimestamp() throws {
        let date = Date(timeIntervalSince1970: 100)
        let cursor = PhotoSyncCursor(
            creationDate: date,
            processedIdentifiersAtDate: ["first"]
        )
        let next = try XCTUnwrap(cursor.advanced(through: [
            PhotoAssetRecord(
                id: "second",
                creationDate: date,
                modificationDate: nil,
                state: .pending
            )
        ]))

        XCTAssertEqual(next.creationDate, date)
        XCTAssertEqual(next.processedIdentifiersAtDate, ["first", "second"])
    }

    func testPhotoSyncCursorDropsOldBoundaryAfterAdvancing() throws {
        let cursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 100),
            processedIdentifiersAtDate: ["old"]
        )
        let nextDate = Date(timeIntervalSince1970: 101)
        let next = try XCTUnwrap(cursor.advanced(through: [
            PhotoAssetRecord(
                id: "new",
                creationDate: nextDate,
                modificationDate: nil,
                state: .pending
            )
        ]))

        XCTAssertEqual(next.creationDate, nextDate)
        XCTAssertEqual(next.processedIdentifiersAtDate, ["new"])
    }

    func testRepositoryPersistsCursorAndAnalysisBatch() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let cursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 123),
            processedIdentifiersAtDate: ["boundary"]
        )
        try await repository.saveSyncCursor(cursor)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "asset",
                    modificationDate: Date(timeIntervalSince1970: 456),
                    state: .processed
                ),
                heads: []
            )
        ])

        let storedCursor = try await repository.syncCursor()
        let snapshot = try await repository.snapshot()

        XCTAssertEqual(storedCursor, cursor)
        XCTAssertEqual(snapshot.photos.map(\.id), ["asset"])
        XCTAssertEqual(snapshot.photos.first?.state, .processed)
    }

    func testRepositoryPersistsDuplicateGroupsInSnapshot() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let group = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "first",
                    pixelWidth: 2_000,
                    pixelHeight: 1_000,
                    format: "HEIC",
                    creationDate: Date(timeIntervalSince1970: 100)
                ),
                PhotoAssetDetails(
                    assetIdentifier: "second",
                    pixelWidth: 1_000,
                    pixelHeight: 500,
                    format: "JPEG",
                    creationDate: nil
                ),
            ],
            minimumSimilarity: 0.99
        )

        try await repository.replaceDuplicateImageGroups([group])

        let snapshot = try await repository.snapshot()
        XCTAssertEqual(snapshot.duplicateImageGroups, [group])

        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: ["first", "second"]
            )
        )
        await store.reloadPersistedData()
        XCTAssertEqual(store.duplicateImageGroups, [group])
    }

    func testRemovingDuplicateAssetInvalidatesPersistedGroup() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let group = DuplicateImageGroup(
            assets: [
                PhotoAssetDetails(
                    assetIdentifier: "first",
                    pixelWidth: 100,
                    pixelHeight: 100,
                    format: "HEIC",
                    creationDate: nil
                ),
                PhotoAssetDetails(
                    assetIdentifier: "second",
                    pixelWidth: 100,
                    pixelHeight: 100,
                    format: "HEIC",
                    creationDate: nil
                ),
            ],
            minimumSimilarity: 1
        )
        try await repository.replaceDuplicateImageGroups([group])

        _ = try await repository.removeAssets(["first"])

        let snapshot = try await repository.snapshot()
        XCTAssertTrue(snapshot.duplicateImageGroups.isEmpty)
    }

    func testRepositoryResetAlbumDatabaseClearsRecordsAndStartsNewCursor() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let headID = UUID()
        let savedCharacters = try await repository.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "테스트 캐릭터",
                representativeAssetIdentifier: "asset",
                representativeHeadID: headID,
                mergedEmbedding: [Float](
                    repeating: 0,
                    count: AppConstants.embeddingDimensions
                ),
                albumIdentifier: "album",
                memberHeadIDs: [headID]
            ),
        ])
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "asset",
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [
                    HeadDetection(
                        id: headID,
                        assetIdentifier: "asset",
                        box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
                        confidence: 1,
                        embedding: [Float](
                            repeating: 0,
                            count: AppConstants.embeddingDimensions
                        ),
                        characterID: savedCharacters[0].id
                    ),
                ]
            ),
        ])
        try await repository.saveSyncCursor(
            PhotoSyncCursor(
                creationDate: Date(timeIntervalSince1970: 100),
                processedIdentifiersAtDate: ["asset"]
            )
        )
        try await repository.replaceDuplicateImageGroups([
            DuplicateImageGroup(
                assets: [
                    PhotoAssetDetails(
                        assetIdentifier: "asset",
                        pixelWidth: 100,
                        pixelHeight: 100,
                        format: "HEIC",
                        creationDate: nil
                    ),
                    PhotoAssetDetails(
                        assetIdentifier: "duplicate",
                        pixelWidth: 100,
                        pixelHeight: 100,
                        format: "HEIC",
                        creationDate: nil
                    ),
                ],
                minimumSimilarity: 1
            ),
        ])
        let resetCursor = PhotoSyncCursor(
            creationDate: Date(timeIntervalSince1970: 200),
            processedIdentifiersAtDate: []
        )

        try await repository.resetAlbumDatabase(at: resetCursor)

        let snapshot = try await repository.snapshot()
        let storedCursor = try await repository.syncCursor()
        XCTAssertTrue(snapshot.characters.isEmpty)
        XCTAssertTrue(snapshot.heads.isEmpty)
        XCTAssertTrue(snapshot.photos.isEmpty)
        XCTAssertTrue(snapshot.duplicateImageGroups.isEmpty)
        XCTAssertEqual(storedCursor, resetCursor)
    }

    func testReconcileDeletedAssetsRefreshesInMemoryState() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        let headID = UUID()
        let savedCharacters = try await repository.saveCharacters([
            CharacterRecord(
                id: 0,
                label: "삭제 테스트",
                representativeAssetIdentifier: "deleted-asset",
                representativeHeadID: headID,
                mergedEmbedding: basisEmbedding(at: 0),
                albumIdentifier: "album",
                memberHeadIDs: [headID]
            ),
        ])
        let character = try XCTUnwrap(savedCharacters.first)
        try await repository.replaceAnalyses([
            PhotoAnalysisUpdate(
                photo: PhotoAssetRecord(
                    id: "deleted-asset",
                    modificationDate: nil,
                    state: .processed
                ),
                heads: [
                    HeadDetection(
                        id: headID,
                        assetIdentifier: "deleted-asset",
                        box: NormalizedBox(
                            minX: 0,
                            minY: 0,
                            maxX: 1,
                            maxY: 1
                        ),
                        confidence: 1,
                        embedding: basisEmbedding(at: 0),
                        characterID: character.id
                    ),
                ]
            ),
        ])
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(existingIdentifiers: [])
        )
        await store.reloadPersistedData()
        XCTAssertEqual(store.photoRecords.map(\.id), ["deleted-asset"])
        XCTAssertEqual(store.heads.map(\.id), [headID])
        XCTAssertEqual(store.characters.map(\.id), [character.id])

        try await store.reconcileDeletedAssets()

        XCTAssertTrue(store.photoRecords.isEmpty)
        XCTAssertTrue(store.heads.isEmpty)
        XCTAssertTrue(store.characters.isEmpty)
        XCTAssertTrue(store.headsByID.isEmpty)
        XCTAssertTrue(store.headsByAssetIdentifier.isEmpty)
        XCTAssertTrue(store.unresolvedClusters.isEmpty)
    }

    func testSyncDoesNotTreatLostPhotoAccessAsAssetDeletion() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("AnimeAlbumTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try ObjectBoxCharacterRepository(directory: directory)
        try await repository.savePhoto(PhotoAssetRecord(
            id: "inaccessible-asset",
            modificationDate: nil,
            state: .processed
        ))
        let store = AppStore(
            inference: DeletedAssetTestInferenceEngine(),
            clustering: DeletedAssetTestClusteringService(),
            repository: repository,
            photos: DeletedAssetTestPhotoLibrary(
                existingIdentifiers: [],
                access: .limited
            )
        )
        store.access = .full
        await store.reloadPersistedData()

        await store.syncNewAssets()

        XCTAssertEqual(store.access, .limited)
        XCTAssertEqual(store.photoRecords.map(\.id), ["inaccessible-asset"])
        let snapshot = try await repository.snapshot()
        XCTAssertEqual(snapshot.photos.map(\.id), ["inaccessible-asset"])
    }

    private func makeCharacter(
        id: UInt64,
        label: String,
        embeddingIndex: Int
    ) -> CharacterRecord {
        CharacterRecord(
            id: id,
            label: label,
            representativeAssetIdentifier: "asset-\(id)",
            representativeHeadID: UUID(),
            mergedEmbedding: basisEmbedding(at: embeddingIndex),
            albumIdentifier: nil,
            memberHeadIDs: []
        )
    }

    private func makeCluster(
        id: Int,
        matching characterID: UInt64? = nil,
        embedding: [Float]? = nil
    ) -> ClusterResult {
        ClusterResult(
            id: id,
            label: "",
            headIDs: [UUID()],
            representativeHeadID: UUID(),
            mergedEmbedding: embedding ?? basisEmbedding(at: 0),
            characterMatch: characterID.map {
                ClusterCharacterMatch(
                    characterID: $0,
                    matchPercentage: 100
                )
            }
        )
    }

    private func basisEmbedding(at index: Int) -> [Float] {
        var embedding = [Float](
            repeating: 0,
            count: AppConstants.embeddingDimensions
        )
        embedding[index] = 1
        return embedding
    }

    private func makeHead(
        assetIdentifier: String,
        embedding: [Float]
    ) -> HeadDetection {
        HeadDetection(
            id: UUID(),
            assetIdentifier: assetIdentifier,
            box: NormalizedBox(minX: 0, minY: 0, maxX: 1, maxY: 1),
            confidence: 1,
            embedding: embedding
        )
    }

    private func makeAssetDetails(
        assetIdentifier: String,
        pixelWidth: Int,
        pixelHeight: Int
    ) -> PhotoAssetDetails {
        PhotoAssetDetails(
            assetIdentifier: assetIdentifier,
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            format: "PNG",
            creationDate: nil
        )
    }
}

private struct DeletedAssetTestInferenceEngine: InferenceEngine {
    func detectHeads(in image: UIImage) async throws -> [HeadDetection] {
        throw AnalysisError.imageUnavailable
    }

    func embedding(
        for image: UIImage,
        detection: HeadDetection
    ) async throws -> [Float] {
        throw AnalysisError.imageUnavailable
    }

    func pairwiseDistances(
        for embeddings: [[Float]]
    ) async throws -> DistanceMatrix {
        throw AnalysisError.imageUnavailable
    }

    func distances(
        query: [Float],
        candidates: [[Float]]
    ) async throws -> [Float] {
        throw AnalysisError.imageUnavailable
    }
}

private struct DeletedAssetTestClusteringService: ClusteringService {
    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) async throws -> [ClusterResult] {
        throw AnalysisError.imageUnavailable
    }
}

private struct DeletedAssetTestPhotoLibrary: PhotoLibraryService {
    let existingIdentifiers: Set<String>
    var access: PhotoLibraryAccess = .full

    func authorizationStatus() async -> PhotoLibraryAccess { access }
    func requestFullAccess() async -> PhotoLibraryAccess { access }

    func assetsCreated(
        after cursor: PhotoSyncCursor
    ) async throws -> [PhotoAssetRecord] { [] }

    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord] { [] }

    func assetDetails(
        identifiers: [String]
    ) async throws -> [PhotoAssetDetails] { [] }

    func image(for assetIdentifier: String) async throws -> UIImage {
        throw AnalysisError.imageUnavailable
    }

    func thumbnail(
        for assetIdentifier: String,
        size: CGSize
    ) async -> UIImage? { nil }

    func createOrFetchAlbum(
        label: String,
        knownIdentifier: String?
    ) async throws -> String { knownIdentifier ?? label }

    func renameAlbum(
        _ identifier: String,
        to label: String
    ) async throws {}

    func deleteAlbum(_ identifier: String) async throws {}

    func addAssets(
        _ assetIdentifiers: Set<String>,
        toAlbum identifier: String
    ) async throws {}

    func removeAssets(
        _ assetIdentifiers: Set<String>,
        fromAlbum identifier: String
    ) async throws {}

    func deleteAssets(_ assetIdentifiers: Set<String>) async throws {}

    func existingAssetIdentifiers(
        _ identifiers: Set<String>
    ) async throws -> Set<String> {
        identifiers.intersection(existingIdentifiers)
    }

    func startObservingChanges(
        _ handler: @escaping @Sendable () -> Void
    ) async {}

    func stopObservingChanges() async {}
}
