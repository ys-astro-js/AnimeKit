import Darwin
import Foundation
import Metal

final class BenchmarkResourceSampler: @unchecked Sendable {
    private static let activeLock = NSLock()
    nonisolated(unsafe) private static weak var activeSampler: BenchmarkResourceSampler?

    private struct Snapshot {
        let uptime: TimeInterval
        let cpuSeconds: TimeInterval
        let residentMemoryBytes: UInt64
        let metalAllocatedBytes: UInt64?
    }

    private let lock = NSLock()
    private let metalDevice = MTLCreateSystemDefaultDevice()
    private var initial: Snapshot?
    private var previousCPUSample: Snapshot?
    private var latest: Snapshot?
    private var peakCPUPercentage: Double?
    private var peakResidentMemoryBytes: UInt64?
    private var peakMetalAllocatedBytes: UInt64?
    private var samplingTask: Task<Void, Never>?

    func start() {
        let snapshot = makeSnapshot()
        lock.withLock {
            initial = snapshot
            previousCPUSample = snapshot
            latest = snapshot
            peakResidentMemoryBytes = snapshot?.residentMemoryBytes
            peakMetalAllocatedBytes = snapshot?.metalAllocatedBytes
        }
        Self.activeLock.withLock {
            Self.activeSampler = self
        }
        samplingTask = Task.detached(priority: .utility) { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { break }
                self?.recordSnapshot(sampleCPU: true)
            }
        }
    }

    func stop() async -> BenchmarkResourceUsage {
        samplingTask?.cancel()
        await samplingTask?.value
        recordSnapshot(sampleCPU: true)
        Self.activeLock.withLock {
            if Self.activeSampler === self {
                Self.activeSampler = nil
            }
        }
        return lock.withLock { usageLocked() }
    }

    func currentUsage() -> BenchmarkResourceUsage {
        return lock.withLock { usageLocked() }
    }

    /// Captures short-lived tensor memory without feeding a sub-millisecond
    /// interval into the CPU peak calculation.
    static func recordActiveMemorySnapshot() {
        let sampler = activeLock.withLock { activeSampler }
        sampler?.recordSnapshot(sampleCPU: false)
    }

    private func recordSnapshot(sampleCPU: Bool) {
        guard let snapshot = makeSnapshot() else { return }
        lock.withLock {
            if sampleCPU, let previousCPUSample {
                let elapsed = snapshot.uptime - previousCPUSample.uptime
                // CPU time is only precise enough for periodic samples. Very
                // short stop/start intervals otherwise create meaningless peaks.
                if elapsed >= 0.1 {
                    let cpu = max(
                        0,
                        snapshot.cpuSeconds - previousCPUSample.cpuSeconds
                    ) / elapsed * 100
                    peakCPUPercentage = max(peakCPUPercentage ?? 0, cpu)
                }
                self.previousCPUSample = snapshot
            }
            peakResidentMemoryBytes = max(
                peakResidentMemoryBytes ?? 0,
                snapshot.residentMemoryBytes
            )
            if let metal = snapshot.metalAllocatedBytes {
                peakMetalAllocatedBytes = max(peakMetalAllocatedBytes ?? 0, metal)
            }
            latest = snapshot
        }
    }

    private func makeSnapshot() -> Snapshot? {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info_data_t>.size / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(
                    mach_task_self_,
                    task_flavor_t(MACH_TASK_BASIC_INFO),
                    $0,
                    &count
                )
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let userSeconds = TimeInterval(info.user_time.seconds)
            + TimeInterval(info.user_time.microseconds) / 1_000_000
        let systemSeconds = TimeInterval(info.system_time.seconds)
            + TimeInterval(info.system_time.microseconds) / 1_000_000
        return Snapshot(
            uptime: ProcessInfo.processInfo.systemUptime,
            cpuSeconds: userSeconds + systemSeconds,
            residentMemoryBytes: UInt64(info.resident_size),
            metalAllocatedBytes: metalDevice.map { UInt64($0.currentAllocatedSize) }
        )
    }

    private func usageLocked() -> BenchmarkResourceUsage {
        guard let initial, let latest else {
            return BenchmarkResourceUsage(
                averageCPUPercentage: nil,
                peakCPUPercentage: nil,
                initialResidentMemoryBytes: nil,
                peakResidentMemoryBytes: nil,
                finalResidentMemoryBytes: nil,
                initialMetalAllocatedBytes: nil,
                peakMetalAllocatedBytes: nil,
                finalMetalAllocatedBytes: nil
            )
        }
        let elapsed = latest.uptime - initial.uptime
        let averageCPU = elapsed > 0
            ? max(0, latest.cpuSeconds - initial.cpuSeconds) / elapsed * 100
            : nil
        return BenchmarkResourceUsage(
            averageCPUPercentage: averageCPU,
            peakCPUPercentage: peakCPUPercentage,
            initialResidentMemoryBytes: initial.residentMemoryBytes,
            peakResidentMemoryBytes: peakResidentMemoryBytes,
            finalResidentMemoryBytes: latest.residentMemoryBytes,
            initialMetalAllocatedBytes: initial.metalAllocatedBytes,
            peakMetalAllocatedBytes: peakMetalAllocatedBytes,
            finalMetalAllocatedBytes: latest.metalAllocatedBytes
        )
    }
}
