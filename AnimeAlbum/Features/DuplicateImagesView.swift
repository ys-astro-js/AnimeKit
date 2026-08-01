import SwiftUI
import UIKit

struct DuplicateImagesView: View {
    let store: AppStore
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var viewerGroup: DuplicateImageGroup?
    @State private var mergingGroupID: DuplicateImageGroup.ID?

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 24) {
                DuplicateImageBenchmarkSection(
                    benchmark: store.duplicateImageScanBenchmark,
                    isRunning: store.isLoadingDuplicateImages,
                    isDisabled: store.isBusy
                ) {
                    Task {
                        await store.runDuplicateImageBenchmark()
                    }
                }

                if store.duplicateImageGroups.isEmpty {
                    if store.hasDuplicateImageScanError {
                        ContentUnavailableView {
                            Label(
                                "중복 이미지를 확인할 수 없습니다",
                                systemImage: "exclamationmark.triangle"
                            )
                        } actions: {
                            Button("다시 시도") {
                                Task {
                                    await store.refreshDuplicateImages()
                                }
                            }
                            .disabled(
                                store.isLoadingDuplicateImages
                                    || store.isBusy
                            )
                        }
                        .containerRelativeFrame(.vertical)
                    } else {
                        ContentUnavailableView {
                            Label(
                                "중복 이미지가 없습니다",
                                systemImage: "checkmark.circle"
                            )
                        }
                        .containerRelativeFrame(.vertical)
                    }
                } else {
                    ForEach(store.duplicateImageGroups) { group in
                        DuplicateImageGroupSection(
                            store: store,
                            group: group,
                            isMerging: mergingGroupID == group.id,
                            onOpen: { asset, sourceID, image in
                                openViewer(
                                    group: group,
                                    asset: asset,
                                    sourceID: sourceID,
                                    image: image
                                )
                            },
                            onMerge: { keeperIdentifier in
                                await merge(
                                    group,
                                    keeping: keeperIdentifier
                                )
                            }
                        )
                    }
                }
            }
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .refreshable {
            await store.refreshDuplicateImages()
        }
        .navigationTitle("중복됨")
        .navigationBarTitleDisplayMode(.large)
        .photoBrowser(
            photos: store.photos,
            request: $photoBrowserRequest,
            onPerformAction: { headIDs in
                guard let group = viewerGroup,
                      let headID = headIDs.first,
                      let keeperIdentifier = store.headsByID[headID]?
                        .assetIdentifier else {
                    return
                }
                Task {
                    await merge(group, keeping: keeperIdentifier)
                    viewerGroup = nil
                }
            }
        )
    }

    @MainActor
    private func openViewer(
        group: DuplicateImageGroup,
        asset: PhotoAssetDetails,
        sourceID: UUID,
        image: UIImage?
    ) {
        let items = group.assets.compactMap {
            candidate -> PhotoBrowserItem? in
            guard let candidateSourceID = store.headsByAssetIdentifier[
                candidate.assetIdentifier
            ]?.first?.id else {
                return nil
            }
            return PhotoBrowserItem(
                id: candidateSourceID,
                assetIdentifier: candidate.assetIdentifier,
                title: "\(candidate.pixelWidth) × \(candidate.pixelHeight)",
                subtitle: candidate.format,
                actionIDs: [candidateSourceID],
                annotationHeads: [],
                transitionCropRect: nil
            )
        }
        guard !items.isEmpty else { return }
        viewerGroup = group
        photoBrowserRequest = PhotoBrowserRequest(
            items: items,
            initialItemID: sourceID,
            initialImage: image,
            actionConfiguration: .duplicateMerge
        )
    }

    @MainActor
    private func merge(
        _ group: DuplicateImageGroup,
        keeping keeperIdentifier: String
    ) async {
        guard mergingGroupID == nil,
              !store.isLoadingDuplicateImages else {
            return
        }
        mergingGroupID = group.id
        defer {
            if mergingGroupID == group.id {
                mergingGroupID = nil
            }
        }

        let didMerge = await store.mergeDuplicateImages(
            in: group,
            keeping: keeperIdentifier
        )
        guard didMerge else { return }
        withAnimation {
            store.duplicateImageGroups.removeAll { $0.id == group.id }
        }
    }
}

private struct DuplicateImageBenchmarkSection: View {
    let benchmark: DuplicateImageScanBenchmark?
    let isRunning: Bool
    let isDisabled: Bool
    let onRun: () -> Void

    var body: some View {
        GroupBox("성능 벤치마크") {
            VStack(spacing: 12) {
                if isRunning {
                    ProgressView("측정 중")
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if let benchmark {
                    VStack(spacing: 8) {
                        benchmarkRow(
                            "처리 이미지",
                            value: "\(benchmark.imageCount)장"
                        )
                        benchmarkRow(
                            "준비",
                            value: formattedSeconds(
                                benchmark.preparationSeconds
                            )
                        )
                        benchmarkRow(
                            "사진 로딩",
                            value: formattedSeconds(
                                benchmark.imageLoadingSeconds
                            )
                        )
                        benchmarkRow(
                            "PDQ 해시",
                            value: formattedSeconds(benchmark.hashingSeconds)
                        )
                        benchmarkRow(
                            "비교/그룹화",
                            value: formattedSeconds(
                                benchmark.comparisonSeconds
                            )
                        )
                        benchmarkRow(
                            "기타",
                            value: formattedSeconds(benchmark.otherSeconds)
                        )

                        Divider()

                        benchmarkRow(
                            "총 처리시간",
                            value: formattedSeconds(benchmark.totalSeconds)
                        )
                        benchmarkRow(
                            "처리량",
                            value: String(
                                format: "%.2f장/초",
                                benchmark.imagesPerSecond
                            )
                        )
                    }
                }

                Button(benchmark == nil ? "측정" : "다시 측정") {
                    onRun()
                }
                .buttonStyle(.bordered)
                .disabled(isRunning || isDisabled)
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .padding(.horizontal, 16)
    }

    private func benchmarkRow(
        _ title: String,
        value: String
    ) -> some View {
        LabeledContent(title) {
            Text(value)
                .monospacedDigit()
        }
    }

    private func formattedSeconds(_ seconds: TimeInterval) -> String {
        String(format: "%.3f초", seconds)
    }
}

private struct DuplicateImageGroupSection: View {
    let store: AppStore
    let group: DuplicateImageGroup
    let isMerging: Bool
    let onOpen: (PhotoAssetDetails, UUID, UIImage?) -> Void
    let onMerge: @MainActor (String) async -> Void
    @State private var isConfirmationPresented = false

    private let columns = Array(
        repeating: GridItem(.flexible(), spacing: 2),
        count: 3
    )

    private var gridItems: [DuplicateImageGridItem] {
        group.assets.compactMap { asset in
            store.headsByAssetIdentifier[asset.assetIdentifier]?.first.map {
                DuplicateImageGridItem(asset: asset, sourceID: $0.id)
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(group.assets.count)개 중복 이미지")
                    .font(.headline)

                Spacer()

                mergeButton
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(gridItems) { item in
                    DuplicateImageGridButton(
                        photos: store.photos,
                        asset: item.asset,
                        sourceID: item.sourceID
                    ) { image in
                        onOpen(item.asset, item.sourceID, image)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mergeButton: some View {
        mergeConfirmationTrigger
            .buttonStyle(.bordered)
            .disabled(store.isBusy)
    }

    private var mergeConfirmationTrigger: some View {
        Button {
            isConfirmationPresented = true
        } label: {
            Text("병합")
                .opacity(isMerging ? 0 : 1)
                .overlay {
                    if isMerging {
                        ProgressView()
                            .controlSize(.small)
                    }
            }
        }
        .accessibilityLabel(isMerging ? "병합 중" : "병합")
        .confirmationDialog(
            "최고 해상도 이미지만 유지하고 나머지 이미지는 삭제됩니다.",
            isPresented: $isConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("병합", role: .destructive) {
                mergeRecommendedImage()
            }
            Button("취소", role: .cancel) {}
        }
    }

    private func mergeRecommendedImage() {
        guard let keeperIdentifier =
            group.recommendedKeeperIdentifier else {
            return
        }
        Task { await onMerge(keeperIdentifier) }
    }
}

private struct DuplicateImageGridItem: Identifiable {
    var id: String { asset.id }
    let asset: PhotoAssetDetails
    let sourceID: UUID
}

private struct DuplicateImageGridButton: View {
    let photos: any PhotoThumbnailProviding
    let asset: PhotoAssetDetails
    let sourceID: UUID
    let onOpen: (UIImage?) -> Void

    var body: some View {
        SquarePhotoTransitionButton(
            photos: photos,
            assetIdentifier: asset.assetIdentifier,
            sourceID: sourceID,
            accessibilityLabel: "중복 이미지 보기",
            onOpen: onOpen
        )
        .overlay(alignment: .bottomLeading) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                Text("\(asset.pixelWidth) × \(asset.pixelHeight)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(
                        minWidth: 0,
                        maxWidth: .infinity,
                        minHeight: 0,
                        maxHeight: .infinity,
                        alignment: .bottomLeading
                    )
                    .padding(.horizontal, 8)
                    .padding(.bottom, 7)
                    .shadow(color: .black.opacity(0.4), radius: 1, y: 1)
            }
            .frame(height: 48)
            .frame(minWidth: 0, maxWidth: .infinity)
            .allowsHitTesting(false)
        }
        .accessibilityValue(
            "\(asset.pixelWidth) 곱하기 \(asset.pixelHeight)"
        )
    }
}
