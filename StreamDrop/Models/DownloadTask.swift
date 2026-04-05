import Foundation

enum TaskStatus: Equatable {
    case queued
    case downloading
    case paused
    case completed
    case failed(String)

    var label: String {
        switch self {
        case .queued: return "Queued"
        case .downloading: return "Downloading"
        case .paused: return "Paused"
        case .completed: return "Completed"
        case .failed(let e): return "Failed: \(e)"
        }
    }

    var symbolName: String {
        switch self {
        case .queued: return "clock"
        case .downloading: return "arrow.down.circle.fill"
        case .paused: return "pause.circle.fill"
        case .completed: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        }
    }
}

enum DownloadSource: Equatable {
    case telegram(fileId: Int, chatId: Int64, fileName: String)
    case url(String, Platform)
}

struct DownloadTask: Identifiable, Equatable {
    let id: UUID
    var title: String
    var source: DownloadSource
    var status: TaskStatus
    var progress: Double
    var bytesDownloaded: Int64
    var totalBytes: Int64
    var speedBytesPerSec: Double
    var eta: TimeInterval
    var destinationURL: URL?
    var startedAt: Date?
    var completedAt: Date?
    var platform: Platform

    var isActive: Bool { status == .downloading }
    var formattedSpeed: String { FormatHelper.speed(speedBytesPerSec) }
    var formattedSize: String { FormatHelper.size(totalBytes) }
    var formattedDownloaded: String { FormatHelper.size(bytesDownloaded) }
    var formattedETA: String { FormatHelper.eta(eta) }
    var formattedPercent: String { FormatHelper.percent(progress) }
}
