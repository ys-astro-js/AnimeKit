import SwiftUI
import Observation

@main
struct AnimeAlbumApp: App {
    @State private var bootstrap = AppBootstrap()

    var body: some Scene {
        WindowGroup {
            Group {
                if let store = bootstrap.store { RootView(store: store) }
                else if let errorMessage = bootstrap.errorMessage {
                    BootstrapErrorView(message: errorMessage)
                } else {
                    ProgressView("초기화 중")
                }
            }
        }
    }
}

@MainActor
@Observable
final class AppBootstrap {
    var store: AppStore?
    var errorMessage: String?

    init() {
        Task { await initialize() }
    }

    private func initialize() async {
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
            errorMessage = error.localizedDescription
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
