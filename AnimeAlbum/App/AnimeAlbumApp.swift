import SwiftUI

@main
struct AnimeAlbumApp: App {
    @StateObject private var bootstrap = AppBootstrap()

    var body: some Scene {
        WindowGroup {
            Group {
                if let store = bootstrap.store { RootView(store: store) }
                else { BootstrapErrorView(message: bootstrap.errorMessage ?? "앱 초기화 중…") }
            }
        }
    }
}

@MainActor
final class AppBootstrap: ObservableObject {
    @Published var store: AppStore?
    @Published var errorMessage: String?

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
        ContentUnavailableView("초기화 실패", systemImage: "exclamationmark.triangle", description: Text(message))
            .padding()
    }
}
