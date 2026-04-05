import Foundation

struct FormatHelper {
    static func speed(_ bytesPerSec: Double) -> String {
        guard bytesPerSec > 0 else { return "—" }
        let mbps = bytesPerSec / 1_048_576
        if mbps >= 1024 { return String(format: "%.2f GB/s", mbps / 1024) }
        if mbps >= 1    { return String(format: "%.1f MB/s", mbps) }
        return String(format: "%.0f KB/s", bytesPerSec / 1024)
    }

    static func size(_ bytes: Int64) -> String {
        guard bytes > 0 else { return "—" }
        let gb = Double(bytes) / 1_073_741_824
        let mb = Double(bytes) / 1_048_576
        let kb = Double(bytes) / 1024
        if gb >= 1 { return String(format: "%.2f GB", gb) }
        if mb >= 1 { return String(format: "%.1f MB", mb) }
        return String(format: "%.0f KB", kb)
    }

    static func eta(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds > 0 else { return "—" }
        if seconds < 60   { return String(format: "%.0fs", seconds) }
        if seconds < 3600 { return String(format: "%dm %ds",
                                Int(seconds / 60),
                                Int(seconds.truncatingRemainder(dividingBy: 60))) }
        return String(format: "%dh %dm",
                      Int(seconds / 3600),
                      Int((seconds.truncatingRemainder(dividingBy: 3600)) / 60))
    }

    static func percent(_ progress: Double) -> String {
        return String(format: "%.1f%%", min(max(progress * 100, 0), 100))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds > 0 else { return "—" }
        let h = Int(seconds / 3600)
        let m = Int((seconds.truncatingRemainder(dividingBy: 3600)) / 60)
        let s = Int(seconds.truncatingRemainder(dividingBy: 60))
        if h > 0 { return String(format: "%d:%02d:%02d", h, m, s) }
        return String(format: "%d:%02d", m, s)
    }
}
