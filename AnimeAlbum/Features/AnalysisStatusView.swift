import SwiftUI
import UIKit

struct AnalysisStatusView: View {
    let store: AppStore
    @State private var visibleAssetIdentifier: String?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var unresolvedClusterRequest: UnresolvedClusterDetailRequest?
    private let carouselSpacing: CGFloat = 12
    private let carouselNeighborPeek: CGFloat = 20

    private var completedCount: Int {
        store.syncProgress.processed
            + store.syncProgress.skipped
            + store.syncProgress.failed
    }

    private var currentAssetIdentifier: String? {
        store.isAnalyzingAssets
            ? store.syncProgress.currentAssetIdentifier
            : nil
    }

    private var results: [LiveAssetClassificationResult] {
        var results = store.syncResults
        if let currentAssetIdentifier,
           !results.contains(where: { $0.assetIdentifier == currentAssetIdentifier }) {
            results.append(
                LiveAssetClassificationResult(
                    assetIdentifier: currentAssetIdentifier,
                    heads: store.currentSyncHeads,
                    classifications: store.currentSyncClassifications
                )
            )
        }
        return results
    }

    private var resultHeadIDs: [UUID] {
        results.flatMap { $0.heads.map(\.id) }
    }

    private var reviewHeads: [HeadDetection] {
        let resultHeadsByID = Dictionary(
            uniqueKeysWithValues: results.flatMap(\.heads).map { ($0.id, $0) }
        )
        return resultHeadIDs.compactMap {
            store.headsByID[$0] ?? resultHeadsByID[$0]
        }
    }

    private var unresolvedReviewGroups: [UnresolvedReviewGroup] {
        let reviewHeadIDs = Set(
            reviewHeads.filter { $0.characterID == nil }.map(\.id)
        )
        var allHeadsByID = store.headsByID
        for head in reviewHeads {
            allHeadsByID[head.id] = head
        }
        return store.unresolvedClusters.compactMap { cluster in
            guard cluster.headIDs.contains(where: reviewHeadIDs.contains) else {
                return nil
            }
            let members = cluster.headIDs.compactMap { allHeadsByID[$0] }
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
    }

    private var registeredReviewGroups: [CharacterReviewGroup] {
        let headsByCharacterID = Dictionary(
            grouping: reviewHeads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: { $0.0 }
        )
        return store.characters.compactMap { character in
            guard let entries = headsByCharacterID[character.id],
                  !entries.isEmpty else { return nil }
            return CharacterReviewGroup(
                character: character,
                heads: entries.map { $0.1 }
            )
        }
    }

    private var unresolvedReviewHeadCount: Int {
        reviewHeads.filter { $0.characterID == nil }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                statusSummary

                if store.isAnalyzingAssets {
                    currentAnalysis
                } else {
                    completedResults

                    if !reviewHeads.isEmpty {
                        characterResults
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("사진 정리")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $unresolvedClusterRequest) { request in
            AnalysisUnresolvedClusterDetailView(store: store, request: request)
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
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
    private var completedResults: some View {
        if results.isEmpty {
            ContentUnavailableView(
                "검토할 사진 없음",
                systemImage: "checkmark.circle"
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("정리 결과")
                    .font(.title2.bold())

                GeometryReader { geometry in
                    let sideInset = carouselNeighborPeek + carouselSpacing
                    let cardWidth = max(geometry.size.width - (sideInset * 2), 1)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: carouselSpacing) {
                            ForEach(results) { result in
                                let heads = reviewedHeads(for: result)
                                AnalysisPreviewView(
                                    photos: store.photos,
                                    assetIdentifier: result.assetIdentifier,
                                    heads: heads,
                                    classifications: classifications(for: heads)
                                ) { head in
                                    assignmentRequest = HeadAssignmentRequest(
                                        headIDs: [head.id]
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
                                .id(result.id)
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
    }

    private var characterResults: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            if unresolvedReviewHeadCount > 0 {
                unresolvedResults
            }

            ForEach(registeredReviewGroups) { group in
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
                        assignmentRequest = HeadAssignmentRequest(
                            headIDs: [head.id]
                        )
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var unresolvedResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("미등록")
                .font(.title2.bold())

            if store.isClusteringUnresolved || store.isUpdatingUnresolved {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 112)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(unresolvedReviewGroups) { group in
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
                                    assignmentRequest = HeadAssignmentRequest(
                                        headIDs: group.assignmentHeadIDs
                                    )
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func reviewedHeads(
        for result: LiveAssetClassificationResult
    ) -> [HeadDetection] {
        result.heads.map { store.headsByID[$0.id] ?? $0 }
    }

    private func classifications(
        for heads: [HeadDetection]
    ) -> [LiveHeadClassification] {
        return heads.enumerated().map { index, head in
            LiveHeadClassification(
                id: head.id,
                ordinal: index + 1,
                matchedLabel: head.characterID.flatMap { store.characterLabelsByID[$0] }
            )
        }
    }

    private var statusSummary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(store.isAnalyzingAssets ? "정리 중" : "정리 완료")
                    .font(.title2.bold())
                Spacer()
                if store.syncProgress.total > 0 {
                    Text("\(completedCount)/\(store.syncProgress.total)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ProgressView(value: store.syncProgress.fraction)
                .tint(.accentColor)

            HStack(spacing: 20) {
                StatusCount(title: "완료", value: store.syncProgress.processed)
                StatusCount(title: "건너뜀", value: store.syncProgress.skipped)
                StatusCount(title: "실패", value: store.syncProgress.failed)
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 20))
    }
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


