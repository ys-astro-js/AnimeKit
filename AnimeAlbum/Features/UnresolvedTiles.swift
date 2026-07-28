import SwiftUI
import UIKit

struct UnresolvedClusterTile: View {
    let store: AppStore
    let cluster: ClusterResult

    private var representative: HeadDetection? {
        store.headsByID[cluster.representativeHeadID]
    }

    private var matchedCharacterLabel: String? {
        guard let characterID = cluster.characterMatch?.characterID else {
            return nil
        }
        return store.characterLabelsByID[characterID]
    }

    var body: some View {
        thumbnail
            .overlay(alignment: .bottomLeading) {
                clusterMetadataOverlay
            }
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let representative {
            SquareCroppedHeadThumbnailView(
                photos: store.photos,
                head: representative
            )
        } else {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
        }
    }

    private var clusterMetadataOverlay: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )

            HStack(spacing: 8) {
                if let matchedCharacterLabel,
                   let matchPercentage = cluster.characterMatch?.matchPercentage {
                    Text(verbatim: matchedCharacterLabel)
                        .lineLimit(1)
                        .truncationMode(.tail)

                    Spacer(minLength: 8)

                    Text("\(matchPercentage)%")
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                } else {
                    Spacer(minLength: 8)

                    Text(cluster.headIDs.count, format: .number)
                        .monospacedDigit()
                        .fixedSize(horizontal: true, vertical: false)
                }
            }
            .font(.headline)
            .foregroundStyle(.white)
            .frame(
                minWidth: 0,
                maxWidth: .infinity,
                minHeight: 0,
                maxHeight: .infinity,
                alignment: .bottomLeading
            )
            .padding(.leading, 16)
            .padding(.trailing, 12)
            .padding(.bottom, 12)
            .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
        }
        .frame(height: 72)
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}

struct UnresolvedClusterButton: View {
    let store: AppStore
    let cluster: ClusterResult
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void

    private var accessibilityLabel: String {
        guard isSelecting else {
            guard let match = cluster.characterMatch,
                  let label = store.characterLabelsByID[match.characterID] else {
                return "\(cluster.headIDs.count)개 항목, 검토 필요 캐릭터 그룹 열기"
            }
            return "\(label) 추정 \(match.matchPercentage)퍼센트, 검토 필요 캐릭터 그룹 열기"
        }
        return isSelected ? "캐릭터 선택 해제" : "캐릭터 선택"
    }

    var body: some View {
        Button(action: onTap) {
            UnresolvedClusterTile(
                store: store,
                cluster: cluster
            )
            .overlay {
                SelectionThumbnailOverlay(
                    isSelected: isSelecting && isSelected
                )
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(NoAnimationSelectionButtonStyle())
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .accessibilityLabel(accessibilityLabel)
    }
}

struct SquareCroppedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    var transitionSourceID: UUID? = nil
    var onSourceImageLoaded: ((UIImage) -> Void)? = nil
    @State private var transitionThumbnail: UIImage?

    var body: some View {
        GeometryReader { proxy in
            CroppedHeadThumbnailView(
                photos: photos,
                head: head,
                onSourceImageLoaded: onSourceImageLoaded,
                onCroppedImageLoaded: { transitionThumbnail = $0 }
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay {
            if let transitionSourceID {
                PhotoBrowserThumbnailSource(
                    id: transitionSourceID,
                    image: transitionThumbnail,
                    cornerRadius: 4
                )
                .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
    }
}

struct UnresolvedHeadThumbnailButton: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    let isSelecting: Bool
    let isSelected: Bool
    let onToggleSelection: () -> Void
    let onOpen: (UIImage?) -> Void
    @State private var sourceImage: UIImage?

    var body: some View {
        Button(action: performAction) {
            SquareCroppedHeadThumbnailView(
                photos: photos,
                head: head,
                transitionSourceID: head.id,
                onSourceImageLoaded: { sourceImage = $0 }
            )
            .overlay {
                SelectionThumbnailOverlay(isSelected: isSelecting && isSelected)
            }
        }
        .buttonStyle(NoAnimationSelectionButtonStyle())
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        guard isSelecting else { return "검토 필요 캐릭터 사진 보기" }
        return isSelected ? "캐릭터 선택 해제" : "캐릭터 선택"
    }

    private func performAction() {
        if isSelecting {
            onToggleSelection()
        } else {
            onOpen(sourceImage)
        }
    }
}

struct SelectionThumbnailOverlay: View {
    let isSelected: Bool

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 4)
                .fill(.black.opacity(isSelected ? 0.45 : 0))

            Image(systemName: "checkmark.circle.fill")
                .font(.title2)
                .foregroundStyle(.blue)
                .background(.white, in: Circle())
                .padding(6)
                .opacity(isSelected ? 1 : 0)
        }
        .allowsHitTesting(false)
        .transaction { transaction in
            transaction.animation = nil
            transaction.disablesAnimations = true
        }
    }
}

struct NoAnimationSelectionButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
