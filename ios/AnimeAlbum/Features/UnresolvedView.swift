import SwiftUI

struct UnresolvedView: View {
    let store: AppStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSelecting = false
    @State private var selectedClusterIDs = Set<Int>()
    @State private var selectedCluster: ClusterResult?
    @State private var isDeleteConfirmationPresented = false

    var body: some View {
        UnresolvedClusterGrid(clusters: store.unresolvedClusters) { cluster in
            UnresolvedClusterButton(
                store: store,
                cluster: cluster,
                isSelecting: isSelecting,
                isSelected: selectedClusterIDs.contains(cluster.id)
            ) {
                openOrToggle(cluster)
            }
        }
        .overlay {
            if store.unresolvedClusters.isEmpty {
                if store.isClusteringUnresolved || store.isUpdatingUnresolved {
                    ProgressView()
                } else if !store.unresolvedHeads.isEmpty {
                    ContentUnavailableView(
                        "검토 필요 캐릭터 처리 실패",
                        systemImage: "exclamationmark.triangle"
                    )
                } else {
                    ContentUnavailableView(
                        "검토 필요 캐릭터 없음",
                        systemImage: "checkmark.circle"
                    )
                }
            }
        }
        .navigationTitle("검토 필요")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            if #available(iOS 26.0, *) {
                if isSelecting {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(role: .close) {
                            toggleSelecting()
                        }
                    }
                } else {
                    ToolbarItem(placement: .topBarTrailing) {
                        beginSelectionButton
                    }
                }
            } else {
                ToolbarItem(placement: .topBarTrailing) {
                    selectionModeButton
                }
            }

            if isSelecting {
                if #available(iOS 26.0, *) {
                    ToolbarItem(
                        id: "merge-selected-clusters",
                        placement: .bottomBar
                    ) {
                        mergeSelectionButton
                    }

                    ToolbarSpacer(.flexible, placement: .bottomBar)

                    ToolbarItem(
                        id: "delete-selected-clusters",
                        placement: .bottomBar
                    ) {
                        deleteSelectionButton
                    }
                } else {
                    ToolbarItemGroup(placement: .bottomBar) {
                        mergeSelectionButton
                        Spacer()
                        deleteSelectionButton
                    }
                }
            }
        }
        .navigationDestination(item: $selectedCluster) { cluster in
            UnresolvedClusterDetailView(store: store, cluster: cluster)
        }
        .onChange(of: Set(store.unresolvedClusters.map(\.id))) {
            _, availableClusterIDs in
            selectedClusterIDs.formIntersection(availableClusterIDs)
        }
    }

    @ViewBuilder
    private var selectionModeButton: some View {
        if isSelecting {
            Button {
                toggleSelecting()
            } label: {
                Label("선택 종료", systemImage: "xmark")
            }
        } else {
            beginSelectionButton
        }
    }

    private var beginSelectionButton: some View {
        Button("선택") {
            toggleSelecting()
        }
        .disabled(store.unresolvedClusters.isEmpty || store.isBusy)
    }

    private var mergeSelectionButton: some View {
        Button {
            mergeSelection()
        } label: {
            Label("병합", systemImage: "arrow.trianglehead.merge")
        }
        .disabled(selectedClusterIDs.count < 2 || store.isBusy)
    }

    private var deleteSelectionButton: some View {
        Button(role: .destructive) {
            isDeleteConfirmationPresented = true
        } label: {
            Label("삭제", systemImage: "trash")
        }
        .disabled(selectedClusterIDs.isEmpty || store.isBusy)
        .confirmationDialog(
            "선택한 항목을 검토 목록에서 제거할까요?",
            isPresented: $isDeleteConfirmationPresented,
            titleVisibility: .visible
        ) {
            Button("삭제", role: .destructive) {
                deleteSelection()
            }
            Button("취소", role: .cancel) {}
        }
    }

    private func toggleSelecting() {
        withAnimation(reduceMotion ? nil : .snappy) {
            isSelecting.toggle()
            if !isSelecting {
                selectedClusterIDs.removeAll()
            }
        }
    }

    private func openOrToggle(_ cluster: ClusterResult) {
        if isSelecting {
            toggleSelection(cluster.id)
        } else {
            selectedCluster = cluster
        }
    }

    private func toggleSelection(_ clusterID: Int) {
        performWithoutAnimation {
            if selectedClusterIDs.contains(clusterID) {
                selectedClusterIDs.remove(clusterID)
            } else {
                selectedClusterIDs.insert(clusterID)
            }
        }
    }

    private func mergeSelection() {
        let clusterIDs = selectedClusterIDs
        Task {
            if await store.mergeUnresolvedClusters(clusterIDs) {
                performWithoutAnimation {
                    selectedClusterIDs.removeAll()
                    isSelecting = false
                }
            }
        }
    }

    private func deleteSelection() {
        let clusterIDs = selectedClusterIDs
        Task {
            if await store.deleteUnresolvedClusters(clusterIDs) {
                performWithoutAnimation {
                    selectedClusterIDs.removeAll()
                    isSelecting = false
                }
            }
        }
    }
}

struct UnresolvedClusterGrid<Content: View>: View {
    let clusters: [ClusterResult]
    @ViewBuilder let content: (ClusterResult) -> Content
    private let columnSpacing: CGFloat = 16
    private let rowSpacing: CGFloat = 18

    private var columns: [GridItem] {
        Array(
            repeating: GridItem(.flexible(), spacing: columnSpacing),
            count: 2
        )
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: rowSpacing) {
                ForEach(clusters, id: \.representativeHeadID) { cluster in
                    content(cluster)
                }
            }
            .padding()
        }
    }
}
