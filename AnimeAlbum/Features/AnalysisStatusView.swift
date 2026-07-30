import SwiftUI
import UIKit

struct AnalysisStatusView: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var visibleAssetIdentifier: String?
    @State private var assignmentRequest: CharacterAssignmentRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var unresolvedClusterRequest: UnresolvedClusterDetailRequest?
    @State private var reviewSnapshot = AnalysisReviewSnapshot.empty
    private let carouselSpacing: CGFloat = 12
    private let carouselNeighborPeek: CGFloat = 20

    private var currentAssetIdentifier: String? {
        store.isAnalyzingAssets
            ? store.syncProgress.currentAssetIdentifier
            : nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                statusSummary

                if store.isAnalyzingAssets {
                    currentAnalysis
                } else {
                    completedAnalysis
                }
            }
            .padding(16)
        }
        .navigationTitle("사진 정리")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if #available(iOS 26.0, *) {
                    Button(role: .close) {
                        dismiss()
                    }
                } else {
                    Button {
                        dismiss()
                    } label: {
                        Label("닫기", systemImage: "xmark")
                    }
                }
            }
        }
        .navigationDestination(item: $unresolvedClusterRequest) { request in
            AnalysisUnresolvedClusterDetailView(store: store, request: request)
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = CharacterAssignmentRequest(
                    headIDs: headIDs,
                    purpose: .changeCharacter
                )
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            CharacterAssignmentSheet(store: store, request: request)
        }
        .task(
            id: AnalysisReviewSnapshotTaskID(
                dataRevision: store.dataRevision,
                lifecycleEvent: store.analysisLifecycleEvent
            )
        ) {
            await updateReviewSnapshot()
        }
    }

    @ViewBuilder
    private var completedAnalysis: some View {
        completedResults(cards: reviewSnapshot.cards)

        if !reviewSnapshot.reviewHeads.isEmpty {
            characterResults(snapshot: reviewSnapshot)
        }
    }

    @ViewBuilder
    private var currentAnalysis: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("현재 사진")
                .font(.title2.bold())

            if let assetIdentifier = currentAssetIdentifier {
                AnalysisPreviewView(
                    photos: store.photos,
                    assetIdentifier: assetIdentifier,
                    heads: store.currentSyncHeads,
                    classifications: store.currentSyncClassifications
                )
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 20))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 220)
            }
        }
    }

    @ViewBuilder
    private func completedResults(
        cards: [AnalysisReviewCard]
    ) -> some View {
        if cards.isEmpty {
            ContentUnavailableView(
                "검토할 사진 없음",
                systemImage: "checkmark.circle"
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            GeometryReader { geometry in
                let sideInset = carouselNeighborPeek + carouselSpacing
                let cardWidth = max(geometry.size.width - (sideInset * 2), 1)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: carouselSpacing) {
                        ForEach(cards) { card in
                            AnalysisPreviewView(
                                photos: store.photos,
                                assetIdentifier: card.assetIdentifier,
                                heads: card.heads,
                                classifications: card.classifications
                            ) { head in
                                assignmentRequest = CharacterAssignmentRequest(
                                    headIDs: [head.id],
                                    purpose: .changeCharacter
                                )
                            }
                            .frame(width: cardWidth, height: 280)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20)
                                    .strokeBorder(
                                        Color.primary.opacity(0.18),
                                        lineWidth: 1
                                    )
                            }
                            .id(card.id)
                        }
                    }
                    .scrollTargetLayout()
                }
                .contentMargins(.horizontal, sideInset, for: .scrollContent)
                .scrollClipDisabled()
                .scrollTargetBehavior(CenteredViewAlignedScrollTargetBehavior())
                .scrollPosition(id: $visibleAssetIdentifier, anchor: .center)
            }
            .frame(height: 280)
        }
    }

    private func characterResults(
        snapshot: AnalysisReviewSnapshot
    ) -> some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            if snapshot.unresolvedHeadCount > 0 {
                unresolvedResults(groups: snapshot.unresolvedGroups)
            }

            ForEach(snapshot.registeredGroups) { group in
                CharacterResultStrip(
                    title: group.character.label,
                    heads: group.heads,
                    photos: store.photos,
                    onOpen: { head, image in
                        photoBrowserRequest = PhotoBrowserRequest(
                            heads: group.heads,
                            initialHeadID: head.id,
                            initialImage: image,
                            title: { _ in group.character.label },
                            transitionCropRect: { $0.box.cgRect }
                        )
                    },
                    onChange: { head in
                        assignmentRequest = CharacterAssignmentRequest(
                            headIDs: [head.id],
                            purpose: .changeCharacter
                        )
                    }
                )
            }
        }
    }

    @ViewBuilder
    private func unresolvedResults(
        groups: [UnresolvedReviewGroup]
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("검토 필요")
                .font(.title2.bold())

            if store.isClusteringUnresolved || store.isUpdatingUnresolved {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 112)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(groups) { group in
                            ReviewHeadThumbnail(
                                photos: store.photos,
                                head: group.representative,
                                count: group.members.count,
                                onOpen: { _ in
                                    unresolvedClusterRequest = UnresolvedClusterDetailRequest(
                                        clusterID: group.clusterID,
                                        heads: group.members,
                                        assignmentHeadIDs: group.assignmentHeadIDs
                                    )
                                },
                                onChange: {
                                    assignmentRequest = CharacterAssignmentRequest(
                                        headIDs: group.assignmentHeadIDs,
                                        purpose: .changeCharacter
                                    )
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func updateReviewSnapshot() async {
        guard !store.isAnalyzingAssets else { return }
        let input = AnalysisReviewSnapshotInput(
            results: store.syncResults,
            currentAssetIdentifier: currentAssetIdentifier,
            currentHeads: store.currentSyncHeads,
            currentClassifications: store.currentSyncClassifications,
            headsByID: store.headsByID,
            characterLabelsByID: store.characterLabelsByID,
            unresolvedClusters: store.unresolvedClusters,
            characters: store.characters
        )
        let nextSnapshot = await Task.detached(priority: .userInitiated) {
            Self.makeReviewSnapshot(input: input)
        }.value
        guard !Task.isCancelled else { return }
        reviewSnapshot = nextSnapshot
    }

    nonisolated private static func makeReviewSnapshot(
        input: AnalysisReviewSnapshotInput
    ) -> AnalysisReviewSnapshot {
        var results = input.results
        if let currentAssetIdentifier = input.currentAssetIdentifier,
           !results.contains(where: {
               $0.assetIdentifier == currentAssetIdentifier
           }) {
            results.append(LiveAssetClassificationResult(
                assetIdentifier: currentAssetIdentifier,
                heads: input.currentHeads,
                classifications: input.currentClassifications
            ))
        }

        let cards = results.map { result in
            let heads = result.heads.map {
                input.headsByID[$0.id] ?? $0
            }
            let classifications = heads.enumerated().map { index, head in
                LiveHeadClassification(
                    id: head.id,
                    ordinal: index + 1,
                    matchedLabel: head.characterID.flatMap {
                        input.characterLabelsByID[$0]
                    }
                )
            }
            return AnalysisReviewCard(
                assetIdentifier: result.assetIdentifier,
                heads: heads,
                classifications: classifications
            )
        }
        let reviewHeads = cards.flatMap(\.heads)
        let reviewHeadsByID = Dictionary(
            uniqueKeysWithValues: reviewHeads.map { ($0.id, $0) }
        )
        let unresolvedHeadIDs = Set(
            reviewHeads.lazy
                .filter { $0.characterID == nil }
                .map(\.id)
        )
        let unresolvedGroups: [UnresolvedReviewGroup] =
            input.unresolvedClusters.compactMap { cluster in
                guard cluster.headIDs.contains(
                    where: unresolvedHeadIDs.contains
                ) else {
                    return nil
                }
                let members = cluster.headIDs.compactMap {
                    input.headsByID[$0] ?? reviewHeadsByID[$0]
                }
                guard !members.isEmpty else { return nil }
                let representative = members.first {
                    $0.id == cluster.representativeHeadID
                } ?? members[0]
                return UnresolvedReviewGroup(
                    clusterID: cluster.id,
                    assignmentHeadIDs: Set(cluster.headIDs),
                    members: members,
                    representative: representative
                )
            }
        let headsByCharacterID = Dictionary(
            grouping: reviewHeads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: \.0
        )
        let registeredGroups: [CharacterReviewGroup] =
            input.characters.compactMap { character in
                guard let entries = headsByCharacterID[character.id],
                      !entries.isEmpty else { return nil }
                return CharacterReviewGroup(
                    character: character,
                    heads: entries.map(\.1)
                )
            }
        return AnalysisReviewSnapshot(
            cards: cards,
            reviewHeads: reviewHeads,
            unresolvedGroups: unresolvedGroups,
            registeredGroups: registeredGroups,
            unresolvedHeadCount: unresolvedHeadIDs.count
        )
    }

    private var analysisFraction: Double {
        min(max(store.syncProgress.fraction, 0), 1)
    }

    private var statusSummary: some View {
        HStack(alignment: .center, spacing: 12) {
            AnalysisSheetCircularProgressView(
                progress: store.syncProgress,
                isComplete: !store.isAnalyzingAssets
            )

            Text(store.isAnalyzingAssets ? "정리 중" : "정리 완료")
                .font(.title2.bold())
                .lineLimit(1)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 2) {
                Text(
                    analysisFraction,
                    format: .percent.precision(.fractionLength(0))
                )
                    .font(.headline.monospacedDigit())

                Text(
                    "\(store.syncProgress.completedCount)/\(store.syncProgress.total)"
                )
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct AnalysisSheetCircularProgressView: View {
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

private struct AnalysisReviewCard: Identifiable, Sendable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
}

private struct AnalysisReviewSnapshot: Sendable {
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

private struct AnalysisReviewSnapshotInput: Sendable {
    let results: [LiveAssetClassificationResult]
    let currentAssetIdentifier: String?
    let currentHeads: [HeadDetection]
    let currentClassifications: [LiveHeadClassification]
    let headsByID: [UUID: HeadDetection]
    let characterLabelsByID: [UInt64: String]
    let unresolvedClusters: [ClusterResult]
    let characters: [CharacterRecord]
}

private struct AnalysisReviewSnapshotTaskID: Hashable {
    let dataRevision: Int
    let lifecycleEvent: AnalysisLifecycleEvent
}

private struct CenteredViewAlignedScrollTargetBehavior: ScrollTargetBehavior {
    private let base = ViewAlignedScrollTargetBehavior(limitBehavior: .always)

    func updateTarget(
        _ target: inout ScrollTarget,
        context: TargetContext
    ) {
        base.updateTarget(&target, context: context)
        target.anchor = .center
    }
}
