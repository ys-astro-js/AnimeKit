import PhotosUI
import SwiftUI

struct DiagnosticsView: View {
    @ObservedObject var store: AppStore
    @State private var benchmarkItems: [PhotosPickerItem] = []

    private var benchmarkAssetIdentifiers: [String] {
        benchmarkItems.compactMap(\.itemIdentifier)
    }

    var body: some View {
        NavigationStack {
            List {
                Section("모델") {
                    if let runtime = store.runtimeReport {
                        backendRow("캐릭터 감지", runtime.detector)
                        backendRow("CCIP 임베딩", runtime.featureExtractor)
                        backendRow("CCIP 거리", runtime.metric)
                        LabeledContent("Neural Engine 장치", value: runtime.neuralEngineAvailable ? "사용 가능" : "없음")
                    } else {
                        LabeledContent("추론 세션", value: "확인 중")
                    }
                }
                Section("데이터") {
                    LabeledContent("저장된 캐릭터 감지", value: "\(store.heads.count)")
                    LabeledContent("등록 캐릭터", value: "\(store.characters.count)")
                    LabeledContent("미등록 캐릭터", value: "\(store.unresolvedHeads.count)")
                }
                Section("벤치마크") {
                    PhotosPicker(
                        selection: $benchmarkItems,
                        maxSelectionCount: AppConstants.maximumInitialAssets,
                        selectionBehavior: .default,
                        matching: .images,
                        photoLibrary: .shared()
                    ) {
                        Label("벤치마크 이미지 선택", systemImage: "photo.badge.plus")
                    }
                    .photosPickerStyle(.presentation)

                    LabeledContent("선택", value: "\(benchmarkAssetIdentifiers.count)장")

                    if store.isBenchmarking {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(store.benchmarkProgress.stage?.displayName ?? "준비 중")
                                .font(.subheadline.weight(.semibold))
                            ProgressView(value: store.benchmarkProgress.fraction)
                            Text("\(store.benchmarkProgress.completed) / \(store.benchmarkProgress.total)건")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button("벤치마크 중단", role: .destructive) {
                            store.cancelBenchmark()
                        }
                    } else {
                        Button("선택한 이미지로 벤치마크 시작") {
                            store.startBenchmark(assetIdentifiers: benchmarkAssetIdentifiers)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(benchmarkAssetIdentifiers.isEmpty || store.isReviewBusy)
                    }

                    if !benchmarkItems.isEmpty, !store.isBenchmarking {
                        Button("선택 지우기", role: .destructive) {
                            benchmarkItems.removeAll()
                        }
                    }

                    if let report = store.benchmarkReport {
                        LabeledContent("대상 이미지", value: "\(report.imageCount)장")
                        LabeledContent("검출된 바운딩 박스", value: "\(report.detectionCount)개")
                        LabeledContent("생성된 클러스터", value: "\(report.clusterCount)개")
                        ForEach(report.measurements) { measurement in
                            benchmarkResultRow(measurement)
                        }
                    }

                    Text("모든 이미지의 검출을 마친 뒤 전체 크롭, 전체 입력 변환, 전체 임베딩 추출, 클러스터링 순서로 실행합니다. 사진 불러오기 시간은 측정에서 제외하며 클러스터링 처리량은 임베딩 수 기준입니다.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("최근 실행") {
                    LabeledContent("처리", value: "\(store.progress.processed)")
                    LabeledContent("건너뜀", value: "\(store.progress.skipped)")
                    LabeledContent("실패", value: "\(store.progress.failed)")
                    if let seconds = store.lastAnalysisSeconds { LabeledContent("소요 시간", value: seconds.formatted(.number.precision(.fractionLength(1))) + "초") }
                    if let run = store.latestRun {
                        LabeledContent("체크포인트", value: run.finishedAt == nil ? "중단/진행 중" : "완료")
                        LabeledContent("시작", value: run.startedAt.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                let issues = store.photoRecords.filter { $0.state == .failed || $0.state == .skippedCloudOnly }
                if !issues.isEmpty {
                    Section("건너뜀 및 오류") {
                        ForEach(issues.prefix(50)) { issue in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(issue.state == .skippedCloudOnly ? "건너뜀" : "실패").font(.caption.bold())
                                Text(issue.errorMessage ?? issue.id).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("NPU 검증") {
                    Text("1. Mac의 Xcode에서 아이폰을 실행 대상으로 선택")
                    Text("2. Product → Profile(⌘I) → Core ML 템플릿 → Record")
                    Text("3. 이 앱의 ‘분류 검토’에서 사진 10~20장을 선택해 분석 시작")
                    Text("4. Instruments 타임라인에서 분석 시간대의 Neural Engine 활동을 선택")
                    Text("통과: CCIP 임베딩 추론과 겹치는 Neural Engine 활동이 기록됨")
                        .foregroundStyle(.green)
                    Text("실패: CPU/GPU 활동만 있거나 위 모델 상태가 CPU로 표시됨")
                        .foregroundStyle(.red)
                    Text("Core ML 표시는 EP 세션 생성 성공만 뜻합니다. 최종 NPU 판정은 4번의 실제 활동 기록으로 합니다.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.navigationTitle("기술 진단")
        }
    }

    @ViewBuilder
    private func backendRow(_ label: String, _ backend: InferenceBackend) -> some View {
        LabeledContent(label) {
            Text(backend.displayName)
                .foregroundStyle(backend == .cpu ? .red : .primary)
        }
    }

    private func benchmarkResultRow(_ measurement: BenchmarkMeasurement) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(measurement.stage.displayName)
                .font(.subheadline.weight(.semibold))
            LabeledContent(
                "총 시간",
                value: measurement.elapsedSeconds.formatted(.number.precision(.fractionLength(3))) + "초"
            )
            LabeledContent(
                "처리량",
                value: measurement.operationsPerSecond.formatted(.number.precision(.fractionLength(2))) + "건/초"
            )
            Text("측정 작업 \(measurement.operationCount)건")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
