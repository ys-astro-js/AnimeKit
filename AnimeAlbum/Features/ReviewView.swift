import Photos
import PhotosUI
import SwiftUI

struct ReviewView: View {
    @ObservedObject var store: AppStore
    let onPublished: () -> Void
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var rematchThreshold = Double(AppConstants.opticsMaxEpsilon)
    @State private var rematchResult: String?
    @State private var showResetConfirmation = false
    @State private var showClusterDeleteConfirmation = false
    @State private var pendingClusterDeletionIDs = Set<Int>()

    private var selectedAssetIdentifiers: [String] {
        selectedItems.compactMap(\.itemIdentifier)
    }

    private var labeledClusterCount: Int {
        store.clusters.filter { !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
    }

    private var unlabeledClusterCount: Int {
        store.clusters.count - labeledClusterCount
    }

    private var pendingHeadDeletionCount: Int {
        store.clusters
            .filter { pendingClusterDeletionIDs.contains($0.id) }
            .reduce(0) { $0 + $1.headIDs.count }
    }

    private var trimmedLabels: [String] {
        store.clusters.map { $0.label.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private var duplicateLabels: [String] {
        Dictionary(grouping: trimmedLabels.filter { !$0.isEmpty }, by: { $0 })
            .filter { $0.value.count > 1 }
            .map(\.key)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var canPublish: Bool {
        labeledClusterCount > 0 && duplicateLabels.isEmpty
    }

    var body: some View {
        NavigationStack {
            List {
                if store.isAnalyzing {
                    if let assetIdentifier = store.progress.currentAssetIdentifier {
                        AnalysisPreviewView(
                            photos: store.photos,
                            assetIdentifier: assetIdentifier,
                            heads: store.currentAnalysisHeads,
                            analysisProgress: store.progress
                        )
                        .frame(height: 280)
                        .accessibilityLabel("현재 분석 중인 사진")
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
                if store.clusters.isEmpty, !store.isAnalyzing {
                    ContentUnavailableView(
                        "분석할 이미지를 선택하세요",
                        systemImage: "photo.on.rectangle.angled",
                        description: Text("사진 앱에서 최대 1,000장을 직접 고르거나 최신 사진을 자동 분석할 수 있습니다.")
                    )
                    Section("초기 분석 범위") {
                        PhotosPicker(
                            selection: $selectedItems,
                            maxSelectionCount: AppConstants.maximumInitialAssets,
                            selectionBehavior: .default,
                            matching: .images,
                            photoLibrary: .shared()
                        ) {
                            Label("사진 선택", systemImage: "photo.badge.plus")
                        }
                        .photosPickerStyle(.presentation)
                        Text("사진을 여러 장 선택한 뒤 ‘추가’를 누르세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if !selectedItems.isEmpty {
                            LabeledContent("선택", value: "\(selectedAssetIdentifiers.count)장")
                            Button("선택한 사진 분석 시작") {
                                let identifiers = selectedAssetIdentifiers
                                Task { await store.startInitialAnalysis(assetIdentifiers: identifiers) }
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(selectedAssetIdentifiers.isEmpty)
                            Button("선택 지우기", role: .destructive) { selectedItems.removeAll() }
                        }
                        Button("최신 사진 최대 1,000장 자동 분석") {
                            Task { await store.startInitialAnalysis() }
                        }
                    }
                }
                if !store.clusters.isEmpty {
                    Section("검토 초기화") {
                        Button {
                            Task {
                                rematchResult = nil
                                let count = await store.reclusterUnassignedHeads()
                                rematchResult = "현재 임베딩으로 클러스터 \(count)개를 다시 계산했습니다."
                            }
                        } label: {
                            if store.isReclustering {
                                HStack { ProgressView(); Text("클러스터링 다시 계산 중") }
                            } else {
                                Label("클러스터링만 다시 계산", systemImage: "arrow.counterclockwise")
                            }
                        }
                        .disabled(store.isReviewBusy)

                        Button("현재 검토 삭제 후 사진 다시 선택", systemImage: "trash", role: .destructive) {
                            showResetConfirmation = true
                        }
                        .disabled(store.isReviewBusy)

                    }

                    Section("라벨 기준 재매칭") {
                        LabeledContent("기준", value: "라벨 \(labeledClusterCount)개 · 미분류 \(unlabeledClusterCount)개")
                        Slider(value: $rematchThreshold, in: 0.15...0.30, step: 0.005) {
                            Text("CCIP 거리 임계값")
                        }
                        LabeledContent("거리 임계값", value: rematchThreshold.formatted(.number.precision(.fractionLength(3))))
                        Button {
                            Task {
                                rematchResult = nil
                                let count = await store.rematchUnlabeledClusters(threshold: Float(rematchThreshold))
                                rematchResult = count > 0
                                    ? "미분류 클러스터 \(count)개를 라벨된 캐릭터에 병합했습니다."
                                    : "현재 임계값에서 매칭되는 미분류 클러스터가 없습니다."
                            }
                        } label: {
                            if store.isRematching {
                                HStack { ProgressView(); Text("벡터 재비교 중") }
                            } else {
                                Label("미분류를 라벨 기준으로 재매칭", systemImage: "arrow.triangle.merge")
                            }
                        }
                        .disabled(labeledClusterCount == 0 || unlabeledClusterCount == 0 || store.isReviewBusy)
                        if let rematchResult {
                            Text(rematchResult).font(.caption).foregroundStyle(.secondary)
                        }
                    }

                    Section("Photos 앨범 생성") {
                        LabeledContent("생성 대상", value: "\(labeledClusterCount)개")
                        if !duplicateLabels.isEmpty {
                            Label("중복 라벨: \(duplicateLabels.joined(separator: ", "))", systemImage: "arrow.triangle.merge")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        Button {
                            Task {
                                if await store.publishClusters() > 0 { onPublished() }
                            }
                        } label: {
                            if store.isPublishing {
                                HStack { ProgressView(); Text(store.publishingStatus) }
                            } else {
                                Label("Photos에 캐릭터 앨범 생성", systemImage: "photo.badge.plus")
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                        .disabled(!canPublish || store.isReviewBusy)
                    }
                }
                if !store.clusters.isEmpty {
                    Section("클러스터 검토") {
                        ForEach(store.clusters) { cluster in
                            HStack(spacing: 12) {
                                selectionButton(cluster.id)
                                NavigationLink {
                                    ClusterDetailView(store: store, clusterID: cluster.id)
                                } label: {
                                    HStack(spacing: 12) {
                                        if let head = store.heads.first(where: { $0.id == cluster.representativeHeadID }) {
                                            DetectedHeadThumbnailView(photos: store.photos, head: head)
                                                .frame(width: 88, height: 72)
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                        }
                                        VStack(alignment: .leading) {
                                            let displayLabel = cluster.label.trimmingCharacters(in: .whitespacesAndNewlines)
                                            Text(displayLabel.isEmpty ? "이름 미지정" : displayLabel).font(.headline)
                                            Text("캐릭터 \(cluster.headIDs.count)개").font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                            }
                            .swipeActions {
                                Button("삭제", systemImage: "trash", role: .destructive) {
                                    requestClusterDeletion([cluster.id])
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("분류 검토")
            .safeAreaInset(edge: .top, spacing: 0) {
                if !store.selectedClusterIDs.isEmpty {
                    HStack(spacing: 12) {
                        Text("\(store.selectedClusterIDs.count)개 선택")
                            .font(.headline)
                        Spacer()
                        Button("삭제", systemImage: "trash", role: .destructive) {
                            requestClusterDeletion(store.selectedClusterIDs)
                        }
                        .buttonStyle(.bordered)
                        .disabled(store.isReviewBusy)
                        Button("병합", systemImage: "arrow.triangle.merge") {
                            Task { await store.mergeSelectedClusters() }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(store.selectedClusterIDs.count < 2 || store.isReviewBusy)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.regularMaterial)
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
            .confirmationDialog(
                "현재 분류 검토를 삭제할까요?",
                isPresented: $showResetConfirmation,
                titleVisibility: .visible
            ) {
                Button("미분류 분석 삭제", role: .destructive) {
                    Task {
                        _ = await store.resetCurrentReviewAnalysis()
                        selectedItems.removeAll()
                        rematchResult = nil
                    }
                }
                Button("취소", role: .cancel) {}
            } message: {
                Text("현재 검토 중인 미분류 캐릭터와 처리 기록만 삭제합니다. 이미 확정한 캐릭터와 Photos 시스템 앨범은 유지됩니다.")
            }
            .confirmationDialog(
                "선택한 클러스터를 삭제할까요?",
                isPresented: $showClusterDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button("클러스터 \(pendingClusterDeletionIDs.count)개 삭제", role: .destructive) {
                    let clusterIDs = pendingClusterDeletionIDs
                    pendingClusterDeletionIDs.removeAll()
                    Task { await store.discardClusters(clusterIDs) }
                }
                Button("취소", role: .cancel) { pendingClusterDeletionIDs.removeAll() }
            } message: {
                Text("포함된 캐릭터 \(pendingHeadDeletionCount)개를 현재 분석에서 제외합니다. 사진 원본과 이미 생성한 앨범은 삭제되지 않습니다.")
            }
        }
    }

    private func requestClusterDeletion(_ clusterIDs: Set<Int>) {
        guard !clusterIDs.isEmpty else { return }
        pendingClusterDeletionIDs = clusterIDs
        showClusterDeleteConfirmation = true
    }

    private func selectionButton(_ id: Int) -> some View {
        Button {
            if store.selectedClusterIDs.contains(id) { store.selectedClusterIDs.remove(id) }
            else { store.selectedClusterIDs.insert(id) }
        } label: {
            Image(systemName: store.selectedClusterIDs.contains(id) ? "checkmark.circle.fill" : "circle")
                .font(.title3)
                .foregroundStyle(store.selectedClusterIDs.contains(id) ? .purple : .secondary)
                .frame(width: 36, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.selectedClusterIDs.contains(id) ? "클러스터 선택 해제" : "클러스터 선택")
    }
}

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

private struct ClusterDetailView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let clusterID: Int
    private let columns = [GridItem(.adaptive(minimum: 100), spacing: 8)]

    private var cluster: ClusterResult? { store.clusters.first { $0.id == clusterID } }

    private var label: Binding<String> {
        Binding(
            get: { cluster?.label ?? "" },
            set: { store.setLabel($0, clusterID: clusterID) }
        )
    }

    var body: some View {
        ScrollView {
            if let cluster {
                VStack(alignment: .leading, spacing: 16) {
                    TextField("캐릭터 이름", text: label)
                        .textFieldStyle(.roundedBorder)
                    Text("분리할 캐릭터를 선택하세요").font(.caption).foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(store.heads.filter { cluster.headIDs.contains($0.id) }) { head in
                            DetectedHeadThumbnailView(photos: store.photos, head: head)
                                .frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(alignment: .topTrailing) {
                                    Image(systemName: store.selectedHeadIDs.contains(head.id) ? "checkmark.circle.fill" : "circle")
                                        .padding(6).foregroundStyle(.white, .purple)
                                }
                                .onTapGesture {
                                    if store.selectedHeadIDs.contains(head.id) { store.selectedHeadIDs.remove(head.id) }
                                    else { store.selectedHeadIDs.insert(head.id) }
                                }
                        }
                    }
                    Button("선택 항목을 새 캐릭터로 분리") { Task { await store.splitSelectedHeads(from: clusterID) } }
                        .buttonStyle(.bordered).disabled(store.selectedHeadIDs.isEmpty)
                }.padding()
            }
        }
        .navigationTitle("클러스터")
        .toolbar { Button("완료") { dismiss() } }
        .onDisappear { store.selectedHeadIDs.removeAll() }
    }
}
