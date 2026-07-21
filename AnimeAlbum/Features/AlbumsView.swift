import PhotosUI
import SwiftUI

struct AlbumsView: View {
    @ObservedObject var store: AppStore
    @State private var selectedItems: [PhotosPickerItem] = []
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
                                } label: {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if let head = store.heads.first(where: { $0.id == character.representativeHeadID }) {
                                            DetectedHeadThumbnailView(photos: store.photos, head: head)
                                                .frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 16))
                                        } else {
                                            PhotoThumbnailView(photos: store.photos, assetIdentifier: character.representativeAssetIdentifier)
                                                .frame(height: 180).clipShape(RoundedRectangle(cornerRadius: 16))
                                        }
                                        Text(character.label).font(.headline).lineLimit(1)
                                        Text("이미지 \(Set(store.heads.filter { $0.characterID == character.id }.map(\.assetIdentifier)).count)개")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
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
                        maxSelectionCount: AppConstants.maximumInitialAssets,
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
    @ObservedObject var store: AppStore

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
    @ObservedObject var store: AppStore
    @State private var visibleAssetIdentifier: String?
    @State private var assignmentRequest: HeadAssignmentRequest?
    @State private var originalPhotoRequest: OriginalPhotoRequest?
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
        let storedHeadsByID = Dictionary(
            uniqueKeysWithValues: store.heads.map { ($0.id, $0) }
        )
        let resultHeadsByID = Dictionary(
            uniqueKeysWithValues: results.flatMap(\.heads).map { ($0.id, $0) }
        )
        return resultHeadIDs.compactMap {
            storedHeadsByID[$0] ?? resultHeadsByID[$0]
        }
    }

    private var unresolvedReviewGroups: [UnresolvedReviewGroup] {
        let reviewHeadIDs = Set(
            reviewHeads.filter { $0.characterID == nil }.map(\.id)
        )
        var allHeadsByID = Dictionary(
            uniqueKeysWithValues: store.heads.map { ($0.id, $0) }
        )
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
        .navigationDestination(item: $originalPhotoRequest) { request in
            ReviewOriginalPhotoView(
                store: store,
                request: request
            )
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
                    onOpen: { head in
                        originalPhotoRequest = OriginalPhotoRequest(
                            heads: group.heads,
                            initialHeadID: head.id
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
                                onOpen: {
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
        let storedHeadsByID = Dictionary(
            uniqueKeysWithValues: store.heads.map { ($0.id, $0) }
        )
        return result.heads.map { storedHeadsByID[$0.id] ?? $0 }
    }

    private func classifications(
        for heads: [HeadDetection]
    ) -> [LiveHeadClassification] {
        let labelsByID = Dictionary(
            uniqueKeysWithValues: store.characters.map { ($0.id, $0.label) }
        )
        return heads.enumerated().map { index, head in
            LiveHeadClassification(
                id: head.id,
                ordinal: index + 1,
                matchedLabel: head.characterID.flatMap { labelsByID[$0] }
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

private struct OriginalPhotoRequest: Identifiable, Hashable {
    var id: UUID { initialHeadID }
    let heads: [HeadDetection]
    let initialHeadID: UUID
    let assignmentHeadIDs: Set<UUID>?

    init(
        heads: [HeadDetection],
        initialHeadID: UUID,
        assignmentHeadIDs: Set<UUID>? = nil
    ) {
        self.heads = heads
        self.initialHeadID = initialHeadID
        self.assignmentHeadIDs = assignmentHeadIDs
    }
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
    @ObservedObject var store: AppStore
    let request: UnresolvedClusterDetailRequest
    @State private var originalPhotoRequest: OriginalPhotoRequest?
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 4)]

    private var clusterHeads: [HeadDetection] {
        let storedHeadsByID = Dictionary(
            uniqueKeysWithValues: store.heads.map { ($0.id, $0) }
        )
        return request.heads.map { storedHeadsByID[$0.id] ?? $0 }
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
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(memberAssets) { asset in
                    Button {
                        guard let initialHeadID = asset.heads.first?.id else {
                            return
                        }
                        originalPhotoRequest = OriginalPhotoRequest(
                            heads: viewerHeads,
                            initialHeadID: initialHeadID,
                            assignmentHeadIDs: request.assignmentHeadIDs
                        )
                    } label: {
                        SquarePhotoThumbnailView(
                            photos: store.photos,
                            assetIdentifier: asset.assetIdentifier
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("미등록 사진 보기")
                }
            }
            .padding(4)
        }
        .navigationTitle("미등록")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $originalPhotoRequest) { request in
            ReviewOriginalPhotoView(store: store, request: request)
        }
    }
}

private struct CharacterResultStrip: View {
    let title: String
    let heads: [HeadDetection]
    let photos: any PhotoLibraryService
    let onOpen: (HeadDetection) -> Void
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
                            onOpen: { onOpen(head) },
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
    let onOpen: () -> Void
    let onChange: () -> Void

    init(
        photos: any PhotoLibraryService,
        head: HeadDetection,
        count: Int? = nil,
        onOpen: @escaping () -> Void,
        onChange: @escaping () -> Void
    ) {
        self.photos = photos
        self.head = head
        self.count = count
        self.onOpen = onOpen
        self.onChange = onChange
    }

    var body: some View {
        CroppedHeadThumbnailView(photos: photos, head: head)
            .frame(width: 104, height: 104)
            .clipShape(RoundedRectangle(cornerRadius: 16))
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
                            onOpen()
                        default:
                            break
                        }
                    }
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("캐릭터 사진")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: "캐릭터 변경") { onChange() }
    }
}

private struct ReviewOriginalPhotoView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let request: OriginalPhotoRequest
    @State private var selectedHeadID: UUID
    @State private var assignmentRequest: HeadAssignmentRequest?
    @GestureState private var dragTranslation: CGSize = .zero

    init(store: AppStore, request: OriginalPhotoRequest) {
        self.store = store
        self.request = request
        _selectedHeadID = State(initialValue: request.initialHeadID)
    }

    private var heads: [HeadDetection] {
        let storedHeadsByID = Dictionary(
            uniqueKeysWithValues: store.heads.map { ($0.id, $0) }
        )
        return request.heads.map { storedHeadsByID[$0.id] ?? $0 }
    }

    private var selectedIndex: Int {
        heads.firstIndex { $0.id == selectedHeadID } ?? 0
    }

    private var selectedHead: HeadDetection {
        heads[selectedIndex]
    }

    private var selectedClassification: LiveHeadClassification {
        classification(for: selectedHead)
    }

    private var downwardOffset: CGFloat {
        max(0, dragTranslation.height)
    }

    private var viewerScale: CGFloat {
        1 - min(downwardOffset / 1_600, 0.08)
    }

    private var backdropOpacity: Double {
        1 - min(Double(downwardOffset / 600), 0.5)
    }

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .opacity(backdropOpacity)
                .ignoresSafeArea()

            TabView(selection: $selectedHeadID) {
                ForEach(heads) { head in
                    AnalysisPreviewView(
                        photos: store.photos,
                        assetIdentifier: head.assetIdentifier,
                        heads: [head],
                        classifications: [classification(for: head)]
                    ) { _ in
                        presentAssignment()
                    }
                    .tag(head.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            .offset(y: downwardOffset)
            .scaleEffect(viewerScale)
        }
        .contentShape(Rectangle())
        .simultaneousGesture(dismissGesture)
        .animation(.spring(response: 0.3, dampingFraction: 0.86), value: downwardOffset)
        .navigationBarBackButtonHidden(true)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                closeButton
            }

            ToolbarItem(placement: .principal) {
                viewerPageLabelSurface
            }

            ToolbarItem(placement: .topBarTrailing) {
                changeCharacterButton
            }
        }
        .sheet(item: $assignmentRequest) { request in
            HeadAssignmentSheet(store: store, request: request)
        }
    }

    private var closeButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
        }
        .accessibilityLabel("닫기")
    }

    @ViewBuilder
    private var viewerPageLabelSurface: some View {
        if #available(iOS 26.0, *) {
            viewerPageLabel
                .glassEffect(in: .capsule)
        } else {
            viewerPageLabel
                .background(
                    Color(uiColor: .secondarySystemBackground),
                    in: Capsule()
                )
        }
    }

    private var viewerPageLabel: some View {
        VStack(spacing: 2) {
            Text(selectedClassification.matchedLabel ?? "미등록")
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(selectedIndex + 1)/\(heads.count)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 14)
        .frame(minWidth: 60, minHeight: 44, maxHeight: 44)
    }

    private var changeCharacterButton: some View {
        Button {
            presentAssignment()
        } label: {
            Image(systemName: "arrow.triangle.2.circlepath")
        }
        .accessibilityLabel("캐릭터 변경")
    }

    private var dismissGesture: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .updating($dragTranslation) { value, state, _ in
                guard value.translation.height > 0,
                      abs(value.translation.height) > abs(value.translation.width) else {
                    return
                }
                state = value.translation
            }
            .onEnded { value in
                guard value.translation.height > 120,
                      abs(value.translation.height) > abs(value.translation.width) else {
                    return
                }
                dismiss()
            }
    }

    private func classification(
        for head: HeadDetection
    ) -> LiveHeadClassification {
        LiveHeadClassification(
            id: head.id,
            ordinal: 1,
            matchedLabel: head.characterID.flatMap { characterID in
                store.characters.first { $0.id == characterID }?.label
            }
        )
    }

    private func presentAssignment() {
        assignmentRequest = HeadAssignmentRequest(
            headIDs: request.assignmentHeadIDs ?? [selectedHeadID]
        )
    }
}

private struct HeadAssignmentSheet: View {
    @ObservedObject var store: AppStore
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
        store.heads.filter { request.headIDs.contains($0.id) }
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
    @ObservedObject var store: AppStore
    let character: CharacterRecord
    let isSelected: Bool

    private var representative: HeadDetection? {
        store.heads.first { $0.id == character.representativeHeadID }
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
    @ObservedObject var store: AppStore
    let character: CharacterRecord
    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 4)]

    private var memberAssets: [CharacterAlbumAsset] {
        var assetOrder: [String] = []
        var headsByAsset: [String: [HeadDetection]] = [:]

        for head in store.heads where head.characterID == character.id {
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

    var body: some View {
        ScrollView {
            if memberAssets.isEmpty {
                ContentUnavailableView(
                    "앨범이 비어 있습니다",
                    systemImage: "photo.stack"
                )
                .padding(.top, 80)
            } else {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(memberAssets) { asset in
                        NavigationLink {
                            CharacterImageDetailView(
                                store: store,
                                character: character,
                                asset: asset
                            )
                        } label: {
                            SquarePhotoThumbnailView(
                                photos: store.photos,
                                assetIdentifier: asset.assetIdentifier
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(character.label) 사진 보기")
                    }
                }
                .padding(4)
            }
        }
        .navigationTitle(character.label)
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SquarePhotoThumbnailView: View {
    let photos: any PhotoLibraryService
    let assetIdentifier: String

    var body: some View {
        GeometryReader { proxy in
            PhotoThumbnailView(
                photos: photos,
                assetIdentifier: assetIdentifier
            )
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 4))
    }
}

private struct CharacterImageDetailView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let character: CharacterRecord
    let asset: CharacterAlbumAsset

    var body: some View {
        AnalysisPreviewView(
            photos: store.photos,
            assetIdentifier: asset.assetIdentifier,
            heads: asset.heads
        )
        .ignoresSafeArea(edges: .bottom)
        .navigationTitle(character.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Menu {
                Button("미등록으로 이동") {
                    reassign(to: nil)
                }
                ForEach(store.characters.filter { $0.id != character.id }) { target in
                    Button(target.label) {
                        reassign(to: target.id)
                    }
                }
            } label: {
                Label("재분류", systemImage: "arrow.triangle.2.circlepath")
            }
        }
    }

    private func reassign(to characterID: UInt64?) {
        Task {
            if await store.reassignHeads(
                Set(asset.heads.map(\.id)),
                to: characterID
            ) {
                dismiss()
            }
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
    @State private var image: UIImage?
    @State private var isLoading = true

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
