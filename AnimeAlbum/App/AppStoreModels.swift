import Foundation
import OSLog
import UIKit

struct LibraryIndexes: Sendable {
    let headsByID: [UUID: HeadDetection]
    let unresolvedHeads: [HeadDetection]
    let headsByCharacterID: [UInt64: [HeadDetection]]
    let assetsByCharacterID: [UInt64: [CharacterAlbumAsset]]
    let headsByAssetIdentifier: [String: [HeadDetection]]
    let characterImageCounts: [UInt64: Int]
    let characterLabelsByID: [UInt64: String]

    init(heads: [HeadDetection], characters: [CharacterRecord]) {
        headsByID = Dictionary(
            uniqueKeysWithValues: heads.map { ($0.id, $0) }
        )
        unresolvedHeads = heads.filter { $0.characterID == nil }
        headsByCharacterID = Dictionary(
            grouping: heads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: \.0
        ).mapValues { $0.map(\.1) }
        assetsByCharacterID = headsByCharacterID.mapValues {
            CharacterAlbumAsset.groupedPreservingOrder(from: $0)
        }
        headsByAssetIdentifier = Dictionary(
            grouping: heads,
            by: \.assetIdentifier
        )
        characterImageCounts = assetsByCharacterID.mapValues(\.count)
        characterLabelsByID = Dictionary(
            uniqueKeysWithValues: characters.map { ($0.id, $0.label) }
        )
    }
}

struct AssetAnalysisFailure {
    let isImageUnavailable: Bool
    let message: String

    init(_ error: Error) {
        if let analysisError = error as? AnalysisError,
           case .imageUnavailable = analysisError {
            isImageUnavailable = true
        } else {
            isImageUnavailable = false
        }
        message = isImageUnavailable
            ? "iCloud-only 또는 원본 접근 불가"
            : error.localizedDescription
    }
}

/// `UIImage` is immutable after capture and is only read by the analysis actors.
struct DetectedAsset: @unchecked Sendable {
    let asset: PhotoAssetRecord
    let image: UIImage
    let heads: [HeadDetection]
}

/// Sendability follows `DetectedAsset`'s immutable-image ownership invariant.
struct DetectedAssetWindow: @unchecked Sendable {
    let requestedAssets: [PhotoAssetRecord]
    let detected: [DetectedAsset]
    let failures: [String: AssetAnalysisFailure]
}

struct AnalyzedAsset {
    let asset: PhotoAssetRecord
    let heads: [HeadDetection]
    let failure: AssetAnalysisFailure?
}

struct AnalyzedAssetWindow {
    let assets: [AnalyzedAsset]
}

struct PendingAssetEmbeddingState {
    let asset: PhotoAssetRecord
    var heads: [HeadDetection]
    var remainingEmbeddingCount: Int
}

/// The image is immutable and shared only for inference reads.
struct PendingEmbeddingWork: @unchecked Sendable {
    let assetIdentifier: String
    let headIndex: Int
    let image: UIImage
    let detection: HeadDetection
}

struct PendingEmbeddingOutcome {
    let work: [PendingEmbeddingWork]
    let embeddings: [[Float]]
    let failure: AssetAnalysisFailure?
}

struct FIFOQueue<Element> {
    private var storage: [Element] = []
    private var readIndex = 0

    mutating func append(contentsOf elements: [Element]) {
        storage.append(contentsOf: elements)
    }

    mutating func popFirst() -> Element? {
        guard readIndex < storage.count else { return nil }
        let element = storage[readIndex]
        readIndex += 1
        compactIfNeeded()
        return element
    }

    mutating func removeAll(where shouldRemove: (Element) throws -> Bool) rethrows {
        storage = try storage[readIndex...].filter { try !shouldRemove($0) }
        readIndex = 0
    }

    private mutating func compactIfNeeded() {
        guard readIndex > 64, readIndex * 2 >= storage.count else { return }
        storage.removeFirst(readIndex)
        readIndex = 0
    }
}

actor BoundedAsyncQueue<Element: Sendable> {
    private let capacity: Int
    private var buffer: [Element] = []
    private var waitingConsumers: [CheckedContinuation<Element?, Never>] = []
    private var waitingProducers: [(
        element: Element,
        continuation: CheckedContinuation<Void, Never>
    )] = []
    private var isFinished = false

    init(capacity: Int) {
        precondition(capacity > 0)
        self.capacity = capacity
    }

    func send(_ element: Element) async {
        guard !isFinished else { return }
        if !waitingConsumers.isEmpty {
            waitingConsumers.removeFirst().resume(returning: element)
            return
        }
        if buffer.count < capacity {
            buffer.append(element)
            return
        }
        await withCheckedContinuation { continuation in
            waitingProducers.append((element, continuation))
        }
    }

    func next() async -> Element? {
        if !buffer.isEmpty {
            let element = buffer.removeFirst()
            admitWaitingProducer()
            return element
        }
        if !waitingProducers.isEmpty {
            let producer = waitingProducers.removeFirst()
            producer.continuation.resume()
            return producer.element
        }
        if isFinished { return nil }
        return await withCheckedContinuation { continuation in
            waitingConsumers.append(continuation)
        }
    }

    func finish() {
        guard !isFinished else { return }
        isFinished = true
        let consumers = waitingConsumers
        waitingConsumers.removeAll()
        consumers.forEach { $0.resume(returning: nil) }
        let producers = waitingProducers
        waitingProducers.removeAll()
        producers.forEach { $0.continuation.resume() }
    }

    private func admitWaitingProducer() {
        guard !waitingProducers.isEmpty, !isFinished else { return }
        let producer = waitingProducers.removeFirst()
        if !waitingConsumers.isEmpty {
            waitingConsumers.removeFirst().resume(returning: producer.element)
        } else {
            buffer.append(producer.element)
        }
        producer.continuation.resume()
    }
}

struct IncrementalAssetOutcome {
    let state: ProcessingState
    var matchedHeadCount = 0
    var unresolvedHeadCount = 0
    var detectedHeadCount = 0
    var albumAdditions: [String: Set<String>] = [:]
    var albumRemovals: [String: Set<String>] = [:]
    var affectedCharacterIDs: Set<UInt64> = []
    var analysisUpdate: PhotoAnalysisUpdate?
}

struct LiveHeadClassification: Identifiable, Sendable {
    let id: UUID
    let ordinal: Int
    let matchedLabel: String?

    var isMatched: Bool { matchedLabel != nil }
}

struct LiveAssetClassificationResult: Identifiable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
}
