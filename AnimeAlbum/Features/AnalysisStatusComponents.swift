import SwiftUI

struct AnalysisSheetCircularProgressView: View {
    let progress: AnalysisProgress
    let isComplete: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        min(max(progress.fraction, 0), 1)
    }

    var body: some View {
        Group {
            if isComplete {
                ZStack {
                    Circle()
                        .fill(.primary)
                    Image(systemName: "checkmark")
                        .font(.caption.bold())
                        .foregroundStyle(.background)
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale.combined(with: .opacity)
                )
            } else {
                ZStack {
                    Circle()
                        .stroke(.primary.opacity(0.25), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(
                            Color.primary,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.25),
                            value: fraction
                        )
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .scale.combined(with: .opacity)
                )
            }
        }
        .frame(width: 26, height: 26)
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: isComplete
        )
        .accessibilityHidden(true)
    }
}

struct AnalysisReviewCard: Identifiable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
}

struct AnalysisReviewSnapshot: Sendable {
    let cards: [AnalysisReviewCard]
    let reviewHeads: [HeadDetection]
    let unresolvedGroups: [UnresolvedReviewGroup]
    let registeredGroups: [CharacterReviewGroup]
    let unresolvedHeadCount: Int

    static let empty = AnalysisReviewSnapshot(
        cards: [],
        reviewHeads: [],
        unresolvedGroups: [],
        registeredGroups: [],
        unresolvedHeadCount: 0
    )
}

struct AnalysisReviewSnapshotInput: Sendable {
    let results: [LiveAssetClassificationResult]
    let currentAssetIdentifier: String?
    let currentHeads: [HeadDetection]
    let currentClassifications: [LiveHeadClassification]
    let headsByID: [UUID: HeadDetection]
    let characterLabelsByID: [UInt64: String]
    let unresolvedClusters: [ClusterResult]
    let characters: [CharacterRecord]
}

struct AnalysisReviewSnapshotTaskID: Hashable {
    let dataRevision: Int
    let lifecycleEvent: AnalysisLifecycleEvent
}

struct CenteredViewAlignedScrollTargetBehavior: ScrollTargetBehavior {
    private let base = ViewAlignedScrollTargetBehavior(limitBehavior: .always)

    func updateTarget(
        _ target: inout ScrollTarget,
        context: TargetContext
    ) {
        base.updateTarget(&target, context: context)
        target.anchor = .center
    }
}

