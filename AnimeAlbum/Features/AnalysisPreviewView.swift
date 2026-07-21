import SwiftUI

struct AnalysisPreviewView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    let heads: [HeadDetection]
    let classifications: [LiveHeadClassification]
    let analysisProgress: AnalysisProgress?
    @State private var image: UIImage?
    @State private var isLoading = true

    init(
        photos: any PhotoLibraryService,
        assetIdentifier: String,
        heads: [HeadDetection],
        classifications: [LiveHeadClassification] = [],
        analysisProgress: AnalysisProgress? = nil
    ) {
        self.photos = photos
        self.assetIdentifier = assetIdentifier
        self.heads = heads
        self.classifications = classifications
        self.analysisProgress = analysisProgress
    }

    private var classificationsByID: [UUID: LiveHeadClassification] {
        Dictionary(uniqueKeysWithValues: classifications.map { ($0.id, $0) })
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.black)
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
                        let isEmbeddingComplete = analysisProgress != nil
                            && head.embedding.count == AppConstants.embeddingDimensions
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(
                                isEmbeddingComplete ? .green : .yellow,
                                lineWidth: 3
                            )
                            .frame(width: boxRect.width, height: boxRect.height)
                            .position(x: boxRect.midX, y: boxRect.midY)
                            .shadow(color: .black.opacity(0.9), radius: 2)
                            .animation(.easeInOut(duration: 0.2), value: head.embedding.count)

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
                        }
                    }
                } else if isLoading {
                    ProgressView().tint(.white)
                } else {
                    Label("미리보기를 불러올 수 없음", systemImage: "photo.badge.exclamationmark")
                        .font(.caption)
                        .foregroundStyle(.white)
                }

                if let analysisProgress {
                    AnalysisProgressOverlay(progress: analysisProgress)
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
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
}

private struct AnalysisProgressOverlay: View {
    let progress: AnalysisProgress

    private var completedCount: Int {
        progress.processed + progress.skipped + progress.failed
    }

    private var fraction: Double {
        guard progress.total > 0 else { return 0 }
        return min(1, Double(completedCount) / Double(progress.total))
    }

    var body: some View {
        HStack(spacing: 6) {
            ZStack {
                Circle()
                    .stroke(.white.opacity(0.3), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 16, height: 16)

            Text("\(completedCount)/\(progress.total)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.black.opacity(0.65), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("분류 상태")
        .accessibilityValue("\(completedCount)/\(progress.total)")
    }
}
