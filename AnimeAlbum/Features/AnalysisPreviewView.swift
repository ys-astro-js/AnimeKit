import SwiftUI

struct AnalysisPreviewView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
    let onSelectHead: ((HeadDetection) -> Void)?
    @Environment(\.displayScale) private var displayScale
    @State private var image: UIImage?
    @State private var isLoading = true

    init(
        photos: any PhotoLibraryService,
        assetIdentifier: String,
        heads: [HeadDetection],
        classifications: [LiveHeadClassification] = [],
        onSelectHead: ((HeadDetection) -> Void)? = nil
    ) {
        self.photos = photos
        self.assetIdentifier = assetIdentifier
        self.heads = heads
        self.classifications = classifications
        self.onSelectHead = onSelectHead
    }

    private var classificationsByID: [UUID: LiveHeadClassification] {
        Dictionary(uniqueKeysWithValues: classifications.map { ($0.id, $0) })
    }

    var body: some View {
        GeometryReader { proxy in
            let request = PhotoThumbnailRequest(
                assetIdentifier: assetIdentifier,
                viewSize: proxy.size,
                displayScale: displayScale
            )
            ZStack {
                Rectangle().fill(Color(uiColor: .systemBackground))
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    ForEach(heads) { head in
                        let classification = classificationsByID[head.id]
                        let isRegistered = classification?.isMatched
                            ?? (head.characterID != nil)
                        let annotationColor = CharacterAnnotationStyle.color(
                            isRegistered: isRegistered
                        )
                        let boxRect = ImageGeometry.displayedRect(
                            for: head.box,
                            imageSize: image.size,
                            containerSize: proxy.size
                        )
                        if let onSelectHead {
                            Button {
                                onSelectHead(head)
                            } label: {
                                headOutline(
                                    size: boxRect.size,
                                    color: annotationColor
                                )
                            }
                            .buttonStyle(.plain)
                            .position(x: boxRect.midX, y: boxRect.midY)
                            .accessibilityLabel(
                                "\(classificationsByID[head.id]?.matchedLabel ?? "검토 필요") 캐릭터 변경"
                            )
                        } else {
                            headOutline(
                                size: boxRect.size,
                                color: annotationColor
                            )
                                .position(x: boxRect.midX, y: boxRect.midY)
                        }

                        if let matchedLabel = classification?.matchedLabel {
                            let labelX = min(max(boxRect.midX, 65), proxy.size.width - 65)
                            let labelY = min(
                                boxRect.maxY + CharacterAnnotationStyle.labelCenterOffset,
                                proxy.size.height - CharacterAnnotationStyle.labelCenterOffset
                            )
                            Text(matchedLabel)
                                .font(.caption.bold())
                                .foregroundStyle(.black)
                                .lineLimit(1)
                                .padding(
                                    .horizontal,
                                    CharacterAnnotationStyle.labelHorizontalPadding
                                )
                                .padding(
                                    .vertical,
                                    CharacterAnnotationStyle.labelVerticalPadding
                                )
                                .background(
                                    annotationColor,
                                    in: RoundedRectangle(
                                        cornerRadius: CharacterAnnotationStyle.cornerRadius
                                    )
                                )
                                .position(x: labelX, y: labelY)
                                .allowsHitTesting(false)
                        }
                    }
                } else if isLoading {
                    ProgressView().tint(.primary)
                } else {
                    Label("미리보기를 불러올 수 없음", systemImage: "photo.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.primary)
                }
            }
            .task(id: request) {
                image = nil
                isLoading = true
                guard let request else {
                    isLoading = false
                    return
                }
                let loadedImage = await photos.thumbnail(
                    for: request.assetIdentifier,
                    size: request.size
                )
                guard !Task.isCancelled else { return }
                image = loadedImage
                isLoading = false
            }
        }
    }

    private func headOutline(size: CGSize, color: Color) -> some View {
        RoundedBoundingBoxCorners()
            .stroke(
                color,
                style: StrokeStyle(
                    lineWidth: CharacterAnnotationStyle.lineWidth,
                    lineCap: .round,
                    lineJoin: .round
                )
            )
            .frame(width: size.width, height: size.height)
            .contentShape(
                RoundedRectangle(
                    cornerRadius: CharacterAnnotationStyle.cornerRadius
                )
            )
            .shadow(color: .black.opacity(0.9), radius: 2)
    }
}
