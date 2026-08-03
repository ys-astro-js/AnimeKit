import SwiftUI

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppStore.self) private var store

    var body: some View {
        Group {
            if store.isPreparingInitialContent {
                ProgressView()
            } else if store.access == .full {
                AlbumsView()
            } else {
                PermissionView(store: store)
            }
        }
        .task { await store.start() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { await store.syncNewAssets() }
        }
        .sensoryFeedback(
            .impact(weight: .medium),
            trigger: store.analysisLifecycleEvent
        ) { _, newValue in
            newValue.isStarted
        }
        .sensoryFeedback(
            .success,
            trigger: store.analysisLifecycleEvent
        ) { _, newValue in
            newValue.isCompleted && !newValue.hasNewReviewItems
        }
        .sensoryFeedback(
            .warning,
            trigger: store.analysisLifecycleEvent
        ) { _, newValue in
            newValue.hasNewReviewItems
        }
        .alert("오류", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) { Button("확인") {} } message: { Text(store.errorMessage ?? "") }
    }
}

private struct PermissionView: View {
    let store: AppStore
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.stack")
                .font(.largeTitle)
                .imageScale(.large)
                .foregroundStyle(.purple)
            Text("사진을 캐릭터별 앨범으로 정리합니다").font(.title2.bold()).multilineTextAlignment(.center)
            Text("사진과 정리 정보는 기기 밖으로 전송되지 않습니다. 전체 라이브러리 접근이 있어야 새 사진을 찾아 앨범을 구성할 수 있습니다.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center)
            if store.access == .denied || store.access == .limited {
                Button("설정에서 전체 접근 허용") {
                    UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
                }.buttonStyle(.borderedProminent)
            } else {
                Button("전체 사진 접근 허용") { Task { await store.requestAccess() } }.buttonStyle(.borderedProminent)
            }
        }.padding(32)
    }
}
