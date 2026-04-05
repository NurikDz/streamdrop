import Combine
import Foundation
import SwiftUI

@MainActor
final class DownloadManager: ObservableObject {

    @Published var tasks: [DownloadTask] = []
    @Published var maxConcurrentTelegram: Int = 3
    @Published var maxConcurrentOther: Int = 2

    var hasActiveDownloads: Bool { tasks.contains { $0.status == .downloading } }
    var activeCount: Int { tasks.filter { $0.status == .downloading }.count }
    var totalSpeed: Double { tasks.filter { $0.isActive }.reduce(0) { $0 + $1.speedBytesPerSec } }

    private let telegramClient: TelegramClient
    private let ytDlpClient = YtDlpClient()
    private var activeTasks: [UUID: Task<Void, Never>] = [:]
    private var speedTrackers: [UUID: SpeedTracker] = [:]
    private var lastTelegramBytes: [UUID: Int64] = [:]
    /// Limits SwiftUI refresh rate during downloads (Telegram/yt-dlp can fire progress many times per second).
    private var progressUIThrottleMark: [UUID: Date] = [:]
    private let progressUIThrottleInterval: TimeInterval = 0.25

    var defaultDestination: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: "defaultDestination") {
                return URL(fileURLWithPath: path)
            }
            return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first!
        }
        set { UserDefaults.standard.set(newValue.path, forKey: "defaultDestination") }
    }

    init(telegramClient: TelegramClient) {
        self.telegramClient = telegramClient
        maxConcurrentTelegram = UserDefaults.standard.integer(forKey: "maxConcurrentTelegram").clamped(to: 1 ... 5, default: 3)
        maxConcurrentOther = UserDefaults.standard.integer(forKey: "maxConcurrentOther").clamped(to: 1 ... 4, default: 2)
    }

    // MARK: - Add downloads

    func addTelegramDownload(message: TelegramFileMessage) {
        let task = DownloadTask(
            id: UUID(),
            title: message.fileName.isEmpty ? "file_\(message.fileId)" : message.fileName,
            source: .telegram(fileId: message.fileId, chatId: message.chatId, fileName: message.fileName),
            status: .queued,
            progress: 0,
            bytesDownloaded: 0,
            totalBytes: message.fileSize,
            speedBytesPerSec: 0,
            eta: 0,
            destinationURL: nil,
            startedAt: nil,
            completedAt: nil,
            platform: .telegram
        )
        tasks.append(task)
        scheduleNext()
    }

    func addUrlDownload(url: String, customTitle: String? = nil) {
        let platform = Platform.detect(from: url)
        let title = customTitle ?? url
        let task = DownloadTask(
            id: UUID(),
            title: title,
            source: .url(url, platform),
            status: .queued,
            progress: 0,
            bytesDownloaded: 0,
            totalBytes: 0,
            speedBytesPerSec: 0,
            eta: 0,
            destinationURL: nil,
            startedAt: nil,
            completedAt: nil,
            platform: platform
        )
        tasks.append(task)
        scheduleNext()
    }

    // MARK: - Control

    func pause(_ id: UUID) {
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
        mutate(id) { $0.status = .paused; $0.speedBytesPerSec = 0 }

        if case .telegram(let fileId, _, _) = tasks.first(where: { $0.id == id })?.source {
            telegramClient.cancelDownload(fileId: fileId)
        }
    }

    func resume(_ id: UUID) {
        mutate(id) { $0.status = .queued }
        scheduleNext()
    }

    func cancel(_ id: UUID) {
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
        if case .telegram(let fileId, _, _) = tasks.first(where: { $0.id == id })?.source {
            telegramClient.cancelDownload(fileId: fileId)
        }
        tasks.removeAll { $0.id == id }
        lastTelegramBytes.removeValue(forKey: id)
        progressUIThrottleMark.removeValue(forKey: id)
        scheduleNext()
    }

    func retryFailed() {
        for i in tasks.indices {
            if case .failed = tasks[i].status {
                tasks[i].status = .queued
                tasks[i].progress = 0
                tasks[i].bytesDownloaded = 0
            }
        }
        scheduleNext()
    }

    func clearCompleted() {
        tasks.removeAll { $0.status == .completed }
    }

    func moveToTop(_ id: UUID) {
        guard let idx = tasks.firstIndex(where: { $0.id == id }),
              tasks[idx].status == .queued else { return }
        let task = tasks.remove(at: idx)
        tasks.insert(task, at: 0)
    }

    // MARK: - Scheduling

    private func scheduleNext() {
        var activeTG = tasks.filter { $0.platform == .telegram && $0.status == .downloading }.count
        var activeOther = tasks.filter { $0.platform != .telegram && $0.status == .downloading }.count

        for task in tasks where task.status == .queued {
            if task.platform == .telegram && activeTG < maxConcurrentTelegram {
                execute(task)
                activeTG += 1
            } else if task.platform != .telegram && activeOther < maxConcurrentOther {
                execute(task)
                activeOther += 1
            }
        }
    }

    private func execute(_ task: DownloadTask) {
        let id = task.id
        mutate(id) { $0.status = .downloading; $0.startedAt = Date() }
        speedTrackers[id] = SpeedTracker()
        lastTelegramBytes[id] = 0

        let t = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                switch task.source {
                case .telegram(let fileId, _, let fileName):
                    let localURL = try await self.telegramClient.downloadFile(
                        fileId: fileId,
                        priority: 32
                    ) { [weak self] downloaded, total in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let prev = self.lastTelegramBytes[id] ?? 0
                            let delta = downloaded - prev
                            self.lastTelegramBytes[id] = downloaded
                            if delta > 0 { self.speedTrackers[id]?.record(bytes: delta) }
                            let speed = self.speedTrackers[id]?.currentSpeed ?? 0
                            let eta = self.speedTrackers[id]?.eta(remainingBytes: total - downloaded) ?? 0
                            self.mutateProgressThrottled(id) {
                                $0.bytesDownloaded = downloaded
                                $0.totalBytes = total
                                $0.progress = total > 0 ? Double(downloaded) / Double(total) : 0
                                $0.speedBytesPerSec = speed
                                $0.eta = eta
                            }
                        }
                    }
                    let dest = self.defaultDestination.appendingPathComponent(fileName)
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try? FileManager.default.removeItem(at: dest)
                    }
                    try FileManager.default.moveItem(at: localURL, to: dest)
                    self.mutate(id) {
                        $0.status = .completed
                        $0.completedAt = Date()
                        $0.progress = 1.0
                        $0.destinationURL = dest
                        $0.speedBytesPerSec = 0
                    }

                case .url(let url, _):
                    let safeName = UUID().uuidString + ".mp4"
                    let dest = self.defaultDestination.appendingPathComponent(safeName)
                    try await self.ytDlpClient.download(url: url, destination: dest) { [weak self] prog, downloaded, total, speed in
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            let eta = speed > 0 ? Double(total - downloaded) / speed : 0
                            self.mutateProgressThrottled(id) {
                                $0.progress = prog
                                $0.bytesDownloaded = downloaded
                                $0.totalBytes = total
                                $0.speedBytesPerSec = speed
                                $0.eta = eta
                            }
                        }
                    }
                    let produced = self.urlProducedByYtDlp(templateDestination: dest) ?? dest
                    self.mutate(id) {
                        $0.status = .completed
                        $0.completedAt = Date()
                        $0.progress = 1.0
                        $0.destinationURL = produced
                        $0.speedBytesPerSec = 0
                    }
                }
            } catch {
                if (error as? CancellationError) != nil { return }
                self.mutate(id) { $0.status = .failed(error.localizedDescription); $0.speedBytesPerSec = 0 }
            }
            self.activeTasks.removeValue(forKey: id)
            self.speedTrackers.removeValue(forKey: id)
            self.lastTelegramBytes.removeValue(forKey: id)
            self.progressUIThrottleMark.removeValue(forKey: id)
            self.scheduleNext()
        }
        activeTasks[id] = t
    }

    // MARK: - Helpers

    private func mutate(_ id: UUID, _ mutation: (inout DownloadTask) -> Void) {
        guard let i = tasks.firstIndex(where: { $0.id == id }) else { return }
        mutation(&tasks[i])
    }

    private func mutateProgressThrottled(_ id: UUID, _ mutation: (inout DownloadTask) -> Void) {
        let now = Date()
        if let last = progressUIThrottleMark[id], now.timeIntervalSince(last) < progressUIThrottleInterval {
            return
        }
        progressUIThrottleMark[id] = now
        mutate(id, mutation)
    }

    /// yt-dlp writes `stem.%(ext)s`; resolve the file that was actually created.
    private func urlProducedByYtDlp(templateDestination: URL) -> URL? {
        let directory = templateDestination.deletingLastPathComponent()
        let stem = templateDestination.deletingPathExtension().lastPathComponent
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        ) else { return nil }
        return entries.first { $0.deletingPathExtension().lastPathComponent == stem }
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>, default fallback: Int) -> Int {
        self == 0 ? fallback : Swift.max(range.lowerBound, Swift.min(range.upperBound, self))
    }
}
