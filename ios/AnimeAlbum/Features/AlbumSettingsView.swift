import CoreTransferable
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct AlbumSettingsView: View {
    let store: AppStore
    let onResetCharacterData: @MainActor () async -> Void
    let onResetAlbums: @MainActor () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isCharacterDataResetConfirmationPresented = false
    @State private var isAlbumResetConfirmationPresented = false
    @State private var exportItem: CharacterDataTransferItem?
    @State private var isExporterPresented = false
    @State private var isImporterPresented = false
    @State private var pendingImport: CharacterDataArchive?
    @State private var isImportModeSelectionPresented = false
    @State private var characterDataErrorMessage: String?

    var body: some View {
        List {
            Section {
                Button {
                    isImporterPresented = true
                } label: {
                    Label(
                        "캐릭터 데이터 불러오기",
                        systemImage: "square.and.arrow.down"
                    )
                }
                .disabled(store.isBusy)
                .confirmationDialog(
                    "기존 데이터와 병합할까요, 불러온 데이터로 대치할까요?",
                    isPresented: $isImportModeSelectionPresented,
                    titleVisibility: .visible
                ) {
                    Button("병합") {
                        applyPendingImport(mode: .merge)
                    }
                    Button("대치", role: .destructive) {
                        applyPendingImport(mode: .replace)
                    }
                    Button("취소", role: .cancel) {
                        pendingImport = nil
                    }
                }

                Button {
                    prepareExport()
                } label: {
                    Label(
                        "캐릭터 데이터 내보내기",
                        systemImage: "square.and.arrow.up"
                    )
                }
                .disabled(store.isBusy)

            } header: {
                Text("백업 및 복원")
            } footer: {
                Text("캐릭터의 이름과 특징 정보만 저장됩니다.")
            }

            Section("초기화") {
                Button(role: .destructive) {
                    isCharacterDataResetConfirmationPresented = true
                } label: {
                    Label(
                        "캐릭터 데이터 초기화",
                        systemImage: "person.slash"
                    )
                    .foregroundStyle(.red)
                }
                .disabled(store.isBusy)

                Button(role: .destructive) {
                    isAlbumResetConfirmationPresented = true
                } label: {
                    Label(
                        "앨범 초기화",
                        systemImage: "rectangle.stack.slash"
                    )
                    .foregroundStyle(.red)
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
            "캐릭터 데이터를 초기화할까요?",
            isPresented: $isCharacterDataResetConfirmationPresented
        ) {
            Button("취소", role: .cancel) {}
            Button("초기화", role: .destructive) {
                Task { await onResetCharacterData() }
            }
        } message: {
            Text("원본 사진과 사진 앱의 앨범은 삭제되지 않습니다.")
        }
        .alert(
            "앨범을 초기화할까요?",
            isPresented: $isAlbumResetConfirmationPresented
        ) {
            Button("취소", role: .cancel) {}
            Button("초기화", role: .destructive) {
                Task { await onResetAlbums() }
            }
        } message: {
            Text("캐릭터 데이터와 사진 앱의 캐릭터 앨범이 삭제됩니다. 원본 사진은 삭제되지 않습니다.")
        }
        .fileExporter(
            isPresented: $isExporterPresented,
            item: exportItem,
            contentTypes: [.animeKitCharacterData],
            defaultFilename: exportFilename
        ) { result in
            exportItem = nil
            if case .failure(let error) = result {
                characterDataErrorMessage =
                    "캐릭터 데이터 내보내기 실패: \(error.localizedDescription)"
            }
        } onCancellation: {
            exportItem = nil
        }
        .fileImporter(
            isPresented: $isImporterPresented,
            allowedContentTypes: [.animeKitCharacterData]
        ) { result in
            guard case .success(let url) = result else {
                if case .failure(let error) = result {
                    characterDataErrorMessage =
                        "캐릭터 데이터 불러오기 실패: \(error.localizedDescription)"
                }
                return
            }
            loadImport(from: url)
        }
        .alert(
            "오류",
            isPresented: Binding(
                get: { characterDataErrorMessage != nil },
                set: { if !$0 { characterDataErrorMessage = nil } }
            )
        ) {
            Button("확인") {}
        } message: {
            Text(characterDataErrorMessage ?? "")
        }
    }

    private var exportFilename: String {
        let date = Date().formatted(
            .iso8601.year().month().day().dateSeparator(.dash)
        )
        return "AnimeKit-캐릭터-데이터-\(date).\(CharacterDataArchive.filenameExtension)"
    }

    private func prepareExport() {
        let item = CharacterDataTransferItem(
            archive: CharacterDataArchive(characters: store.characters)
        )
        do {
            try item.validate()
            exportItem = item
            isExporterPresented = true
        } catch {
            characterDataErrorMessage =
                "캐릭터 데이터 내보내기 실패: \(error.localizedDescription)"
        }
    }

    private func loadImport(from url: URL) {
        Task {
            do {
                let archive = try await Task.detached(
                    priority: .userInitiated
                ) {
                    try CharacterDataFileLoader.load(from: url)
                }.value
                pendingImport = archive
                isImportModeSelectionPresented = true
            } catch is CancellationError {
                return
            } catch {
                characterDataErrorMessage =
                    "캐릭터 데이터 불러오기 실패: \(error.localizedDescription)"
            }
        }
    }

    private func applyPendingImport(mode: CharacterDataImportMode) {
        guard let archive = pendingImport else { return }
        pendingImport = nil
        Task {
            _ = await store.importCharacterData(archive, mode: mode)
        }
    }
}

private struct CharacterDataTransferItem: Transferable, Sendable {
    let archive: CharacterDataArchive

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .animeKitCharacterData) { item in
            try item.encodedData()
        }
    }

    func validate() throws {
        _ = try archive.characterRecords()
    }

    private func encodedData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(archive)
    }
}

private extension UTType {
    static let animeKitCharacterData = UTType(
        exportedAs: CharacterDataArchive.expectedTypeIdentifier,
        conformingTo: .json
    )
}

private enum CharacterDataFileLoader {
    static func load(from url: URL) throws -> CharacterDataArchive {
        let hasSecurityScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasSecurityScopedAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: url)
        let archive: CharacterDataArchive
        do {
            archive = try JSONDecoder().decode(
                CharacterDataArchive.self,
                from: data
            )
        } catch {
            throw CharacterDataFileError.invalidFile
        }
        _ = try archive.characterRecords()
        return archive
    }
}

private enum CharacterDataFileError: LocalizedError {
    case invalidFile

    var errorDescription: String? {
        "올바른 캐릭터 데이터 파일이 아닙니다."
    }
}
