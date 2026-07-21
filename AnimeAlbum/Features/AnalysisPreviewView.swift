import SwiftUI

struct AnalysisPreviewView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
    let onSelectHead: ((HeadDetection) -> Void)?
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
            ZStack {
                Rectangle().fill(Color(uiColor: .systemBackground))
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    ForEach(heads) { head in
                        let boxRect = ImageGeometry.displayedRect(
                            for: head.box,
                            imageSize: image.size,
                            containerSize: proxy.size
                        )
                        if let onSelectHead {
                            Button {
                                onSelectHead(head)
                            } label: {
                                headOutline(size: boxRect.size)
                            }
                            .buttonStyle(.plain)
                            .position(x: boxRect.midX, y: boxRect.midY)
                            .accessibilityLabel(
                                "\(classificationsByID[head.id]?.matchedLabel ?? "미등록") 캐릭터 변경"
                            )
                        } else {
                            headOutline(size: boxRect.size)
                                .position(x: boxRect.midX, y: boxRect.midY)
                        }

                        if let classification = classificationsByID[head.id] {
                            let labelX = min(max(boxRect.midX, 65), proxy.size.width - 65)
                            let labelY = min(boxRect.maxY + 15, proxy.size.height - 15)
                            Text(classification.matchedLabel ?? "미등록")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(
                                    classification.isMatched ? Color.green.opacity(0.9) : Color.orange.opacity(0.9),
                                    in: Capsule()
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
        }
        .task(id: assetIdentifier) {
            image = nil
            isLoading = true
            let loadedImage = await photos.thumbnail(
                for: assetIdentifier,
                size: CGSize(width: 1_200, height: 1_200)
            )
            guard !Task.isCancelled else { return }
            image = loadedImage
            isLoading = false
        }
    }

    private func headOutline(size: CGSize) -> some View {
        RoundedRectangle(cornerRadius: 4)
            .stroke(.yellow, lineWidth: 3)
            .frame(width: size.width, height: size.height)
            .contentShape(RoundedRectangle(cornerRadius: 4))
            .shadow(color: .black.opacity(0.9), radius: 2)
    }
}
