import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject var downloadManager: DownloadManager
    @EnvironmentObject var telegramClient: TelegramClient
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(Color(hex: "#2AABEE"))
                Text("StreamDrop")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                if downloadManager.hasActiveDownloads {
                    HStack(spacing: 4) {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9))
                            .foregroundStyle(Color(hex: "#2AABEE"))
                        Text(FormatHelper.speed(downloadManager.totalSpeed))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(Color(hex: "#2AABEE"))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color(hex: "#2AABEE").opacity(0.12))
                    .cornerRadius(6)
                }
                headerButton(symbol: "plus.circle", action: { appState.showAddDownload.toggle() })
                headerButton(symbol: "gearshape", action: { appState.showSettings.toggle() })
            }
            .padding(.horizontal, 14)
            .frame(height: 48)

            Divider().background(Color(hex: "#2A2A2A"))

            if !downloadManager.tasks.isEmpty {
                statsBar
                Divider().background(Color(hex: "#2A2A2A"))
            }

            Group {
                if appState.showSettings {
                    SettingsView()
                } else if appState.showAddDownload {
                    AddDownloadSheet()
                } else {
                    DownloadQueueView()
                        .frame(minHeight: 200, maxHeight: 440)
                }
            }

            if !appState.showSettings && !appState.showAddDownload {
                Divider().background(Color(hex: "#2A2A2A"))
                HStack {
                    if downloadManager.tasks.contains(where: { $0.status == .completed }) {
                        Button(action: { downloadManager.clearCompleted() }) {
                            Label("Clear completed", systemImage: "trash")
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: "#666666"))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    HStack(spacing: 4) {
                        Circle()
                            .fill(telegramClient.authState == .ready
                                ? Color(hex: "#00CC66") : Color(hex: "#444444"))
                            .frame(width: 6, height: 6)
                        Text(telegramClient.authState == .ready ? "Telegram" : "Not connected")
                            .font(.system(size: 10))
                            .foregroundStyle(Color(hex: "#555555"))
                    }
                }
                .padding(.horizontal, 14)
                .frame(height: 34)
            }
        }
        .frame(width: 420)
        .background(Color(hex: "#0D0D0D"))
    }

    private var statsBar: some View {
        HStack(spacing: 16) {
            statItem(
                symbol: "arrow.down",
                value: FormatHelper.speed(downloadManager.totalSpeed),
                label: "total speed"
            )
            statItem(
                symbol: "internaldrive",
                value: FormatHelper.size(downloadManager.tasks.reduce(0) { $0 + $1.bytesDownloaded }),
                label: "downloaded"
            )
            statItem(
                symbol: "square.stack",
                value: "\(downloadManager.activeCount) / \(downloadManager.tasks.count)",
                label: "active / total"
            )
        }
        .padding(.horizontal, 14)
        .frame(height: 38)
    }

    private func statItem(symbol: String, value: String, label: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 10))
                .foregroundStyle(Color(hex: "#555555"))
            VStack(alignment: .leading, spacing: 0) {
                Text(value)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color(hex: "#CCCCCC"))
                Text(label)
                    .font(.system(size: 9))
                    .foregroundStyle(Color(hex: "#444444"))
            }
        }
    }

    private func headerButton(symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color(hex: "#888888"))
                .frame(width: 28, height: 28)
                .background(Color(hex: "#1A1A1A"))
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}
