import SwiftUI

struct UnresolvedView: View {
    @ObservedObject var store: AppStore
    var body: some View {
        NavigationStack {
            List(store.unresolvedHeads) { head in
                UnresolvedRow(store: store, head: head)
            }
            .overlay {
                if store.unresolvedHeads.isEmpty {
                    ContentUnavailableView("미등록 캐릭터 없음", systemImage: "checkmark.circle", description: Text("새로 확인이 필요한 캐릭터가 여기에 표시됩니다."))
                }
            }
            .navigationTitle("미등록 캐릭터")
        }
    }
}

private struct UnresolvedRow: View {
    @ObservedObject var store: AppStore
    let head: HeadDetection
    @State private var label = ""
    var body: some View {
        HStack(spacing: 12) {
            DetectedHeadThumbnailView(photos: store.photos, head: head)
                .frame(width: 72, height: 72).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading) {
                Menu("기존 캐릭터에 할당") {
                    ForEach(store.characters) { character in
                        Button(character.label) { Task { await store.assignUnresolved(head.id, to: character.id) } }
                    }
                }
                HStack {
                    TextField("새 캐릭터 이름", text: $label).textFieldStyle(.roundedBorder)
                    Button("등록") { Task { await store.registerUnresolved(head.id, label: label) } }.disabled(label.isEmpty)
                }
            }
        }.padding(.vertical, 4)
    }
}
