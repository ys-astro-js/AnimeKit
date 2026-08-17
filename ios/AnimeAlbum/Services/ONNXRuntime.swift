@preconcurrency import onnxruntime_objc
import Accelerate
import CoreGraphics
import Foundation
import UIKit

struct ORTModelOutput: Sendable {
    let values: [Float]
    let shape: [Int]
}

/// ORTSession does not declare Sendable, but ownership is transferred once and
/// the wrapped session is only touched by its ORTModelRunner actor afterwards.
final class SendableORTSession: @unchecked Sendable {
    let value: ORTSession

    init(_ value: ORTSession) {
        self.value = value
    }
}

/// Owns the Float32 backing bytes accepted by ONNX Runtime Objective-C.
/// Image preprocessing writes here before ownership moves to an ORT runner.
final class ORTFloatTensorBuffer: @unchecked Sendable {
    let data: NSMutableData
    let count: Int

    init(count: Int) {
        self.count = count
        data = NSMutableData(length: count * MemoryLayout<Float>.stride)!
    }

    init(values: [Float]) {
        count = values.count
        data = values.withUnsafeBufferPointer { values in
            NSMutableData(
                bytes: values.baseAddress,
                length: values.count * MemoryLayout<Float>.stride
            )
        }
    }

    var mutablePointer: UnsafeMutablePointer<Float> {
        data.mutableBytes.assumingMemoryBound(to: Float.self)
    }
}

/// Keeps each ORT session on its own executor. Detector and feature extraction
/// can therefore overlap while each individual session remains serialized.
actor ORTModelRunner {
    private let session: ORTSession

    init(sessionBox: SendableORTSession) {
        session = sessionBox.value
    }

    func run(
        inputValues: [Float],
        inputShape: [Int],
        inputName: String,
        outputNames: [String]
    ) throws -> [String: ORTModelOutput] {
        try run(
            inputBuffer: ORTFloatTensorBuffer(values: inputValues),
            inputShape: inputShape,
            inputName: inputName,
            outputNames: outputNames
        )
    }

    func run(
        inputBuffer: ORTFloatTensorBuffer,
        inputShape: [Int],
        inputName: String,
        outputNames: [String]
    ) throws -> [String: ORTModelOutput] {
        try Task.checkCancellation()
        guard inputShape.reduce(1, *) == inputBuffer.count else {
            throw AnalysisError.invalidModelOutput("ORT input shape \(inputShape)")
        }
        let input = try Self.ortValue(inputBuffer, shape: inputShape)
        let outputs = try session.run(
            withInputs: [inputName: input],
            outputNames: Set(outputNames),
            runOptions: nil
        )
        return try outputs.reduce(into: [:]) { result, item in
            let shape = try item.value.tensorTypeAndShapeInfo().shape.map {
                $0.intValue
            }
            result[item.key] = ORTModelOutput(
                values: try Self.floatArray(item.value),
                shape: shape
            )
        }
    }

    private static func ortValue(
        _ inputBuffer: ORTFloatTensorBuffer,
        shape: [Int]
    ) throws -> ORTValue {
        return try ORTValue(
            tensorData: inputBuffer.data,
            elementType: .float,
            shape: shape.map { NSNumber(value: $0) }
        )
    }

    private static func floatArray(_ value: ORTValue) throws -> [Float] {
        let data = try value.tensorData()
        let count = data.length / MemoryLayout<Float>.stride
        var result = [Float](repeating: 0, count: count)
        result.withUnsafeMutableBytes { bytes in
            data.getBytes(bytes.baseAddress!, length: data.length)
        }
        return result
    }
}
