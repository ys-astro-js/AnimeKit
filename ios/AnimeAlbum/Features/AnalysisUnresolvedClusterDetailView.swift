import SwiftUI
import UIKit

struct AnalysisUnresolvedClusterDetailView: View {
    let store: AppStore
    let request: UnresolvedClusterDetailRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var removedHeadIDs = Set<UUID>()
    @State private var browserScrollTargetID: UUID?

    private var clusterHeads: [HeadDetection] {
        request.heads.compactMap { head in
            guard !removedHeadIDs.contains(head.id) else { return nil }
            return store.headsByID[head.id] ?? head
        }
    }

    private var memberAssets: [CharacterAlbumAsset] {
        CharacterAlbumAsset.groupedPreservingOrder(from: clusterHeads)
    }

    private var viewerHeads: [HeadDetection] {
        memberAssets.compactMap(\.heads.first)
    }

    var body: some View {
        GeometryReader { proxy in
            AnalysisAssetGrid(
                photos: store.photos,
                assets: memberAssets,
                thumbnailStyle: .fullPhoto,
                width: proxy.size.width,
                displayScale: displayScale,
                browserScrollTargetID: $browserScrollTargetID,
                itemAccessibilityLabel: "검토 필요 사진 보기",
                onOpen: { asset, image in
                    photoBrowserRequest = PhotoBrowserRequest(
                        heads: viewerHeads,
                        initialHeadID: asset.sourceHeadID,
                        initialImage: image,
                        title: { _ in "검토 필요" },
                        actionIDs: { _ in request.assignmentHeadIDs },
                        assetActionConfiguration: .unresolvedReview,
                        onCurrentItemChange: {
                            browserScrollTargetID = $0
                        }
                    )
                }
            )
        }
        .navigationTitle("검토 필요")
        .navigationBarTitleDisplayMode(.inline)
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
    }

    private func reanalyzeAsset(_ assetIdentifier: String) {
        dismiss()
        Task {
            await store.reanalyzeAsset(assetIdentifier)
        }
    }

    private func deletePhotoBrowserItem(
        _ item: PhotoBrowserItem,
        action: PhotoBrowserDeletionAction
    ) async -> Bool {
        guard case .removeFromReview = action else {
            assertionFailure("검토 필요 화면에서는 검토 목록 제거만 지원합니다.")
            return false
        }
        guard await store.deleteUnresolvedHeads([item.id]) else {
            return false
        }
        removedHeadIDs.insert(item.id)
        return true
    }
}
