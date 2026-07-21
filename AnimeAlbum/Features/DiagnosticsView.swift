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
                Section("데이터") {
                    LabeledContent("저장된 캐릭터 감지", value: "\(store.heads.count)")
                    LabeledContent("등록 캐릭터", value: "\(store.characters.count)")
                    LabeledContent("미등록 캐릭터", value: "\(store.unresolvedHeads.count)")
                }
                Section("Compute Plan") {
                    Text("이 iPhone에서 예상되는 연산별 preferred/supported device와 상대 cost를 계산합니다. 벤치마크와 분리해서 실행하세요.")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    if store.isLoadingComputePlan {
                        HStack {
                            ProgressView()
                            Text("기기 Compute Plan 분석 중")
                        }
                    } else {
                        Button("이 iPhone의 Compute Plan 확인") {
                            Task { await store.loadComputePlanReports() }
                        }
                        .disabled(store.isReviewBusy)
                    }

                    ForEach(store.computePlanReports) { report in
                        DisclosureGroup(report.title) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(report.modelName)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                Text(report.executionPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                LabeledContent(
                                    "계산 연산",
                                    value: "\(report.operationCount)개"
                                )
                                LabeledContent(
                                    "상수 연산",
                                    value: "\(report.constantOperationCount)개"
                                )
                                ForEach(report.devices) { device in
                                    VStack(alignment: .leading, spacing: 4) {
                                        LabeledContent(
                                            "Preferred \(device.preferredDevice)",
                                            value: "\(device.operationCount)개 · \(percentage(device.costWeight * 100))"
                                        )
                                        Text(
                                            "Supported: "
                                                + (device.supportedDevices.isEmpty
                                                    ? "확인 불가"
                                                    : device.supportedDevices.joined(separator: ", "))
                                        )
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        ForEach(device.topOperators) { operation in
                                            LabeledContent(
                                                operation.name,
                                                value: "\(operation.operationCount)개 · \(percentage(operation.costWeight * 100))"
                                            )
                                            .font(.caption)
                                        }
                                    }
                                    .padding(.top, 4)
                                }
                                if let note = report.note {
                                    Text(note)
                                        .font(.caption)
                                        .foregroundStyle(.orange)
                                }
                            }
                            .padding(.vertical, 6)
                        }
                    }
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
                            HStack {
                                Text(store.benchmarkProgress.displayName)
                                Spacer()
                                Text(
                                    "\(store.benchmarkProgress.completed) / \(store.benchmarkProgress.total)"
                                )
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline.weight(.semibold))
                            ProgressView(value: store.benchmarkProgress.fraction)
                            LabeledContent(
                                "경과 시간",
                                value: store.benchmarkElapsedSeconds.formatted(
                                    .number.precision(.fractionLength(1))
                                ) + "초"
                            )
                        }
                        if let usage = store.benchmarkLiveResourceUsage {
                            resourceUsageRows(usage)
                        } else {
                            LabeledContent("자원 사용량", value: "측정 시작 중")
                        }
                        Button("벤치마크 중단", role: .destructive) {
                            store.cancelBenchmark()
                        }
                    } else {
                        Button("선택한 이미지로 벤치마크 시작") {
                            store.startBenchmark(
                                assetIdentifiers: benchmarkAssetIdentifiers
                            )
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
                        LabeledContent("바운딩 박스", value: "\(report.detectionCount)개")
                        LabeledContent("클러스터", value: "\(report.clusterCount)개")
                        LabeledContent("검출 실행", value: report.computeUnits.detector)
                        LabeledContent("임베딩 실행", value: report.computeUnits.embedding)
                        LabeledContent(
                            "처리 소요 시간",
                            value: report.totalElapsedSeconds.formatted(
                                .number.precision(.fractionLength(3))
                            ) + "초"
                        )
                        LabeledContent(
                            "처리량 (setup 제외)",
                            value: report.imagesPerSecond.formatted(
                                .number.precision(.fractionLength(2))
                            ) + " 이미지/초"
                        )
                        ForEach(report.measurements) { measurement in
                            benchmarkResultRow(measurement)
                        }
                        resourceUsageRows(report.resourceUsage)
                    }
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
            }.navigationTitle("기술 진단")
        }
    }

    private func benchmarkResultRow(_ measurement: BenchmarkMeasurement) -> some View {
        let elapsed = measurement.elapsedSeconds.formatted(
            .number.precision(.fractionLength(3))
        ) + "초"
        return LabeledContent(
            measurement.stage.displayName,
            value: measurement.stage.displaysThroughput
                ? elapsed + " · " + measurement.operationsPerSecond.formatted(
                    .number.precision(.fractionLength(1))
                ) + "/초"
                : elapsed
        )
    }

    @ViewBuilder
    private func resourceUsageRows(_ usage: BenchmarkResourceUsage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("자원 사용량")
                .font(.subheadline.weight(.semibold))
            if let average = usage.averageCPUPercentage {
                LabeledContent("CPU 평균", value: percentage(average))
            }
            if let peak = usage.peakCPUPercentage {
                LabeledContent("CPU 최고", value: percentage(peak))
            }
            if let initial = usage.initialResidentMemoryBytes,
               let peak = usage.peakResidentMemoryBytes,
               usage.finalResidentMemoryBytes != nil {
                LabeledContent(
                    "RAM",
                    value: "\(bytes(peak)) · +\(bytes(peak >= initial ? peak - initial : 0))"
                )
            }
            if let initial = usage.initialMetalAllocatedBytes,
               let peak = usage.peakMetalAllocatedBytes {
                LabeledContent(
                    "Metal",
                    value: "\(bytes(peak)) · +\(bytes(peak >= initial ? peak - initial : 0))"
                )
            }
        }
        .padding(.vertical, 4)
    }

    private func percentage(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1))) + "%"
    }

    private func bytes(_ value: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(value), countStyle: .memory)
    }
}
