import CoreML
import Foundation

enum CoreMLComputePlanAnalyzer {
    private struct ModelSpec {
        let title: String
        let modelName: String
        let executionPath: String
        let computeUnits: MLComputeUnits
        let note: String?
    }

    private struct OperatorAccumulator {
        var count = 0
        var costWeight = 0.0
    }

    private struct DeviceAccumulator {
        var supportedDevices = Set<String>()
        var operationCount = 0
        var costWeight = 0.0
        var operators: [String: OperatorAccumulator] = [:]
    }

    static func productionReports(bundle: Bundle) async throws -> [ComputePlanReport] {
        let specs = [
            ModelSpec(
                title: "Detector B1",
                modelName: "head_detect_v2_0_n_ane",
                executionPath: "네이티브 Core ML 참고 모델 · CPU+ANE",
                computeUnits: .cpuAndNeuralEngine,
                note: "현재 운영 경로는 ONNX Runtime Core ML EP를 사용하므로 실제 ORT 변환 graph와 다를 수 있습니다."
            ),
            ModelSpec(
                title: "CCIP B1",
                modelName: "ccip_caformer_24_feat_gpu",
                executionPath: "네이티브 Core ML 참고 모델 · CPU+GPU",
                computeUnits: .cpuAndGPU,
                note: "현재 운영 특징 비교는 ONNX Runtime Core ML EP를 사용하므로 실제 ORT 변환 graph와 다를 수 있습니다."
            ),
        ]
        var reports: [ComputePlanReport] = []
        reports.reserveCapacity(specs.count)
        for spec in specs {
            reports.append(try await report(for: spec, bundle: bundle))
        }
        return reports
    }

    private static func report(
        for spec: ModelSpec,
        bundle: Bundle
    ) async throws -> ComputePlanReport {
        guard let url = bundle.url(
            forResource: spec.modelName,
            withExtension: "mlmodelc"
        ) else {
            throw AnalysisError.modelResourceMissing("\(spec.modelName).mlmodelc")
        }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = spec.computeUnits
        var hints = MLOptimizationHints()
        hints.reshapeFrequency = .infrequent
        hints.specializationStrategy = .fastPrediction
        configuration.optimizationHints = hints

        let plan = try await MLComputePlan.load(
            contentsOf: url,
            configuration: configuration
        )
        guard case let .program(program) = plan.modelStructure else {
            throw AnalysisError.invalidModelOutput(
                "\(spec.modelName) compute plan은 ML Program이 아닙니다."
            )
        }

        let operations = program.functions.values.flatMap {
            flattenedOperations(in: $0.block)
        }
        var constantOperationCount = 0
        var accumulators: [String: DeviceAccumulator] = [:]
        for operation in operations {
            if operation.operatorName == "const" {
                constantOperationCount += 1
                continue
            }
            let usage = plan.deviceUsage(for: operation)
            let preferredDevice = usage.map { deviceName($0.preferred) } ?? "Unknown"
            let costWeight = plan.estimatedCost(of: operation)?.weight ?? 0
            var accumulator = accumulators[preferredDevice, default: DeviceAccumulator()]
            accumulator.operationCount += 1
            accumulator.costWeight += costWeight
            accumulator.supportedDevices.formUnion(
                usage?.supported.map(deviceName) ?? []
            )
            var operatorAccumulator = accumulator.operators[
                operation.operatorName,
                default: OperatorAccumulator()
            ]
            operatorAccumulator.count += 1
            operatorAccumulator.costWeight += costWeight
            accumulator.operators[operation.operatorName] = operatorAccumulator
            accumulators[preferredDevice] = accumulator
        }

        let devices = accumulators.map { preferredDevice, accumulator in
            ComputePlanDeviceSummary(
                preferredDevice: preferredDevice,
                supportedDevices: accumulator.supportedDevices.sorted(),
                operationCount: accumulator.operationCount,
                costWeight: accumulator.costWeight,
                topOperators: accumulator.operators.map { name, item in
                    ComputePlanOperatorSummary(
                        name: name,
                        operationCount: item.count,
                        costWeight: item.costWeight
                    )
                }
                .sorted {
                    if $0.costWeight == $1.costWeight {
                        return $0.name < $1.name
                    }
                    return $0.costWeight > $1.costWeight
                }
                .prefix(8)
                .map { $0 }
            )
        }
        .sorted {
            if $0.costWeight == $1.costWeight {
                return $0.preferredDevice < $1.preferredDevice
            }
            return $0.costWeight > $1.costWeight
        }

        return ComputePlanReport(
            title: spec.title,
            modelName: spec.modelName,
            executionPath: spec.executionPath,
            operationCount: operations.count - constantOperationCount,
            constantOperationCount: constantOperationCount,
            devices: devices,
            note: spec.note
        )
    }

    private static func flattenedOperations(
        in block: MLModelStructure.Program.Block
    ) -> [MLModelStructure.Program.Operation] {
        block.operations.flatMap { operation in
            [operation] + operation.blocks.flatMap(flattenedOperations)
        }
    }

    private static func deviceName(_ device: MLComputeDevice) -> String {
        switch device {
        case .cpu: "CPU"
        case .gpu: "GPU"
        case .neuralEngine: "Neural Engine"
        @unknown default: device.description
        }
    }
}
