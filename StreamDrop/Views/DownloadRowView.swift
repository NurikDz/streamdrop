import SwiftUI

struct DownloadRowView: View {
    let task: DownloadTask
    let onPause: () -> Void
    let onResume: () -> Void
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onReveal: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: task.platform.symbolName)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(task.platform.accentColor)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 5) {
                Text(task.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)

                HStack(spacing: 8) {
                    switch task.status {
                    case .downloading:
                        HStack(spacing: 4) {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(Color(hex: "#2AABEE"))
                            Text(task.formattedSpeed)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(Color(hex: "#2AABEE"))
                        }
                    case .paused:
                        Label("Paused", systemImage: "pause.circle")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: "#888888"))
                    case .queued:
                        Label("Queued", systemImage: "clock")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: "#888888"))
                    case .completed:
                        Label("Completed", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: "#00CC66"))
                    case .failed(let msg):
                        Label(msg, systemImage: "exclamationmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Color(hex: "#FF4444"))
                            .lineLimit(1)
                    }

                    Spacer()

                    if task.totalBytes > 0 {
                        Text("\(task.formattedDownloaded) / \(task.formattedSize)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color(hex: "#666666"))
                    }
                }

                if task.status == .downloading || task.status == .paused {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(Color(hex: "#2A2A2A"))
                                .frame(height: 4)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(task.status == .paused
                                    ? Color(hex: "#555555")
                                    : task.platform.accentColor)
                                .frame(width: geo.size.width * CGFloat(task.progress), height: 4)
                                .animation(.linear(duration: 0.4), value: task.progress)
                        }
                    }
                    .frame(height: 4)

                    HStack {
                        HStack(spacing: 3) {
                            Image(systemName: "clock")
                                .font(.system(size: 9))
                                .foregroundStyle(Color(hex: "#555555"))
                            Text(task.formattedETA)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Color(hex: "#555555"))
                        }
                        Spacer()
                        Text(task.formattedPercent)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.white)
                    }
                }
            }

            actionButton
        }
        .padding(12)
        .background(Color(hex: "#1A1A1A"))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
        .cornerRadius(10)
        .contextMenu {
            if task.status == .completed, task.destinationURL != nil {
                Button(action: onReveal) {
                    Label("Show in Finder", systemImage: "folder")
                }
            }
            if case .failed = task.status {
                Button(action: onRetry) {
                    Label("Retry", systemImage: "arrow.clockwise")
                }
            }
            Button(role: .destructive, action: onCancel) {
                Label("Remove", systemImage: "trash")
            }
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch task.status {
        case .downloading:
            iconButton(symbol: "pause.fill", action: onPause)
        case .paused:
            iconButton(symbol: "play.fill", action: onResume)
        case .queued:
            iconButton(symbol: "xmark", action: onCancel)
        case .completed:
            iconButton(symbol: "checkmark.circle.fill", color: Color(hex: "#00CC66"), action: onReveal)
        case .failed:
            iconButton(symbol: "arrow.clockwise", action: onRetry)
        }
    }

    private func iconButton(symbol: String, color: Color = Color(hex: "#888888"), action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(Color(hex: "#2A2A2A"))
                .cornerRadius(6)
        }
        .buttonStyle(.plain)
    }
}
