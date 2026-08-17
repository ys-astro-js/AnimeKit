import SwiftUI

struct AnalysisPreviewView: View {
    let photos: any PhotoThumbnailProviding
    let assetIdentifier: String
    let heads: [HeadDetection]
    let onSelectHead: ((HeadDetection) -> Void)?
    private let scalingMode: ImageGeometry.ScalingMode
    private let classificationsByID: [UUID: LiveHeadClassification]
    @Environment(\.displayScale) private var displayScale
    @Environment(\.scenePhase) private var scenePhase
    @State private var image: UIImage?
    @State private var isLoading = true

    init(
        photos: any PhotoThumbnailProviding,
        assetIdentifier: String,
        heads: [HeadDetection],
        classifications: [LiveHeadClassification] = [],
        scalingMode: ImageGeometry.ScalingMode = .fit,
        onSelectHead: ((HeadDetection) -> Void)? = nil
    ) {
        self.photos = photos
        self.assetIdentifier = assetIdentifier
        self.heads = heads
        self.onSelectHead = onSelectHead
        self.scalingMode = scalingMode
        classificationsByID = Dictionary(
            uniqueKeysWithValues: classifications.map { ($0.id, $0) }
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let containerRect = CGRect(origin: .zero, size: proxy.size)
            let request = PhotoThumbnailRequest(
                assetIdentifier: assetIdentifier,
                viewSize: proxy.size,
                displayScale: displayScale
            )
            ZStack {
                Rectangle().fill(Color(uiColor: .systemBackground))
                if let image {
                    let imageRect = ImageGeometry.scaledRect(
                        imageSize: image.size,
                        containerSize: proxy.size,
                        mode: scalingMode
                    )
                    Image(uiImage: image)
                        .resizable()
                        .frame(
                            width: imageRect.width,
                            height: imageRect.height
                        )
                        .position(
                            x: imageRect.midX,
                            y: imageRect.midY
                        )
                    ForEach(heads) { head in
                        let classification = classificationsByID[head.id]
                        let isRegistered = classification?.isMatched
                            ?? (head.characterID != nil)
                        let annotationColor = CharacterAnnotationStyle.color(
                            isRegistered: isRegistered
                        )
                        let boxRect = ImageGeometry.displayedRect(
                            for: head.box,
                            in: imageRect
                        )
                        if boxRect.intersects(containerRect) {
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
                                .position(
                                    x: boxRect.midX,
                                    y: boxRect.midY
                                )
                                .accessibilityLabel(
                                    "\(classificationsByID[head.id]?.matchedLabel ?? "검토 필요") 캐릭터 변경"
                                )
                            } else {
                                headOutline(
                                    size: boxRect.size,
                                    color: annotationColor
                                )
                                .position(
                                    x: boxRect.midX,
                                    y: boxRect.midY
                                )
                            }

                            if let matchedLabel = classification?.matchedLabel {
                                let labelX = min(
                                    max(boxRect.midX, 65),
                                    proxy.size.width - 65
                                )
                                let labelY = min(
                                    boxRect.maxY
                                        + CharacterAnnotationStyle.labelCenterOffset,
                                    proxy.size.height
                                        - CharacterAnnotationStyle.labelCenterOffset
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
                                            cornerRadius:
                                                CharacterAnnotationStyle.cornerRadius
                                        )
                                    )
                                    .position(x: labelX, y: labelY)
                                    .allowsHitTesting(false)
                            }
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
            .clipped()
            .task(
                id: PhotoImageLoadTaskID(
                    request: request,
                    scenePhase: scenePhase
                )
            ) {
                guard scenePhase == .active else { return }
                guard let request else {
                    if image == nil {
                        isLoading = false
                    }
                    return
                }
                if image == nil {
                    isLoading = true
                }
                let loadedImage = await photos.thumbnail(
                    for: request.assetIdentifier,
                    size: request.size
                )
                guard !Task.isCancelled else { return }
                if let loadedImage {
                    image = loadedImage
                }
                isLoading = false
            }
            .onChange(of: request) { _, _ in
                image = nil
                isLoading = true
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
