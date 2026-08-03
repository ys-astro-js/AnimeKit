import SwiftUI
import UIKit

struct CharacterResultStrip: View {
    let title: String
    let heads: [HeadDetection]
    let photos: any PhotoThumbnailProviding
    @Binding var browserScrollTargetID: UUID?
    let onOpen: (HeadDetection, UIImage?) -> Void
    let onChange: (HeadDetection) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.title2.bold())

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(heads) { head in
                        ReviewHeadThumbnail(
                            photos: photos,
                            head: head,
                            onOpen: { image in onOpen(head, image) },
                            onChange: { onChange(head) }
                        )
                        .id(head.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollPosition(id: $browserScrollTargetID, anchor: .center)
        }
    }
}

struct ReviewHeadThumbnail: View {
    let photos: any PhotoThumbnailProviding
    let head: HeadDetection
    var count: Int?
    let onOpen: (UIImage?) -> Void
    let onChange: () -> Void
    @State private var transitionImage: UIImage?
    @State private var thumbnailImage: UIImage?

    init(
        photos: any PhotoThumbnailProviding,
        head: HeadDetection,
        count: Int? = nil,
        onOpen: @escaping (UIImage?) -> Void,
        onChange: @escaping () -> Void
    ) {
        self.photos = photos
        self.head = head
        self.count = count
        self.onOpen = onOpen
        self.onChange = onChange
    }

    var body: some View {
        CroppedHeadThumbnailView(
            photos: photos,
            head: head,
            onSourceImageLoaded: { transitionImage = $0 },
            onCroppedImageLoaded: { thumbnailImage = $0 }
        )
            .frame(width: 104, height: 104)
            .overlay {
                PhotoBrowserThumbnailSource(
                    id: head.id,
                    image: thumbnailImage,
                    cornerRadius: 16
                )
                .allowsHitTesting(false)
            }
            .overlay(alignment: .bottomTrailing) {
                if let count {
                    countOverlay(count)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .gesture(
                LongPressGesture(minimumDuration: 0.5, maximumDistance: 10)
                    .exclusively(before: TapGesture())
                    .onEnded { value in
                        switch value {
                        case .first(true):
                            onChange()
                        case .second:
                            onOpen(transitionImage)
                        default:
                            break
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("캐릭터 사진")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen(transitionImage) }
            .accessibilityAction(named: "캐릭터 변경") { onChange() }
    }

    private func countOverlay(_ count: Int) -> some View {
        ZStack(alignment: .bottomTrailing) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )

            Text(count, format: .number)
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(.white)
                .frame(
                    minWidth: 0,
                    maxWidth: .infinity,
                    minHeight: 0,
                    maxHeight: .infinity,
                    alignment: .bottomTrailing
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
