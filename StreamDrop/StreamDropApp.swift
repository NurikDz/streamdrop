import AppKit
import SwiftUI

@main
struct StreamDropApp: App {
    @StateObject private var telegramClient: TelegramClient
    @StateObject private var downloadManager: DownloadManager
    @StateObject private var appState: AppState

    init() {
        let client = TelegramClient()
        _telegramClient = StateObject(wrappedValue: client)
        _downloadManager = StateObject(wrappedValue: DownloadManager(telegramClient: client))
        _appState = StateObject(wrappedValue: AppState())

        client.applyStoredCredentials()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environmentObject(telegramClient)
                .environmentObject(downloadManager)
                .environmentObject(appState)
        } label: {
            Image(systemName: downloadManager.hasActiveDownloads
                ? "arrow.down.circle.fill"
                : "arrow.down.circle")
                .foregroundStyle(Color(hex: "#2AABEE"))
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var showAddDownload: Bool = false
    @Published var showSettings: Bool = false
}
