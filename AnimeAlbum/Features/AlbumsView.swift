import PhotosUI
import SwiftUI

struct AlbumsView: View {
    let store: AppStore
    @State private var selectedItems: [PhotosPickerItem] = []
    @Namespace private var characterTransitionNamespace
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if !store.unresolvedHeads.isEmpty {
                        NavigationLink {
                            UnresolvedView(store: store)
                        } label: {
                            UnresolvedBannerView(
                                count: store.unresolvedClusters.isEmpty
                                    ? nil
                                    : store.unresolvedClusters.count,
                                isLoading: store.isClusteringUnresolved
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }

                    if store.characters.isEmpty {
                        ContentUnavailableView("아직 앨범이 없습니다", systemImage: "photo.stack")
                            .padding(.top, 80)
                    } else {
                        LazyVGrid(columns: columns, spacing: 18) {
                            ForEach(store.characters) { character in
                                NavigationLink {
                                    CharacterDetailView(store: store, character: character)
                                        .navigationTransition(
                                            .zoom(
                                                sourceID: character.id,
                                                in: characterTransitionNamespace
                                            )
                                        )
                                } label: {
                                    CharacterAlbumCard(
                                        photos: store.photos,
                                        character: character,
                                        representativeHead: store.headsByID[
                                            character.representativeHeadID
                                        ]
                                    )
                                    .matchedTransitionSource(
                                        id: character.id,
                                        in: characterTransitionNamespace
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }.padding()
                    }
                }
            }
            .refreshable {
                await store.syncNewAssets()
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if store.isAnalyzingAssets || store.hasAnalysisReview {
                    AnalysisStatusFloatingBar(store: store)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                }
            }
            .navigationTitle("캐릭터 앨범")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    PhotosPicker(
                        selection: $selectedItems,
                        maxSelectionCount: AppConstants.maximumPhotoBatchSize,
                        selectionBehavior: .default,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label("사진 추가", systemImage: "photo.badge.plus")
                    }
                    .disabled(store.isBusy)
                }
            }
            .onChange(of: selectedItems) { _, items in
                let assetIdentifiers = items.compactMap(\.itemIdentifier)
                guard !assetIdentifiers.isEmpty else { return }
                selectedItems.removeAll()

                Task {
                    await store.addSelectedAssets(assetIdentifiers)
                }
            }
        }
    }
}

private struct CharacterAlbumCard: View {
    let photos: any PhotoLibraryService
    let character: CharacterRecord
    let representativeHead: HeadDetection?

    var body: some View {
        thumbnail
            .frame(minWidth: 0, maxWidth: .infinity)
            .frame(height: 180)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                nameOverlay
            }
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(character.label)
    }

    @ViewBuilder
    private var thumbnail: some View {
        if let representativeHead {
            CroppedHeadThumbnailView(
                photos: photos,
                head: representativeHead
            )
        } else {
            PhotoThumbnailView(
                photos: photos,
                assetIdentifier: character.representativeAssetIdentifier
            )
        }
    }

    private var nameOverlay: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(
                colors: [.clear, .black.opacity(0.55)],
                startPoint: .top,
                endPoint: .bottom
            )

            Text(verbatim: character.label)
                .font(.headline)
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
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
    }
}

private struct UnresolvedBannerView: View {
    let count: Int?
    let isLoading: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle.badge.questionmark")
                .font(.title2)
                .foregroundStyle(.orange)
            if let count {
                Text("미등록 캐릭터 \(count)명")
                    .font(.headline)
            } else {
                Text("미등록 캐릭터")
                    .font(.headline)
            }
            Spacer()
            if isLoading {
                ProgressView()
            } else {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16)
                .stroke(.orange.opacity(0.35), lineWidth: 1)
        }
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }
}

private struct AnalysisStatusFloatingBar: View {
    let store: AppStore

    private var completedCount: Int {
        store.syncProgress.processed
            + store.syncProgress.skipped
            + store.syncProgress.failed
    }

    private var progressText: String {
        guard store.syncProgress.total > 0 else { return "준비 중" }
        return "\(completedCount)/\(store.syncProgress.total)"
    }

    var body: some View {
        NavigationLink {
            AnalysisStatusView(store: store)
        } label: {
            floatingBarLabel
        }
        .buttonStyle(.plain)
        .accessibilityLabel("사진 정리 현황")
        .accessibilityValue(progressText)
    }

    @ViewBuilder
    private var floatingBarLabel: some View {
        let content = HStack(spacing: 12) {
            CircularAnalysisProgressView(
                progress: store.syncProgress,
                isComplete: !store.isAnalyzingAssets
            )

            Text(store.isAnalyzingAssets ? "사진 정리 중" : "사진 정리 완료")
                .font(.headline)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(progressText)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)

            Image(systemName: "chevron.right")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        .contentShape(Capsule())

        if #available(iOS 26.0, *) {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.background, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color.secondary.opacity(0.2), lineWidth: 0.5)
                }
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        }
    }
}

private struct CircularAnalysisProgressView: View {
    let progress: AnalysisProgress
    let isComplete: Bool

    private var fraction: Double {
        min(max(progress.fraction, 0), 1)
    }

    var body: some View {
        Group {
            if isComplete {
                ZStack {
                    Circle()
                        .fill(Color.accentColor)
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white)
                }
                .transition(.scale.combined(with: .opacity))
            } else {
                ZStack {
                    Circle()
                        .stroke(.secondary.opacity(0.25), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: fraction)
                        .stroke(
                            Color.accentColor,
                            style: StrokeStyle(lineWidth: 3, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.25), value: fraction)
                }
                .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 26, height: 26)
        .animation(.easeInOut(duration: 0.2), value: isComplete)
        .accessibilityHidden(true)
    }
}

private struct AnalysisStatusView: View {
    let store: AppStore
    @State private var visibleAssetIdentifier: String?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var unresolvedClusterRequest: UnresolvedClusterDetailRequest?
    private let carouselSpacing: CGFloat = 12
    private let carouselNeighborPeek: CGFloat = 20

    private var completedCount: Int {
        store.syncProgress.processed
            + store.syncProgress.skipped
            + store.syncProgress.failed
    }

    private var currentAssetIdentifier: String? {
        store.isAnalyzingAssets
            ? store.syncProgress.currentAssetIdentifier
            : nil
    }

    private var results: [LiveAssetClassificationResult] {
        var results = store.syncResults
        if let currentAssetIdentifier,
           !results.contains(where: { $0.assetIdentifier == currentAssetIdentifier }) {
            results.append(
                LiveAssetClassificationResult(
                    assetIdentifier: currentAssetIdentifier,
                    heads: store.currentSyncHeads,
                    classifications: store.currentSyncClassifications
                )
            )
        }
        return results
    }

    private var resultHeadIDs: [UUID] {
        results.flatMap { $0.heads.map(\.id) }
    }

    private var reviewHeads: [HeadDetection] {
        let resultHeadsByID = Dictionary(
            uniqueKeysWithValues: results.flatMap(\.heads).map { ($0.id, $0) }
        )
        return resultHeadIDs.compactMap {
            store.headsByID[$0] ?? resultHeadsByID[$0]
        }
    }

    private var unresolvedReviewGroups: [UnresolvedReviewGroup] {
        let reviewHeadIDs = Set(
            reviewHeads.filter { $0.characterID == nil }.map(\.id)
        )
        var allHeadsByID = store.headsByID
        for head in reviewHeads {
            allHeadsByID[head.id] = head
        }
        return store.unresolvedClusters.compactMap { cluster in
            guard cluster.headIDs.contains(where: reviewHeadIDs.contains) else {
                return nil
            }
            let members = cluster.headIDs.compactMap { allHeadsByID[$0] }
            guard !members.isEmpty else { return nil }
            let representative = members.first {
                $0.id == cluster.representativeHeadID
            } ?? members[0]
            return UnresolvedReviewGroup(
                clusterID: cluster.id,
                assignmentHeadIDs: Set(cluster.headIDs),
                members: members,
                representative: representative
            )
        }
    }

    private var registeredReviewGroups: [CharacterReviewGroup] {
        let headsByCharacterID = Dictionary(
            grouping: reviewHeads.compactMap { head in
                head.characterID.map { ($0, head) }
            },
            by: { $0.0 }
        )
        return store.characters.compactMap { character in
            guard let entries = headsByCharacterID[character.id],
                  !entries.isEmpty else { return nil }
            return CharacterReviewGroup(
                character: character,
                heads: entries.map { $0.1 }
            )
        }
    }

    private var unresolvedReviewHeadCount: Int {
        reviewHeads.filter { $0.characterID == nil }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                statusSummary

                if store.isAnalyzingAssets {
                    currentAnalysis
                } else {
                    completedResults

                    if !reviewHeads.isEmpty {
                        characterResults
                    }
                }
            }
            .padding(16)
        }
        .navigationTitle("사진 정리")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $unresolvedClusterRequest) { request in
            UnresolvedClusterDetailView(store: store, request: request)
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
        }
    }

    @ViewBuilder
    private var currentAnalysis: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("현재 사진")
                .font(.title2.bold())

            if let assetIdentifier = currentAssetIdentifier {
                AnalysisPreviewView(
                    photos: store.photos,
                    assetIdentifier: assetIdentifier,
                    heads: store.currentSyncHeads,
                    classifications: store.currentSyncClassifications
                )
                .frame(height: 280)
                .clipShape(RoundedRectangle(cornerRadius: 20))
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 220)
            }
        }
    }

    @ViewBuilder
    private var completedResults: some View {
        if results.isEmpty {
            ContentUnavailableView(
                "검토할 사진 없음",
                systemImage: "checkmark.circle"
            )
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("정리 결과")
                    .font(.title2.bold())

                GeometryReader { geometry in
                    let sideInset = carouselNeighborPeek + carouselSpacing
                    let cardWidth = max(geometry.size.width - (sideInset * 2), 1)

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: carouselSpacing) {
                            ForEach(results) { result in
                                let heads = reviewedHeads(for: result)
                                AnalysisPreviewView(
                                    photos: store.photos,
                                    assetIdentifier: result.assetIdentifier,
                                    heads: heads,
                                    classifications: classifications(for: heads)
                                ) { head in
                                    assignmentRequest = HeadAssignmentRequest(
                                        headIDs: [head.id]
                                    )
                                }
                                .frame(width: cardWidth, height: 280)
                                .clipShape(RoundedRectangle(cornerRadius: 20))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 20)
                                        .strokeBorder(
                                            Color.primary.opacity(0.18),
                                            lineWidth: 1
                                        )
                                }
                                .id(result.id)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .contentMargins(.horizontal, sideInset, for: .scrollContent)
                    .scrollClipDisabled()
                    .scrollTargetBehavior(CenteredViewAlignedScrollTargetBehavior())
                    .scrollPosition(id: $visibleAssetIdentifier, anchor: .center)
                }
                .frame(height: 280)
            }
        }
    }

    private var characterResults: some View {
        LazyVStack(alignment: .leading, spacing: 24) {
            if unresolvedReviewHeadCount > 0 {
                unresolvedResults
            }

            ForEach(registeredReviewGroups) { group in
                CharacterResultStrip(
                    title: group.character.label,
                    heads: group.heads,
                    photos: store.photos,
                    onOpen: { head, image in
                        photoBrowserRequest = PhotoBrowserRequest(
                            heads: group.heads,
                            initialHeadID: head.id,
                            initialImage: image,
                            title: { _ in group.character.label },
                            transitionCropRect: { $0.box.cgRect }
                        )
                    },
                    onChange: { head in
                        assignmentRequest = HeadAssignmentRequest(
                            headIDs: [head.id]
                        )
                    }
                )
            }
        }
    }

    @ViewBuilder
    private var unresolvedResults: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("미등록")
                .font(.title2.bold())

            if store.isClusteringUnresolved || store.isUpdatingUnresolved {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 112)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(unresolvedReviewGroups) { group in
                            ReviewHeadThumbnail(
                                photos: store.photos,
                                head: group.representative,
                                count: group.members.count,
                                onOpen: { _ in
                                    unresolvedClusterRequest = UnresolvedClusterDetailRequest(
                                        clusterID: group.clusterID,
                                        heads: group.members,
                                        assignmentHeadIDs: group.assignmentHeadIDs
                                    )
                                },
                                onChange: {
                                    assignmentRequest = HeadAssignmentRequest(
                                        headIDs: group.assignmentHeadIDs
                                    )
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func reviewedHeads(
        for result: LiveAssetClassificationResult
    ) -> [HeadDetection] {
        result.heads.map { store.headsByID[$0.id] ?? $0 }
    }

    private func classifications(
        for heads: [HeadDetection]
    ) -> [LiveHeadClassification] {
        return heads.enumerated().map { index, head in
            LiveHeadClassification(
                id: head.id,
                ordinal: index + 1,
                matchedLabel: head.characterID.flatMap { store.characterLabelsByID[$0] }
            )
        }
    }

    private var statusSummary: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(store.isAnalyzingAssets ? "정리 중" : "정리 완료")
                    .font(.title2.bold())
                Spacer()
                if store.syncProgress.total > 0 {
                    Text("\(completedCount)/\(store.syncProgress.total)")
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }

            ProgressView(value: store.syncProgress.fraction)
                .tint(.accentColor)

            HStack(spacing: 20) {
                StatusCount(title: "완료", value: store.syncProgress.processed)
                StatusCount(title: "건너뜀", value: store.syncProgress.skipped)
                StatusCount(title: "실패", value: store.syncProgress.failed)
            }
        }
        .padding(18)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct CenteredViewAlignedScrollTargetBehavior: ScrollTargetBehavior {
    private let base = ViewAlignedScrollTargetBehavior(limitBehavior: .always)

    func updateTarget(
        _ target: inout ScrollTarget,
        context: TargetContext
    ) {
        base.updateTarget(&target, context: context)
        target.anchor = .center
    }
}

private struct HeadAssignmentRequest: Identifiable {
    let id = UUID()
    let headIDs: Set<UUID>
}

private struct UnresolvedClusterDetailRequest: Hashable {
    let clusterID: Int
    let heads: [HeadDetection]
    let assignmentHeadIDs: Set<UUID>
}

private struct UnresolvedReviewGroup: Identifiable {
    var id: Int { clusterID }
    let clusterID: Int
    let assignmentHeadIDs: Set<UUID>
    let members: [HeadDetection]
    let representative: HeadDetection
}

private struct CharacterReviewGroup: Identifiable {
    var id: UInt64 { character.id }
    let character: CharacterRecord
    let heads: [HeadDetection]
}

private struct UnresolvedClusterDetailView: View {
    let store: AppStore
    let request: UnresolvedClusterDetailRequest
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: HeadAssignmentRequest?
    private let gridSpacing: CGFloat = 2

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 150), spacing: gridSpacing)]
    }

    private var clusterHeads: [HeadDetection] {
        request.heads.map { store.headsByID[$0.id] ?? $0 }
    }

    private var memberAssets: [CharacterAlbumAsset] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]

        for head in clusterHeads {
            if headsByAsset[head.assetIdentifier] == nil {
                assetOrder.append(head.assetIdentifier)
            }
            headsByAsset[head.assetIdentifier, default: []].append(head)
        }

        return assetOrder.compactMap { assetIdentifier in
            guard let heads = headsByAsset[assetIdentifier] else { return nil }
            return CharacterAlbumAsset(
                assetIdentifier: assetIdentifier,
                heads: heads
            )
        }
    }

    private var viewerHeads: [HeadDetection] {
        memberAssets.compactMap(\.heads.first)
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: gridSpacing) {
                ForEach(memberAssets) { asset in
                    if let initialHeadID = asset.heads.first?.id {
                        SquarePhotoTransitionButton(
                            photos: store.photos,
                            assetIdentifier: asset.assetIdentifier,
                            sourceID: initialHeadID,
                            accessibilityLabel: "미등록 사진 보기"
                        ) { image in
                            photoBrowserRequest = PhotoBrowserRequest(
                                heads: viewerHeads,
                                initialHeadID: initialHeadID,
                                initialImage: image,
                                title: { _ in "미등록" },
                                actionIDs: { _ in request.assignmentHeadIDs }
                            )
                        }
                    }
                }
            }
            .padding(.vertical, gridSpacing)
        }
        .navigationTitle("미등록")
        .navigationBarTitleDisplayMode(.inline)
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
        }
    }
}

private struct CharacterResultStrip: View {
    let title: String
    let heads: [HeadDetection]
    let photos: any PhotoLibraryService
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
                    }
                }
            }
        }
    }
}

private struct ReviewHeadThumbnail: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    var count: Int?
    let onOpen: (UIImage?) -> Void
    let onChange: () -> Void
    @State private var transitionImage: UIImage?
    @State private var thumbnailImage: UIImage?

    init(
        photos: any PhotoLibraryService,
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
            .clipShape(RoundedRectangle(cornerRadius: 16))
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
                    Text(count, format: .number)
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(.black.opacity(0.7), in: Capsule())
                        .padding(6)
                }
            }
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
}

private struct HeadAssignmentSheet: View {
    let store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: HeadAssignmentRequest
    @State private var isSaving = false

    var body: some View {
        NavigationStack {
            List {
                Button {
                    assign(to: nil)
                } label: {
                    assignmentLabel(
                        title: "미등록",
                        systemImage: "person.crop.circle.badge.questionmark",
                        characterID: nil
                    )
                }
                .buttonStyle(.plain)

                Section("캐릭터") {
                    ForEach(store.characters) { character in
                        Button {
                            assign(to: character.id)
                        } label: {
                            CharacterAssignmentRow(
                                store: store,
                                character: character,
                                isSelected: selectedCharacterID == character.id
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .disabled(isSaving)
            .navigationTitle("캐릭터 변경")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("닫기") { dismiss() }
                }
            }
            .overlay {
                if isSaving {
                    savingIndicator
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var savingIndicator: some View {
        if #available(iOS 26.0, *) {
            ProgressView()
                .padding(20)
                .glassEffect(in: .rect(cornerRadius: 16))
        } else {
            ProgressView()
                .padding(20)
                .background(.background, in: RoundedRectangle(cornerRadius: 16))
        }
    }

    private var selectedCharacterID: UInt64? {
        let heads = selectedHeads
        guard let first = heads.first?.characterID,
              heads.allSatisfy({ $0.characterID == first }) else {
            return nil
        }
        return first
    }

    private var selectedHeads: [HeadDetection] {
        request.headIDs.compactMap { store.headsByID[$0] }
    }

    private var isUnregisteredSelected: Bool {
        !selectedHeads.isEmpty
            && selectedHeads.allSatisfy { $0.characterID == nil }
    }

    private func assignmentLabel(
        title: String,
        systemImage: String,
        characterID: UInt64?
    ) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .frame(width: 52, height: 52)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 10))
            Text(title)
            Spacer()
            if characterID == nil && isUnregisteredSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
    }

    private func assign(to characterID: UInt64?) {
        isSaving = true
        Task {
            defer { isSaving = false }
            if await store.reassignHeads(request.headIDs, to: characterID) {
                dismiss()
            }
        }
    }
}

private struct CharacterAssignmentRow: View {
    let store: AppStore
    let character: CharacterRecord
    let isSelected: Bool

    private var representative: HeadDetection? {
        store.headsByID[character.representativeHeadID]
    }

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if let representative {
                    CroppedHeadThumbnailView(
                        photos: store.photos,
                        head: representative
                    )
                } else {
                    PhotoThumbnailView(
                        photos: store.photos,
                        assetIdentifier: character.representativeAssetIdentifier
                    )
                }
            }
            .frame(width: 52, height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            Text(character.label)
            Spacer()
            if isSelected {
                Image(systemName: "checkmark")
                    .foregroundStyle(Color.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}

private struct StatusCount: View {
    let title: String
    let value: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value, format: .number)
                .font(.headline.monospacedDigit())
        }
    }
}

private struct CharacterAlbumAsset: Identifiable {
    var id: String { assetIdentifier }
    let assetIdentifier: String
    let heads: [HeadDetection]
}

private struct CharacterDetailView: View {
    let store: AppStore
    let character: CharacterRecord
    @State private var photoBrowserRequest: PhotoBrowserRequest?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var showsNavigationTitle = false
    private let gridSpacing: CGFloat = 2
    private let navigationTitleRevealProgress: CGFloat = 0.72

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 150), spacing: gridSpacing)]
    }

    private var memberAssets: [CharacterAlbumAsset] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]

        for head in store.headsByCharacterID[character.id, default: []] {
            if headsByAsset[head.assetIdentifier] == nil {
                assetOrder.append(head.assetIdentifier)
            }
            headsByAsset[head.assetIdentifier, default: []].append(head)
        }

        return assetOrder.compactMap { assetIdentifier in
            guard let heads = headsByAsset[assetIdentifier] else { return nil }
            return CharacterAlbumAsset(
                assetIdentifier: assetIdentifier,
                heads: heads
            )
        }
    }

    private var photoBrowserItems: [PhotoBrowserItem] {
        memberAssets.compactMap { asset in
            guard let sourceID = asset.heads.first?.id else { return nil }
            return PhotoBrowserItem(
                id: sourceID,
                assetIdentifier: asset.assetIdentifier,
                title: character.label,
                actionIDs: Set(asset.heads.map(\.id)),
                annotationHeads: asset.heads,
                transitionCropRect: nil
            )
        }
    }

    private var heroAssetIdentifiers: [String] {
        let identifiers = memberAssets.map(\.assetIdentifier)
        return identifiers.isEmpty
            ? [character.representativeAssetIdentifier]
            : identifiers
    }

    var body: some View {
        GeometryReader { proxy in
            let heroHeight = max(proxy.size.height / 2, 1)

            ScrollView {
                LazyVStack(spacing: gridSpacing) {
                    CharacterHeroSlideshow(
                        photos: store.photos,
                        assetIdentifiers: heroAssetIdentifiers,
                        characterName: character.label,
                        imageCount: memberAssets.count
                    )
                    .frame(
                        width: proxy.size.width,
                        height: heroHeight
                    )

                    if memberAssets.isEmpty {
                        ContentUnavailableView(
                            "앨범이 비어 있습니다",
                            systemImage: "photo.stack"
                        )
                        .padding(.top, 80)
                    } else {
                        LazyVGrid(columns: columns, spacing: gridSpacing) {
                            ForEach(memberAssets) { asset in
                                if let sourceID = asset.heads.first?.id {
                                    SquarePhotoTransitionButton(
                                        photos: store.photos,
                                        assetIdentifier: asset.assetIdentifier,
                                        sourceID: sourceID,
                                        accessibilityLabel: "\(character.label) 사진 보기"
                                    ) { image in
                                        photoBrowserRequest = PhotoBrowserRequest(
                                            items: photoBrowserItems,
                                            initialItemID: sourceID,
                                            initialImage: image
                                        )
                                    }
                                }
                            }
                        }
                        .padding(.bottom, gridSpacing)
                    }
                }
            }
            .onScrollGeometryChange(for: Bool.self) { geometry in
                let offset = max(
                    0,
                    geometry.contentOffset.y + geometry.contentInsets.top
                )
                return offset / heroHeight >= navigationTitleRevealProgress
            } action: { _, shouldShowTitle in
                guard showsNavigationTitle != shouldShowTitle else { return }
                withAnimation(.easeInOut(duration: 0.2)) {
                    showsNavigationTitle = shouldShowTitle
                }
            }
            .controlsTopScrollEdgeEffect(
                isHidden: !showsNavigationTitle
            )
        }
        .ignoresSafeArea(edges: .top)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(
            showsNavigationTitle ? .visible : .hidden,
            for: .navigationBar
        )
        .toolbar {
            ToolbarItem(placement: .principal) {
                if showsNavigationTitle {
                    Text(verbatim: character.label)
                        .font(.headline)
                        .lineLimit(1)
                        .transition(.opacity)
                }
            }
        }
        .background {
            PhotoBrowserPresentationHost(
                photos: store.photos,
                request: $photoBrowserRequest
            ) { headIDs in
                assignmentRequest = HeadAssignmentRequest(headIDs: headIDs)
            }
            .frame(width: 0, height: 0)
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
        }
    }
}

private extension View {
    @ViewBuilder
    func controlsTopScrollEdgeEffect(isHidden: Bool) -> some View {
        if #available(iOS 26.0, *) {
            scrollEdgeEffectHidden(isHidden, for: .top)
        } else {
            self
        }
    }
}

private struct CharacterHeroSlideshow: View {
    let photos: any PhotoLibraryService
    let assetIdentifiers: [String]
    let characterName: String
    let imageCount: Int
    @State private var currentIndex = 0
    @State private var images: [String: UIImage] = [:]

    private var currentAssetIdentifier: String? {
        guard assetIdentifiers.indices.contains(currentIndex) else { return nil }
        return assetIdentifiers[currentIndex]
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle()
                    .fill(.quaternary)

                if let currentAssetIdentifier,
                   let image = images[currentAssetIdentifier] {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: proxy.size.width,
                            height: proxy.size.height,
                            alignment: .top
                        )
                        .clipped()
                        .id(currentAssetIdentifier)
                        .transition(.opacity)
                } else {
                    ProgressView()
                }

                LinearGradient(
                    colors: [.clear, .black.opacity(0.55)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 4) {
                    Spacer()

                    Text(verbatim: characterName)
                        .font(.largeTitle.bold())
                        .lineLimit(2)

                    Text("이미지 \(imageCount.formatted())장")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.82))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.bottom, 22)
                .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipped()
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(characterName)
        .accessibilityValue("이미지 \(imageCount)장")
        .task(id: assetIdentifiers) {
            await playSlideshow()
        }
    }

    @MainActor
    private func playSlideshow() async {
        currentIndex = 0
        images.removeAll(keepingCapacity: true)
        guard !assetIdentifiers.isEmpty else { return }

        await loadImage(at: currentIndex)
        guard assetIdentifiers.count > 1 else { return }

        while !Task.isCancelled {
            do {
                try await Task.sleep(for: .seconds(2))
            } catch {
                return
            }

            let nextIndex = (currentIndex + 1) % assetIdentifiers.count
            await loadImage(at: nextIndex)
            guard !Task.isCancelled else { return }

            withAnimation(.easeInOut(duration: 0.65)) {
                currentIndex = nextIndex
            }
        }
    }

    @MainActor
    private func loadImage(at index: Int) async {
        guard assetIdentifiers.indices.contains(index) else { return }
        let identifier = assetIdentifiers[index]
        guard images[identifier] == nil else { return }

        let image = await photos.thumbnail(
            for: identifier,
            size: CGSize(width: 1_600, height: 1_600)
        )
        guard !Task.isCancelled, let image else { return }
        images[identifier] = image
    }
}

private struct SquarePhotoTransitionButton: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    let sourceID: UUID
    let accessibilityLabel: String
    let onOpen: (UIImage?) -> Void
    @State private var transitionImage: UIImage?

    var body: some View {
        Button {
            onOpen(transitionImage)
        } label: {
            GeometryReader { proxy in
                ZStack {
                    Rectangle().fill(.quaternary)
                    if let transitionImage {
                        Image(uiImage: transitionImage)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height)
                .clipped()
                .overlay {
                    PhotoBrowserThumbnailSource(
                        id: sourceID,
                        image: transitionImage,
                        cornerRadius: 4
                    )
                    .allowsHitTesting(false)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .task(id: assetIdentifier) {
            transitionImage = await photos.thumbnail(
                for: assetIdentifier,
                size: CGSize(width: 900, height: 900)
            )
        }
    }
}

struct PhotoThumbnailView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { ProgressView() }
        }
        .clipped()
        .task(id: assetIdentifier) { image = await photos.thumbnail(for: assetIdentifier, size: CGSize(width: 500, height: 500)) }
    }
}

struct CroppedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    var onSourceImageLoaded: ((UIImage) -> Void)? = nil
    var onCroppedImageLoaded: ((UIImage) -> Void)? = nil
    @State private var image: UIImage?
    @State private var isLoading = true
    private static let croppedImageCache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        cache.totalCostLimit = 128 * 1_024 * 1_024
        return cache
    }()

    var body: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if isLoading {
                ProgressView()
            } else {
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
        .clipped()
        .task(id: head.id) {
            image = nil
            isLoading = true
            guard let source = await photos.thumbnail(
                for: head.assetIdentifier,
                size: CGSize(width: 900, height: 900)
            ), !Task.isCancelled else {
                isLoading = false
                return
            }
            onSourceImageLoaded?(source)
            let cacheKey = head.id.uuidString as NSString
            if let cached = Self.croppedImageCache.object(forKey: cacheKey) {
                image = cached
                onCroppedImageLoaded?(cached)
                isLoading = false
                return
            }
            let box = head.box
            let croppedImage = await Task.detached(priority: .userInitiated) {
                autoreleasepool {
                    try? ImageTensorFactory.croppedImage(
                        image: source,
                        normalizedBox: box
                    )
                }
            }.value
            guard !Task.isCancelled else { return }
            image = croppedImage
            if let croppedImage {
                let pixelCount = croppedImage.cgImage.map {
                    $0.width * $0.height
                } ?? 0
                Self.croppedImageCache.setObject(
                    croppedImage,
                    forKey: cacheKey,
                    cost: pixelCount * 4
                )
                onCroppedImageLoaded?(croppedImage)
            }
            isLoading = false
        }
        .accessibilityLabel("캐릭터 크롭")
    }
}

struct DetectedHeadThumbnailView: View {
    let photos: any PhotoLibraryService
    let head: HeadDetection
    @State private var image: UIImage?

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Rectangle().fill(.black)
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                    let boxRect = ImageGeometry.displayedRect(
                        for: head.box,
                        imageSize: image.size,
                        containerSize: proxy.size
                    )
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: proxy.size))
                        path.addRect(boxRect)
                    }
                    .fill(.black.opacity(0.48), style: FillStyle(eoFill: true))
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(.yellow, lineWidth: 3)
                        .frame(width: boxRect.width, height: boxRect.height)
                        .position(x: boxRect.midX, y: boxRect.midY)
                        .shadow(color: .black.opacity(0.8), radius: 1)
                } else {
                    ProgressView().tint(.white)
                }
            }
        }
        .clipped()
        .task(id: head.id) {
            image = await photos.thumbnail(for: head.assetIdentifier, size: CGSize(width: 700, height: 700))
        }
        .accessibilityLabel("감지된 캐릭터")
    }

}
