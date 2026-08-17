import SwiftUI

struct AnalysisPhaseLabel: View {
    let phase: AnalysisPhase
    let hasNewReviewItems: Bool
    let font: Font
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .leading) {
            if reduceMotion {
                phaseText
                    .transition(.opacity)
            } else {
                phaseText
                    .transition(.blurReplace)
            }
        }
        .animation(
            reduceMotion ? nil : .smooth(duration: 0.3),
            value: statusTitle
        )
    }

    private var statusTitle: String {
        phase.statusTitle(hasNewReviewItems: hasNewReviewItems)
    }

    private var phaseText: some View {
        Text(statusTitle)
            .font(font)
            .lineLimit(1)
            .id(statusTitle)
    }
}

extension AnalysisPhase {
    func statusTitle(hasNewReviewItems: Bool) -> String {
        switch self {
        case .preparing: "준비 중"
        case .organizing: "정리 중"
        case .completed:
            hasNewReviewItems ? "검토 필요" : "정리 완료"
        }
    }
}

struct AnalysisSheetCircularProgressView: View {
    let progress: AnalysisProgress
    let isComplete: Bool
    let hasNewReviewItems: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var fraction: Double {
        min(max(progress.fraction, 0), 1)
    }

    var body: some View {
        Group {
            if isComplete {
                Group {
                    if hasNewReviewItems {
                        Image(systemName: "exclamationmark.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.orange)
                    } else {
                        ZStack {
                            Circle()
                                .fill(.primary)
                            Image(systemName: "checkmark")
                                .font(.caption.bold())
                                .foregroundStyle(.background)
                        }
                    }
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
        .animation(
            reduceMotion ? nil : .easeInOut(duration: 0.2),
            value: hasNewReviewItems
        )
        .accessibilityHidden(true)
    }
}

struct AnalysisReviewCard: Identifiable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
    let aspectRatio: CGFloat
}

enum AnalysisCarouselLayout {
    static let cardHeight: CGFloat = 280
    static let horizontalMargin: CGFloat = 16
    static let itemSpacing: CGFloat = 12
    static let neighborPeek: CGFloat = 20
    static let defaultAspectRatio: CGFloat = 1

    static func aspectRatio(pixelWidth: Int, pixelHeight: Int) -> CGFloat {
        guard pixelWidth > 0, pixelHeight > 0 else {
            return defaultAspectRatio
        }
        return CGFloat(pixelWidth) / CGFloat(pixelHeight)
    }

    static func maximumCardWidth(parentContentWidth: CGFloat) -> CGFloat {
        max(
            parentContentWidth
                + horizontalMargin
                - itemSpacing
                - neighborPeek,
            1
        )
    }

    static func cardSize(
        aspectRatio: CGFloat,
        maximumWidth: CGFloat
    ) -> CGSize {
        let width = min(
            cardHeight * aspectRatio,
            maximumWidth
        )
        return CGSize(width: width, height: cardHeight)
    }
}

extension View {
    func analysisStatusHorizontalScrollViewport() -> some View {
        contentMargins(
            .horizontal,
            AnalysisCarouselLayout.horizontalMargin,
            for: .scrollContent
        )
        .padding(.horizontal, -AnalysisCarouselLayout.horizontalMargin)
    }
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
    let assetAspectRatiosByIdentifier: [String: CGFloat]
}

struct AnalysisReviewSnapshotTaskID: Hashable {
    let dataRevision: Int
    let lifecycleEvent: AnalysisLifecycleEvent
}
