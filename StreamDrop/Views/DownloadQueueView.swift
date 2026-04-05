import AppKit
import SwiftUI

struct DownloadQueueView: View {
    @EnvironmentObject var downloadManager: DownloadManager

    var body: some View {
        if downloadManager.tasks.isEmpty {
            emptyState
        } else {
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(downloadManager.tasks) { task in
                        DownloadRowView(
                            task: task,
                            onPause: { downloadManager.pause(task.id) },
                            onResume: { downloadManager.resume(task.id) },
                            onCancel: { downloadManager.cancel(task.id) },
                            onRetry: { downloadManager.retryFailed() },
                            onReveal: {
                                if let url = task.destinationURL {
                                    NSWorkspace.shared.activateFileViewerSelecting([url])
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.down.to.line")
                .font(.system(size: 32))
                .foregroundStyle(Color(hex: "#333333"))
            Text("No downloads")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(hex: "#444444"))
            Text("Tap + to add a download")
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: "#333333"))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 60)
    }
}
