import SwiftUI
import UIKit

struct UnresolvedHeadGrid: View {
    let photos: any PhotoThumbnailProviding
    let members: [HeadDetection]
    let isSelecting: Bool
    let width: CGFloat
    let displayScale: CGFloat
    @Binding var selectedHeadIDs: Set<UUID>
    @Binding var dragSelectionState: PhotoGridDragSelectionState<UUID>?
    @Binding var browserScrollTargetID: UUID?
    let onOpen: (HeadDetection, UIImage?) -> Void

    private let gridSpacing: CGFloat = 2
    private let gridGeometry = FixedColumnPhotoGridGeometry(
        columnCount: 3,
        spacing: 2
    )

    var body: some View {
        ScrollView {
            LazyVGrid(columns: gridGeometry.columns, spacing: gridSpacing) {
                ForEach(members) { head in
                    UnresolvedHeadThumbnailButton(
                        photos: photos,
                        head: head,
                        isSelecting: isSelecting,
                        isSelected: selectedHeadIDs.contains(head.id),
                        onToggleSelection: { toggleHeadSelection(head.id) },
                        onOpen: { onOpen(head, $0) }
                    )
                }
            }
            .photoGridReorderingAnimation(itemIDs: members.map(\.id))
            .scrollTargetLayout()
            .background {
                HorizontalPhotoSelectionInteraction(
                    isEnabled: isSelecting,
                    canBegin: { headIndex(at: $0) != nil },
                    onBegan: updateDragSelection,
                    onChanged: updateDragSelection,
                    onEnded: { dragSelectionState = nil }
                )
            }
            .padding(.vertical, gridSpacing)
        }
        .scrollPosition(id: $browserScrollTargetID, anchor: .center)
        .preheatPhotoThumbnails(targets: preheatTargets, photos: photos)
    }

    private var preheatTargets: [PhotoThumbnailPreheatTarget<UUID>] {
        members.compactMap { head in
            PhotoThumbnailPreheatTarget.square(
                id: head.id,
                assetIdentifier: head.assetIdentifier,
                crop: head.box,
                geometry: gridGeometry,
                containerWidth: width,
                displayScale: displayScale
            )
        }
    }

    private func updateDragSelection(
        at location: PhotoGridSelectionLocation
    ) {
        guard isSelecting,
              let currentIndex = headIndex(at: location),
              let update = PhotoGridDragSelectionState<UUID>.update(
                existing: dragSelectionState,
                currentIndex: currentIndex,
                itemIDs: members.map(\.id),
                selection: selectedHeadIDs
              ) else {
            return
        }
        dragSelectionState = update.state
        guard update.selection != selectedHeadIDs else { return }
        performWithoutAnimation {
            selectedHeadIDs = update.selection
        }
    }

    private func headIndex(
        at location: PhotoGridSelectionLocation
    ) -> Int? {
        gridGeometry.itemIndex(at: location, itemCount: members.count)
    }

    private func toggleHeadSelection(_ headID: UUID) {
        performWithoutAnimation {
            if selectedHeadIDs.contains(headID) {
                selectedHeadIDs.remove(headID)
            } else {
                selectedHeadIDs.insert(headID)
            }
        }
    }
}

extension View {
    @ViewBuilder
    func suggestedCharacterNavigationTitle(
        _ suggestedCharacterName: String?
    ) -> some View {
        if #available(iOS 26.0, *) {
            navigationTitle(suggestedCharacterName ?? "")
                .navigationSubtitle(
                    suggestedCharacterName == nil ? "" : "제안됨"
                )
        } else {
            navigationTitle(suggestedCharacterName ?? "")
        }
    }

    @ViewBuilder
    func activeTopScrollEdgeEffect() -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectStyle(.automatic, for: .top)
                .scrollEdgeEffectHidden(false, for: .top)
        } else {
            self
        }
    }
}
