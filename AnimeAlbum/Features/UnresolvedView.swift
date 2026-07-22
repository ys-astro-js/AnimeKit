import SwiftUI

struct UnresolvedView: View {
    let store: AppStore
    @State private var isSelecting = false
    @State private var selectedClusterIDs = Set<Int>()
    @State private var isDeleteConfirmationPresented = false
    @State private var navigationCluster: ClusterResult?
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
                ForEach(
                    store.unresolvedClusters,
                    id: \.id
                ) { cluster in
                    UnresolvedClusterButton(
                        store: store,
                        cluster: cluster,
                        isSelecting: isSelecting,
                        isSelected: selectedClusterIDs.contains(cluster.id)
                    ) {
                        openOrToggle(cluster)
                    }
                }
            }
            .padding()
        }
        .overlay {
            if store.unresolvedClusters.isEmpty {
                if store.isClusteringUnresolved || store.isUpdatingUnresolved {
                    ProgressView()
                } else if !store.unresolvedHeads.isEmpty {
                    ContentUnavailableView(
                        "미등록 캐릭터 처리 실패",
                        systemImage: "exclamationmark.triangle"
                    )
                } else {
                    ContentUnavailableView(
                        "미등록 캐릭터 없음",
                        systemImage: "checkmark.circle"
                    )
                }
            }
        }
        .navigationTitle("미등록 캐릭터")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $navigationCluster) { cluster in
            UnresolvedClusterDetailView(
                store: store,
                cluster: cluster
            )
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(isSelecting ? "완료" : "선택") {
                    performWithoutAnimation {
                        isSelecting.toggle()
                        if !isSelecting {
                            selectedClusterIDs.removeAll()
                        }
                    }
                }
                .disabled(store.unresolvedClusters.isEmpty || store.isBusy)
            }

            ToolbarItemGroup(placement: .bottomBar) {
                Button {
                    mergeSelection()
                } label: {
                    Label("병합", systemImage: "square.stack.3d.up")
                }
                .disabled(selectedClusterIDs.count < 2 || store.isBusy)
                .opacity(isSelecting ? 1 : 0)
                .allowsHitTesting(isSelecting)
                .accessibilityHidden(!isSelecting)

                Spacer()

                Button(role: .destructive) {
                    isDeleteConfirmationPresented = true
                } label: {
                    Label("삭제", systemImage: "trash")
                }
                .disabled(selectedClusterIDs.isEmpty || store.isBusy)
                .opacity(isSelecting ? 1 : 0)
                .allowsHitTesting(isSelecting)
                .accessibilityHidden(!isSelecting)
                .confirmationDialog(
                    "선택한 미등록 캐릭터 삭제",
                    isPresented: $isDeleteConfirmationPresented,
                    titleVisibility: .visible
                ) {
                    Button("삭제", role: .destructive) {
                        deleteSelection()
                    }
                    Button("취소", role: .cancel) {}
                }
            }
        }
        .onChange(of: Set(store.unresolvedClusters.map(\.id))) {
            _, availableClusterIDs in
            selectedClusterIDs.formIntersection(availableClusterIDs)
        }
    }

    private func openOrToggle(_ cluster: ClusterResult) {
        if isSelecting {
            toggleSelection(cluster.id)
        } else {
            navigationCluster = cluster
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
