import PhotosUI
import SwiftUI

struct AlbumsView: View {
    let store: AppStore
    @State private var selectedItems: [PhotosPickerItem] = []
    @State private var analysisStatusBarState = AnalysisStatusBarState()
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
            .analysisStatusBar(store: store)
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
        .environment(analysisStatusBarState)
        .onChange(of: store.analysisLifecycleEvent) { _, event in
            if event.isStarted {
                withAnimation(.snappy) {
                    analysisStatusBarState.isDismissed = false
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
