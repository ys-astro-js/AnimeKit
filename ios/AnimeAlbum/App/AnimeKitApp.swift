import SwiftUI

@main
@MainActor
struct AnimeKitApp: App {
    @State private var store: AppStore

    init() {
        let photos = PhotosLibraryService()
        _store = State(initialValue: AppStore(
            inference: DeferredInferenceEngine {
                try ONNXInferenceEngine()
            },
            clustering: OPTICSClusteringService(),
            repository: DeferredCharacterRepository {
                try ObjectBoxCharacterRepository()
            },
            photos: photos,
            initialAccess: PhotosLibraryService.currentAuthorizationStatus()
        ))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
        }
    }
}
