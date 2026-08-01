import CoreGraphics
import UIKit
import XCTest
@testable import AnimeAlbum

@MainActor
final class DuplicateImageDomainTests: XCTestCase {
    func testDuplicateImageBenchmarkCalculatesThroughputAndOtherTime() {
        let benchmark = DuplicateImageScanBenchmark(
            imageCount: 24,
            preparationSeconds: 0.5,
            imageLoadingSeconds: 2,
            hashingSeconds: 1,
            comparisonSeconds: 0.25,
            totalSeconds: 4
        )

        XCTAssertEqual(benchmark.otherSeconds, 0.25, accuracy: 0.000_001)
        XCTAssertEqual(benchmark.imagesPerSecond, 6, accuracy: 0.000_001)
    }

    func testDuplicateImageDetectorUsesRecommendedPDQThresholds() {
        let hashes = [
            makePhotoHash(assetIdentifier: "a-base", bits: 0),
            makePhotoHash(assetIdentifier: "b-duplicate", bits: 0),
            makePhotoHash(assetIdentifier: "c-distance-31", bits: 31),
            makePhotoHash(assetIdentifier: "d-distance-32", bits: 32),
            makePhotoHash(
                assetIdentifier: "e-low-quality",
                bits: 0,
                quality: 49
            ),
        ]

        let groups = DuplicateImageDetector.groups(in: hashes)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(
            groups[0].assetIdentifiers,
            ["a-base", "b-duplicate", "c-distance-31"]
        )
        XCTAssertEqual(groups[0].minimumMatchPercentage, 88)
    }

    func testDuplicateImageDetectorRequiresEveryPairToMatch() {
        let hashes = [
            makePhotoHash(assetIdentifier: "a", bits: 0),
            makePhotoHash(assetIdentifier: "b", bits: 31),
            makePhotoHash(assetIdentifier: "c", bits: 62),
        ]

        let groups = DuplicateImageDetector.groups(in: hashes)

        XCTAssertEqual(groups.map(\.assetIdentifiers), [["a", "b"]])
    }

    private func makePhotoHash(
        assetIdentifier: String,
        bits: Int,
        quality: Int = 100
    ) -> PDQPhotoHash {
        precondition((0...64).contains(bits))
        let firstWord = bits == 64
            ? UInt64.max
            : (UInt64(1) << UInt64(bits)) - 1
        return PDQPhotoHash(
            assetIdentifier: assetIdentifier,
            hash: PDQHash(words: [firstWord, 0, 0, 0]),
            quality: quality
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
}
