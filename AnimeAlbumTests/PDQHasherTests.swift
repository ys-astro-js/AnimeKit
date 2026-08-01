import XCTest
@testable import AnimeAlbum

final class PDQHasherTests: XCTestCase {
    func testReferenceHasherProducesStableHashAndQuality() throws {
        let width = 64
        let height = 64
        var rgba = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let offset = (y * width + x) * 4
                rgba[offset] = UInt8(x * 4)
                rgba[offset + 1] = UInt8(y * 4)
                rgba[offset + 2] = UInt8((x + y) * 2)
            }
        }

        let value = try PDQHasher.hash(
            rgba: rgba,
            width: width,
            height: height
        )

        XCTAssertEqual(value.hash.words, [
            0x65c2_c35b_bdc2_0d31,
            0x210f_6bee_129a_1ca3,
            0xb577_9566_2a25_56c3,
            0x9ad6_1aaf_5f25_d08e,
        ])
        XCTAssertEqual(value.quality, 44)
    }

    func testHammingDistanceCountsAll256Bits() {
        let zero = PDQHash(words: [0, 0, 0, 0])
        let ones = PDQHash(words: [
            UInt64.max,
            UInt64.max,
            UInt64.max,
            UInt64.max,
        ])

        XCTAssertEqual(zero.hammingDistance(to: ones), 256)
    }
}
