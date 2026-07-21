import SwiftUI

struct RootView: View {
    @ObservedObject var store: AppStore
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if store.access == .full {
                TabView {
                    AlbumsView(store: store)
                        .tabItem { Label("앨범", systemImage: "photo.on.rectangle.angled") }
                    DiagnosticsView(store: store)
                        .tabItem { Label("진단", systemImage: "gauge.with.dots.needle.67percent") }
                }
            } else {
                PermissionView(store: store)
            }
        }
        .task { await store.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.syncNewAssets() } }
        }
        .alert("오류", isPresented: Binding(
            get: { store.errorMessage != nil },
            set: { if !$0 { store.errorMessage = nil } }
        )) { Button("확인", role: .cancel) {} } message: { Text(store.errorMessage ?? "") }
    }
}

private struct PermissionView: View {
    @ObservedObject var store: AppStore
    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "photo.stack").font(.system(size: 58)).foregroundStyle(.purple)
            Text("사진을 캐릭터별 앨범으로 정리합니다").font(.title2.bold()).multilineTextAlignment(.center)
            Text("이미지와 임베딩은 기기 밖으로 전송되지 않습니다. 전체 라이브러리 접근이 있어야 신규 사진 감지와 시스템 앨범 구성이 가능합니다.")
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
