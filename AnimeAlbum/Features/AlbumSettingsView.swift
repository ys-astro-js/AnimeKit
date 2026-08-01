import SwiftUI

struct AlbumSettingsView: View {
    let store: AppStore
    let onReset: @MainActor () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isResetConfirmationPresented = false

    var body: some View {
        List {
            Section("앨범 관리") {
                Button(role: .destructive) {
                    isResetConfirmationPresented = true
                } label: {
                    Label("앱 초기화", systemImage: "trash")
                }
                .disabled(store.isBusy)
            }
        }
        .navigationTitle("설정")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                if #available(iOS 26.0, *) {
                    Button(role: .close) {
                        dismiss()
                    }
                } else {
                    Button {
                        dismiss()
                    } label: {
                        Label("닫기", systemImage: "xmark")
                    }
                }
            }
        }
        .alert(
            "앱을 초기화할까요?",
            isPresented: $isResetConfirmationPresented
        ) {
            Button("취소", role: .cancel) {}
            Button("초기화", role: .destructive) {
                Task { await onReset() }
            }
        } message: {
            Text("원본 사진과 사진 앱의 앨범은 삭제되지 않습니다.")
        }
    }
}

