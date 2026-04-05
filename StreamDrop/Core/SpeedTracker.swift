import Foundation

final class SpeedTracker: @unchecked Sendable {
    private struct Sample {
        let bytes: Int64
        let timestamp: Date
    }

    private var samples: [Sample] = []
    private let windowSeconds: Double = 5.0
    private let lock = NSLock()

    func record(bytes: Int64) {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        samples.append(Sample(bytes: bytes, timestamp: now))
        samples.removeAll { now.timeIntervalSince($0.timestamp) > windowSeconds }
    }

    var currentSpeed: Double {
        lock.lock()
        defer { lock.unlock() }
        guard samples.count >= 2 else { return 0 }
        let oldest = samples.first!
        let newest = samples.last!
        let elapsed = newest.timestamp.timeIntervalSince(oldest.timestamp)
        guard elapsed > 0 else { return 0 }
        let totalBytes = samples.dropFirst().reduce(0) { $0 + $1.bytes }
        return Double(totalBytes) / elapsed
    }

    func eta(remainingBytes: Int64) -> TimeInterval {
        let speed = currentSpeed
        guard speed > 0 else { return .infinity }
        return Double(remainingBytes) / speed
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        samples.removeAll()
    }
}
