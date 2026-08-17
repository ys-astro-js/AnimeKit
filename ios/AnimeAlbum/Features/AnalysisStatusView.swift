import SwiftUI

struct AnalysisStatusView: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var assignmentRequest: CharacterAssignmentRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var browserScrollTargetID: UUID?
    @State private var unresolvedClusterRequest: UnresolvedClusterDetailRequest?
    @State private var reviewSnapshot = AnalysisReviewSnapshot.empty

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
        .photoBrowser(
            photos: store.photos,
            request: $photoBrowserRequest,
            onReanalyze: reanalyzeAsset,
            onDelete: deletePhotoBrowserItem
        ) { headIDs, onAssigned in
            CharacterAssignmentSheet(
                store: store,
                request: CharacterAssignmentRequest(
                    headIDs: headIDs,
                    purpose: .changeCharacter
                ),
                onAssigned: onAssigned
            )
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
                let maximumCardWidth =
                    AnalysisCarouselLayout.maximumCardWidth(
                        parentContentWidth: geometry.size.width
                    )

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(
                        alignment: .top,
                        spacing: AnalysisCarouselLayout.itemSpacing
                    ) {
                        ForEach(cards) { card in
                            let cardSize = AnalysisCarouselLayout.cardSize(
                                aspectRatio: card.aspectRatio,
                                maximumWidth: maximumCardWidth
                            )

                            AnalysisPreviewView(
                                photos: store.photos,
                                assetIdentifier: card.assetIdentifier,
                                heads: card.heads,
                                classifications: card.classifications,
                                scalingMode: .fill
                            ) { head in
                                assignmentRequest = CharacterAssignmentRequest(
                                    headIDs: [head.id],
                                    purpose: .changeCharacter
                                )
                            }
                            .frame(
                                width: cardSize.width,
                                height: cardSize.height
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .overlay {
                                RoundedRectangle(cornerRadius: 20)
                                    .strokeBorder(
                                        Color.primary.opacity(0.18),
                                        lineWidth: 1
                                    )
                            }
                        }
                    }
                }
                .analysisStatusHorizontalScrollViewport()
            }
            .frame(height: AnalysisCarouselLayout.cardHeight)
        }
    }

    @ViewBuilder
    private func characterResults(
        snapshot: AnalysisReviewSnapshot
    ) -> some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            if snapshot.unresolvedHeadCount > 0 {
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink {
                        AnalysisUnresolvedGridView(
                            store: store,
                            groups: snapshot.unresolvedGroups
                        )
                    } label: {
                        navigationLinkLabel("검토 필요")
                    }
                    .buttonStyle(.plain)

                    unresolvedResults(groups: snapshot.unresolvedGroups)
                }
            }

            ForEach(snapshot.registeredGroups) { group in
                VStack(alignment: .leading, spacing: 12) {
                    NavigationLink {
                        AnalysisCharacterGridView(
                            store: store,
                            group: group
                        )
                    } label: {
                        navigationLinkLabel(group.character.label)
                    }
                    .buttonStyle(.plain)

                    CharacterResultStrip(
                        heads: group.heads,
                        photos: store.photos,
                        browserScrollTargetID: $browserScrollTargetID,
                        onOpen: { head, image in
                            let items = AnalysisStatusPhotoBrowserItems.make(
                                group: group,
                                initialHeadID: head.id
                            )
                            photoBrowserRequest = PhotoBrowserRequest(
                                items: items,
                                initialItemID: head.id,
                                initialImage: image,
                                assetActionConfiguration: .characterAlbum,
                                onCurrentItemChange: {
                                    browserScrollTargetID = $0
                                }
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
    }

    private func navigationLinkLabel(_ title: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.title2.bold())

            Image(systemName: "chevron.right")
                .font(.headline.weight(.bold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func unresolvedResults(
        groups: [UnresolvedReviewGroup]
    ) -> some View {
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
                                openUnresolvedCluster(group.clusterID)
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
            .analysisStatusHorizontalScrollViewport()
        }
    }

    private func openUnresolvedCluster(_ clusterID: Int) {
        guard let group = reviewSnapshot.unresolvedGroups.first(where: {
            $0.clusterID == clusterID
        }) else { return }
        unresolvedClusterRequest = UnresolvedClusterDetailRequest(
            clusterID: group.clusterID,
            heads: group.members,
            assignmentHeadIDs: group.assignmentHeadIDs
        )
    }

    private func updateReviewSnapshot() async {
        guard !store.isAnalyzingAssets else { return }
        let assetIdentifiers = Array(
            Set(store.syncResults.map(\.assetIdentifier))
        ).sorted()
        let aspectRatiosByIdentifier: [String: CGFloat]
        do {
            let details = try await store.photos.assetDetails(
                identifiers: assetIdentifiers
            )
            aspectRatiosByIdentifier = Dictionary(
                uniqueKeysWithValues: details.map {
                    (
                        $0.assetIdentifier,
                        AnalysisCarouselLayout.aspectRatio(
                            pixelWidth: $0.pixelWidth,
                            pixelHeight: $0.pixelHeight
                        )
                    )
                }
            )
        } catch {
            store.logRecoveryFailure(
                "분석 결과 사진 비율 조회",
                error: error
            )
            aspectRatiosByIdentifier = [:]
        }
        guard !Task.isCancelled else { return }
        let input = AnalysisReviewSnapshotInput(
            results: store.syncResults,
            currentAssetIdentifier: currentAssetIdentifier,
            currentHeads: store.currentSyncHeads,
            currentClassifications: store.currentSyncClassifications,
            headsByID: store.headsByID,
            characterLabelsByID: store.characterLabelsByID,
            unresolvedClusters: store.unresolvedClusters,
            characters: store.characters,
            assetAspectRatiosByIdentifier: aspectRatiosByIdentifier
        )
        let nextSnapshot = await Task.detached(priority: .userInitiated) {
            AnalysisReviewSnapshotBuilder.make(input: input)
        }.value
        guard !Task.isCancelled else { return }
        reviewSnapshot = nextSnapshot
    }

    private func reanalyzeAsset(_ assetIdentifier: String) {
        Task {
            await store.reanalyzeAsset(assetIdentifier)
        }
    }

    private func deletePhotoBrowserItem(
        _ item: PhotoBrowserItem,
        action: PhotoBrowserDeletionAction
    ) async -> Bool {
        switch action {
        case .removeFromAlbum:
            return await store.reassignHeads(
                item.actionIDs,
                to: nil
            ).didChange
        case .removeFromReview:
            assertionFailure("분류 완료 화면에서는 검토 목록 제거를 지원하지 않습니다.")
            return false
        case .deleteFromPhotoLibrary:
            return await store.deleteCharacterAssets([
                item.assetIdentifier,
            ])
        }
    }

    private var analysisFraction: Double {
        min(max(store.syncProgress.fraction, 0), 1)
    }

    private var statusSummary: some View {
        HStack(alignment: .center, spacing: 12) {
            AnalysisSheetCircularProgressView(
                progress: store.syncProgress,
                isComplete: store.analysisPhase.isComplete,
                hasNewReviewItems:
                    store.analysisLifecycleEvent.hasNewReviewItems
            )

            AnalysisPhaseLabel(
                phase: store.analysisPhase,
                hasNewReviewItems:
                    store.analysisLifecycleEvent.hasNewReviewItems,
                font: .title2.bold()
            )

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
