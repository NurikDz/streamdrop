import SwiftUI

struct AddDownloadSheet: View {
    @EnvironmentObject var downloadManager: DownloadManager
    @EnvironmentObject var telegramClient: TelegramClient
    @EnvironmentObject var appState: AppState

    @State private var urlInput: String = ""
    @State private var detectedPlatform: Platform = .other
    @State private var isLoading: Bool = false
    @State private var errorMessage: String?

    @State private var showTgMessages: Bool = false
    @State private var tgMessages: [TelegramFileMessage] = []
    @State private var selectedMessages: Set<Int64> = []
    @State private var isLoadingMessages: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: { appState.showAddDownload = false }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: "#888888"))
                        .frame(width: 24, height: 24)
                        .background(Color(hex: "#2A2A2A"))
                        .cornerRadius(6)
                }
                .buttonStyle(.plain)

                Text("New Download")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            Divider().background(Color(hex: "#2A2A2A"))

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("URL or Telegram channel link", systemImage: "link")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(hex: "#888888"))

                        HStack(spacing: 8) {
                            TextField("https:// or t.me/channelname", text: $urlInput)
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.white)
                                .onChange(of: urlInput) { _, new in
                                    detectedPlatform = Platform.detect(from: new)
                                    showTgMessages = false
                                    tgMessages = []
                                    selectedMessages = []
                                }

                            if !urlInput.isEmpty {
                                Image(systemName: detectedPlatform.symbolName)
                                    .font(.system(size: 13))
                                    .foregroundStyle(detectedPlatform.accentColor)
                            }
                        }
                        .padding(10)
                        .background(Color(hex: "#1A1A1A"))
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
                    }

                    if detectedPlatform == .telegram && telegramClient.authState != .ready {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 12))
                                    .foregroundStyle(Color(hex: "#FF9500"))
                                Text("Sign in to Telegram below or open Settings for API credentials.")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color(hex: "#FF9500"))
                                Spacer()
                                Button(action: {
                                    appState.showAddDownload = false
                                    appState.showSettings = true
                                }) {
                                    Text("Settings")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Color(hex: "#2AABEE"))
                                }
                                .buttonStyle(.plain)
                            }
                            AuthView()
                        }
                        .padding(10)
                        .background(Color(hex: "#FF9500").opacity(0.08))
                        .cornerRadius(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#FF9500").opacity(0.3), lineWidth: 1))
                    }

                    if detectedPlatform == .telegram && telegramClient.authState == .ready {
                        Button(action: loadTelegramMessages) {
                            HStack(spacing: 6) {
                                if isLoadingMessages {
                                    ProgressView().scaleEffect(0.7)
                                } else {
                                    Image(systemName: "list.bullet")
                                        .font(.system(size: 11))
                                }
                                Text(isLoadingMessages ? "Loading files..." : "Browse channel files")
                                    .font(.system(size: 12, weight: .medium))
                            }
                            .foregroundStyle(Color(hex: "#2AABEE"))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color(hex: "#2AABEE").opacity(0.12))
                            .cornerRadius(8)
                        }
                        .buttonStyle(.plain)
                        .disabled(urlInput.isEmpty || isLoadingMessages)
                    }

                    if showTgMessages && !tgMessages.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Select files to download")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(Color(hex: "#888888"))
                                Spacer()
                                Button(action: {
                                    if selectedMessages.count == tgMessages.count {
                                        selectedMessages = []
                                    } else {
                                        selectedMessages = Set(tgMessages.map(\.id))
                                    }
                                }) {
                                    Text(selectedMessages.count == tgMessages.count ? "Deselect all" : "Select all")
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color(hex: "#2AABEE"))
                                }
                                .buttonStyle(.plain)
                            }

                            ForEach(tgMessages) { msg in
                                HStack(spacing: 8) {
                                    Image(systemName: selectedMessages.contains(msg.id)
                                        ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundStyle(selectedMessages.contains(msg.id)
                                            ? Color(hex: "#2AABEE") : Color(hex: "#444444"))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(msg.fileName)
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                        Text(FormatHelper.size(msg.fileSize))
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(Color(hex: "#666666"))
                                    }
                                    Spacer()
                                }
                                .padding(8)
                                .background(Color(hex: "#111111"))
                                .cornerRadius(6)
                                .onTapGesture {
                                    if selectedMessages.contains(msg.id) {
                                        selectedMessages.remove(msg.id)
                                    } else {
                                        selectedMessages.insert(msg.id)
                                    }
                                }
                            }
                        }
                    }

                    if let err = errorMessage {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundStyle(Color(hex: "#FF4444"))
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(hex: "#FF4444"))
                        }
                    }

                    Divider().background(Color(hex: "#2A2A2A"))

                    Button(action: startDownload) {
                        HStack(spacing: 6) {
                            if isLoading {
                                ProgressView().scaleEffect(0.7)
                            } else {
                                Image(systemName: "arrow.down.circle.fill")
                                    .font(.system(size: 13))
                            }
                            Text(downloadButtonLabel)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(isDownloadable ? Color(hex: "#2AABEE") : Color(hex: "#2A2A2A"))
                        .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                    .disabled(!isDownloadable || isLoading)
                }
                .padding(16)
            }
        }
        .frame(width: 420)
        .background(Color(hex: "#0D0D0D"))
    }

    private var isDownloadable: Bool {
        if urlInput.isEmpty { return false }
        if detectedPlatform == .telegram {
            if telegramClient.authState != .ready { return false }
            if showTgMessages { return !selectedMessages.isEmpty }
            return true
        }
        return true
    }

    private var downloadButtonLabel: String {
        if detectedPlatform == .telegram && showTgMessages {
            return "Download \(selectedMessages.count) file\(selectedMessages.count == 1 ? "" : "s")"
        }
        return "Download"
    }

    private func loadTelegramMessages() {
        isLoadingMessages = true
        errorMessage = nil
        Task {
            do {
                let chatId = try await telegramClient.resolveChannel(urlInput)
                let msgs = try await telegramClient.fetchMessages(chatId: chatId)
                await MainActor.run {
                    tgMessages = msgs
                    showTgMessages = true
                    isLoadingMessages = false
                }
            } catch {
                await MainActor.run {
                    errorMessage = error.localizedDescription
                    isLoadingMessages = false
                }
            }
        }
    }

    private func startDownload() {
        errorMessage = nil
        if detectedPlatform == .telegram && showTgMessages {
            isLoading = true
            let toDownload = tgMessages.filter { selectedMessages.contains($0.id) }
            for msg in toDownload {
                downloadManager.addTelegramDownload(message: msg)
            }
            isLoading = false
            appState.showAddDownload = false
            return
        }

        if detectedPlatform == .telegram && telegramClient.authState == .ready {
            isLoading = true
            let link = urlInput
            Task {
                do {
                    let messages = try await telegramClient.fileMessagesForUserInput(link)
                    await MainActor.run {
                        for msg in messages {
                            downloadManager.addTelegramDownload(message: msg)
                        }
                        isLoading = false
                        appState.showAddDownload = false
                    }
                } catch {
                    await MainActor.run {
                        errorMessage = error.localizedDescription
                        isLoading = false
                    }
                }
            }
            return
        }

        isLoading = true
        downloadManager.addUrlDownload(url: urlInput)
        isLoading = false
        appState.showAddDownload = false
    }
}
