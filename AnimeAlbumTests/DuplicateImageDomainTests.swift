import CoreGraphics
import UIKit
import XCTest
@testable import AnimeAlbum

@MainActor
final class DuplicateImageDomainTests: XCTestCase {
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
}
