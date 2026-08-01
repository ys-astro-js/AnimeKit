import SwiftUI

@main
struct AnimeAlbumApp: App {
    @State private var store: AppStore?
    @State private var bootstrapErrorMessage: String?
    @State private var hasStartedBootstrap = false

    var body: some Scene {
        WindowGroup {
            Group {
                if let store {
                    RootView()
                        .environment(store)
                }
                else if let bootstrapErrorMessage {
                    BootstrapErrorView(message: bootstrapErrorMessage)
                } else {
                    ProgressView("초기화 중")
                }
            }
            .task { await initializeStoreIfNeeded() }
        }
    }

    @MainActor
    private func initializeStoreIfNeeded() async {
        guard !hasStartedBootstrap else { return }
        hasStartedBootstrap = true
        do {
            let inference = try await Task.detached(priority: .userInitiated) {
                try ONNXInferenceEngine()
            }.value
            let repository = try await Task.detached(priority: .userInitiated) {
                try ObjectBoxCharacterRepository()
            }.value
            store = AppStore(
                inference: inference,
                clustering: OPTICSClusteringService(),
                repository: repository,
                photos: PhotosLibraryService()
            )
        } catch {
            bootstrapErrorMessage = error.localizedDescription
        }
    }
}

private struct BootstrapErrorView: View {
    let message: String

    var body: some View {
        ContentUnavailableView(
            "초기화 실패",
            systemImage: "exclamationmark.triangle",
            description: Text(message)
        )
            .padding()
    }
}
