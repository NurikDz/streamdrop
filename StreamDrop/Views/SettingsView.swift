import AppKit
import SwiftUI

@MainActor
final class SettingsInstallLog: ObservableObject {
    @Published var text = ""
    @Published var isInstalling = false

    func append(_ chunk: String) {
        text += chunk
    }

    func resetLog() {
        text = ""
    }
}

struct SettingsView: View {
    @EnvironmentObject var telegramClient: TelegramClient
    @EnvironmentObject var downloadManager: DownloadManager
    @EnvironmentObject var appState: AppState

    @AppStorage("apiId") private var apiId: String = ""
    @AppStorage("apiHash") private var apiHash: String = ""
    /// After Save & Connect (or restoring both values from Keychain), TDLib may ask for phone → code → 2FA in order.
    @AppStorage("telegramCredentialsCommitted") private var telegramCredentialsCommitted = false

    @StateObject private var installLog = SettingsInstallLog()

    @State private var ytDlpVersion: String = "Checking…"
    @State private var showInstallLog: Bool = false
    @State private var tdlibStatus: String = "Checking..."
    @State private var selectedTab: SettingsTab = .dependencies
    @State private var launchAtLoginOn: Bool = false
    @State private var launchAtLoginNotice: String?

    private var ytDlpIsReady: Bool {
        ytDlpVersion != "Not installed" && ytDlpVersion != "Checking…"
    }

    private var ytDlpStatusLine: String {
        if ytDlpVersion == "Checking…" { return "Checking…" }
        if ytDlpVersion == "Not installed" { return "Not installed" }
        return "Ready — \(ytDlpVersion)"
    }

    enum SettingsTab: String, CaseIterable {
        case dependencies = "Dependencies"
        case telegram = "Telegram"
        case downloads = "Downloads"
        case about = "About"

        var symbolName: String {
            switch self {
            case .dependencies: return "shippingbox.fill"
            case .telegram: return "paperplane.fill"
            case .downloads: return "arrow.down.circle.fill"
            case .about: return "info.circle.fill"
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: { appState.showSettings = false }) {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: "#888888"))
                }
                .buttonStyle(.plain)

                Text("Settings")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)

                Spacer()
            }
            .padding(.horizontal, 16)
            .frame(height: 48)

            Divider().background(Color(hex: "#2A2A2A"))

            HStack(spacing: 4) {
                ForEach(SettingsTab.allCases, id: \.self) { tab in
                    Button(action: { selectedTab = tab }) {
                        HStack(spacing: 5) {
                            Image(systemName: tab.symbolName)
                                .font(.system(size: 10))
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(selectedTab == tab ? Color(hex: "#2AABEE") : Color(hex: "#888888"))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            selectedTab == tab
                                ? Color(hex: "#2AABEE").opacity(0.12)
                                : Color.clear
                        )
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)

            Divider().background(Color(hex: "#2A2A2A"))

            ScrollView {
                VStack(spacing: 12) {
                    switch selectedTab {
                    case .dependencies: dependenciesTab
                    case .telegram: telegramTab
                    case .downloads: downloadsTab
                    case .about: aboutTab
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 420)
        .background(Color(hex: "#0D0D0D"))
        .onAppear {
            loadCredentialsFromKeychainIfNeeded()
            checkDependencies()
            syncLaunchAtLoginFromSystem()
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .dependencies { checkDependencies() }
            if tab == .about { syncLaunchAtLoginFromSystem() }
        }
    }

    /// One step at a time from TDLib: phone, then OTP, then cloud password only if the account has 2FA.
    private var showsTelegramSignInFlow: Bool {
        switch telegramClient.authState {
        case .waitingPhone, .waitingCode, .waitingPassword:
            return true
        default:
            return false
        }
    }

    /// Includes `.preparing` so users see progress while TDLib runs `setTdlibParameters` before the phone field.
    private var showTelegramAuthUI: Bool {
        guard telegramCredentialsCommitted else { return false }
        switch telegramClient.authState {
        case .preparing, .waitingPhone, .waitingCode, .waitingPassword:
            return true
        default:
            return false
        }
    }

    // MARK: - Dependencies Tab

    private var dependenciesTab: some View {
        VStack(spacing: 10) {
            sectionHeader(icon: "shippingbox.fill", title: "Required Dependencies")

            dependencyCard(
                icon: "paperplane.circle.fill",
                iconColor: Color(hex: "#2AABEE"),
                name: "TDLib (Telegram Library)",
                description: "Shipped inside the app via Swift Package Manager — no separate install.",
                status: tdlibStatus,
                isInstalled: tdlibStatus.contains("Ready"),
                installAction: nil,
                installLabel: nil
            )

            dependencyCard(
                icon: "play.circle.fill",
                iconColor: Color(hex: "#FF0000"),
                name: "yt-dlp",
                description: "Status reflects a real binary only (Application Support or app bundle). Install runs only when needed: bundle copy or official GitHub download.",
                status: ytDlpStatusLine,
                isInstalled: ytDlpIsReady,
                installAction: ytDlpIsReady ? nil : { installYtDlp() },
                installLabel: ytDlpIsReady ? nil : "Install yt-dlp"
            )

            if showInstallLog && !installLog.text.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Install log")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color(hex: "#888888"))
                    ScrollView {
                        Text(installLog.text)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color(hex: "#AAAAAA"))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(height: 100)
                    .padding(10)
                    .background(Color(hex: "#111111"))
                    .cornerRadius(8)
                }
            }

            settingsNote(
                icon: "info.circle",
                text: "Install yt-dlp uses Homebrew when available, otherwise copies from the app bundle or downloads the official macOS build from GitHub into Application Support."
            )
        }
    }

    // MARK: - Telegram Tab

    private var telegramTab: some View {
        VStack(spacing: 10) {
            sectionHeader(icon: "paperplane.fill", title: "1 · API credentials")

            settingsNote(
                icon: "link",
                text: "Enter API ID, then API Hash from my.telegram.org → API Development Tools. Tap Save & Connect. Only then Telegram asks for your phone, login code, and a 2FA password if your account uses one."
            )

            Button(action: {
                if let url = URL(string: "https://my.telegram.org/auth") {
                    NSWorkspace.shared.open(url)
                }
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.up.right.square")
                        .font(.system(size: 11))
                    Text("Open my.telegram.org")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color(hex: "#2AABEE"))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Color(hex: "#2AABEE").opacity(0.12))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2AABEE").opacity(0.3), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            settingsField(
                label: "API ID",
                icon: "number.circle",
                placeholder: "12345678",
                value: $apiId,
                isSecure: false
            )

            settingsField(
                label: "API Hash",
                icon: "key.fill",
                placeholder: "abc123def456...",
                value: $apiHash,
                isSecure: true
            )

            Button(action: saveAndConnect) {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                    Text("Save & Connect")
                        .font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 10)
                .background(
                    apiId.isEmpty || apiHash.isEmpty
                        ? Color(hex: "#2A2A2A")
                        : Color(hex: "#2AABEE")
                )
                .cornerRadius(8)
            }
            .buttonStyle(.plain)
            .disabled(apiId.isEmpty || apiHash.isEmpty)

            if showTelegramAuthUI {
                signInStepHeader
                VStack(alignment: .leading, spacing: 0) {
                    AuthView()
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(hex: "#111111"))
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
            }

            telegramConnectionStatusCard

            if telegramClient.authState == .ready {
                Button(action: {
                    Task { try? await telegramClient.signOut() }
                }) {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.right.square")
                            .font(.system(size: 11))
                        Text("Sign Out of Telegram")
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(Color(hex: "#FF4444"))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(hex: "#FF4444").opacity(0.1))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#FF4444").opacity(0.3), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Downloads Tab

    private var downloadsTab: some View {
        VStack(spacing: 10) {
            sectionHeader(icon: "arrow.down.circle.fill", title: "Download Settings")

            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text("Download Folder")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: "#CCCCCC"))
                } icon: {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "#888888"))
                }

                HStack(spacing: 8) {
                    Text(downloadManager.defaultDestination.path)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(hex: "#888888"))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Button(action: {
                        if let url = NSOpenPanel.pickFolder(prompt: "Choose Folder") {
                            downloadManager.defaultDestination = url
                        }
                    }) {
                        Text("Change")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(hex: "#2AABEE"))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color(hex: "#2AABEE").opacity(0.12))
                            .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(Color(hex: "#1A1A1A"))
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
            }

            Button(action: {
                NSWorkspace.shared.open(downloadManager.defaultDestination)
            }) {
                HStack(spacing: 6) {
                    Image(systemName: "folder.badge.questionmark")
                        .font(.system(size: 11))
                    Text("Open in Finder")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundStyle(Color(hex: "#888888"))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color(hex: "#1A1A1A"))
                .cornerRadius(6)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider().background(Color(hex: "#2A2A2A"))

            sectionHeader(icon: "arrow.down.circle", title: "Concurrency")

            concurrencyRow(
                icon: "paperplane.fill",
                iconColor: Color(hex: "#2AABEE"),
                label: "Telegram simultaneous downloads",
                value: $downloadManager.maxConcurrentTelegram,
                range: 1 ... 5,
                userDefaultsKey: "maxConcurrentTelegram",
                note: "Higher = faster total throughput. Each uses a separate TDLib multi-DC connection."
            )

            concurrencyRow(
                icon: "globe",
                iconColor: Color(hex: "#888888"),
                label: "Other platforms simultaneous downloads",
                value: $downloadManager.maxConcurrentOther,
                range: 1 ... 4,
                userDefaultsKey: "maxConcurrentOther",
                note: "Each yt-dlp process uses 16 parallel fragments internally."
            )

            Divider().background(Color(hex: "#2A2A2A"))

            settingsNote(
                icon: "bolt.fill",
                text: "yt-dlp runs with --concurrent-fragments 16 for all non-Telegram downloads. Telegram uses TDLib priority-32 multi-DC parallel download automatically."
            )
        }
    }

    // MARK: - About Tab

    private var aboutTab: some View {
        VStack(spacing: 10) {
            sectionHeader(icon: "info.circle.fill", title: "StreamDrop")

            VStack(spacing: 4) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Color(hex: "#2AABEE"))
                Text("StreamDrop")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                Text("Version 1.0")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(Color(hex: "#888888"))
            }
            .frame(maxWidth: .infinity)
            .padding(20)
            .background(Color(hex: "#1A1A1A"))
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))

            launchAtLoginCard

            VStack(spacing: 8) {
                linkRow(icon: "arrow.down.circle", label: "yt-dlp project", url: "https://github.com/yt-dlp/yt-dlp")
                linkRow(icon: "paperplane.fill", label: "TDLibKit", url: "https://github.com/Swiftgram/TDLibKit")
                linkRow(icon: "key.fill", label: "Telegram API credentials", url: "https://my.telegram.org/auth")
            }

            settingsNote(
                icon: "info.circle",
                text: "StreamDrop uses TDLib with priority-32 multi-DC connections for Telegram. Downloads from other platforms use yt-dlp with 16 concurrent fragments."
            )
        }
    }

    // MARK: - Sub-components

    private var signInStepHeader: some View {
        sectionHeader(icon: "person.badge.key.fill", title: signInStepTitle)
    }

    private var signInStepTitle: String {
        switch telegramClient.authState {
        case .preparing: return "Connecting to Telegram…"
        case .waitingPhone: return "2 · Phone number"
        case .waitingCode: return "3 · Login code"
        case .waitingPassword: return "4 · Two-factor password (if enabled)"
        default: return "Sign in to Telegram"
        }
    }

    private var telegramConnectionStatusCard: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: telegramStatusSymbolName)
                .font(.system(size: 14))
                .foregroundStyle(telegramStatusAccent)

            VStack(alignment: .leading, spacing: 4) {
                Text("Status")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: "#888888"))
                Text(telegramStatusDetail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(telegramStatusTextColor)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(12)
        .background(Color(hex: "#1A1A1A"))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
    }

    private var telegramStatusSymbolName: String {
        if telegramClient.errorMessage?.isEmpty == false { return "exclamationmark.circle.fill" }
        if !telegramCredentialsCommitted { return "key.horizontal.fill" }
        if telegramClient.authState == .ready { return "checkmark.circle.fill" }
        if telegramClient.authState == .preparing { return "arrow.triangle.2.circlepath" }
        return telegramClient.authState.symbolName
    }

    private var telegramStatusAccent: Color {
        if telegramClient.errorMessage?.isEmpty == false { return Color(hex: "#FF4444") }
        if !telegramCredentialsCommitted { return Color(hex: "#888888") }
        if telegramClient.authState == .ready { return Color(hex: "#00CC66") }
        if telegramClient.authState == .preparing { return Color(hex: "#2AABEE") }
        return Color(hex: "#888888")
    }

    private var telegramStatusTextColor: Color {
        if telegramClient.errorMessage?.isEmpty == false { return Color(hex: "#FF8888") }
        return .white
    }

    private var telegramStatusDetail: String {
        if !telegramCredentialsCommitted {
            if apiId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || apiHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "Enter API ID and API Hash from my.telegram.org, then tap Save & Connect."
            }
            return "Tap Save & Connect. Your phone number, login code, and 2FA password (only if your account uses Telegram two-factor) appear in the next steps."
        }
        if telegramClient.authState == .preparing {
            return "Initializing TDLib… Then enter your phone, the code Telegram sends, and 2FA only if your account requires it."
        }
        if let err = telegramClient.errorMessage, !err.isEmpty { return err }
        return telegramClient.authState.displayLabel
    }

    private func dependencyCard(
        icon: String,
        iconColor: Color,
        name: String,
        description: String,
        status: String,
        isInstalled: Bool,
        installAction: (() -> Void)?,
        installLabel: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(iconColor)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    HStack(spacing: 4) {
                        Circle()
                            .fill(isInstalled ? Color(hex: "#00CC66") : Color(hex: "#FF4444"))
                            .frame(width: 6, height: 6)
                        Text(status)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(isInstalled ? Color(hex: "#00CC66") : Color(hex: "#FF4444"))
                    }
                }
                Spacer()

                if !isInstalled, let action = installAction, let label = installLabel {
                    Button(action: action) {
                        HStack(spacing: 4) {
                            if installLog.isInstalling {
                                ProgressView().scaleEffect(0.6)
                            } else {
                                Image(systemName: "arrow.down.circle")
                                    .font(.system(size: 11))
                            }
                            Text(installLog.isInstalling ? "Installing..." : label)
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color(hex: "#2AABEE"))
                        .cornerRadius(6)
                    }
                    .buttonStyle(.plain)
                    .disabled(installLog.isInstalling)
                }
            }

            Text(description)
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: "#888888"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color(hex: "#1A1A1A"))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
    }

    private func settingsField(label: String, icon: String, placeholder: String, value: Binding<String>, isSecure: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Label(label, systemImage: icon)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color(hex: "#888888"))

            Group {
                if isSecure {
                    SecureField(placeholder, text: value)
                } else {
                    TextField(placeholder, text: value)
                }
            }
            .font(.system(size: 12, design: .monospaced))
            .foregroundStyle(.white)
            .padding(10)
            .background(Color(hex: "#1A1A1A"))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
        }
    }

    private func concurrencyRow(
        icon: String,
        iconColor: Color,
        label: String,
        value: Binding<Int>,
        range: ClosedRange<Int>,
        userDefaultsKey: String,
        note: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(iconColor)
                Text(label)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color(hex: "#CCCCCC"))
                Spacer()
                Stepper(value: value, in: range) {
                    Text("\(value.wrappedValue)")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(Color(hex: "#2AABEE"))
                        .frame(width: 24, alignment: .center)
                }
                .onChange(of: value.wrappedValue) { _, new in
                    UserDefaults.standard.set(new, forKey: userDefaultsKey)
                }
            }
            Text(note)
                .font(.system(size: 10))
                .foregroundStyle(Color(hex: "#666666"))
        }
        .padding(12)
        .background(Color(hex: "#1A1A1A"))
        .cornerRadius(8)
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
    }

    private func sectionHeader(icon: String, title: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: "#888888"))
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(hex: "#888888"))
                .textCase(.uppercase)
                .tracking(0.5)
            Spacer()
        }
    }

    private func settingsNote(icon: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: "#555555"))
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Color(hex: "#555555"))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(Color(hex: "#111111"))
        .cornerRadius(8)
    }

    private func linkRow(icon: String, label: String, url: String) -> some View {
        Button(action: {
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        }) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#888888"))
                    .frame(width: 20)
                Text(label)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: "#CCCCCC"))
                Spacer()
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 10))
                    .foregroundStyle(Color(hex: "#555555"))
            }
            .padding(10)
            .background(Color(hex: "#1A1A1A"))
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var launchAtLoginCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Open at login")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    Text("Run StreamDrop when you sign in to this Mac.")
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#888888"))
                }
                Spacer()
                Toggle(
                    "",
                    isOn: Binding(
                        get: { launchAtLoginOn },
                        set: { want in
                            launchAtLoginNotice = nil
                            launchAtLoginOn = want
                            Task { await applyLaunchAtLoginSetting(want) }
                        }
                    )
                )
                .labelsHidden()
                .toggleStyle(.switch)
            }
            if let note = launchAtLoginNotice, !note.isEmpty {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: "#FFAA66"))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .background(Color(hex: "#1A1A1A"))
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
    }

    private func syncLaunchAtLoginFromSystem() {
        launchAtLoginOn = LaunchAtLogin.isOnOrPending
        if LaunchAtLogin.status != .requiresApproval {
            launchAtLoginNotice = nil
        }
    }

    @MainActor
    private func applyLaunchAtLoginSetting(_ want: Bool) async {
        do {
            try LaunchAtLogin.setEnabled(want)
            launchAtLoginOn = LaunchAtLogin.isOnOrPending
            if LaunchAtLogin.status == .requiresApproval {
                launchAtLoginNotice =
                    "Approve StreamDrop under System Settings → General → Login Items."
            } else {
                launchAtLoginNotice = nil
            }
        } catch {
            launchAtLoginOn = LaunchAtLogin.isOnOrPending
            launchAtLoginNotice = error.localizedDescription
        }
    }

    // MARK: - Actions

    private func loadCredentialsFromKeychainIfNeeded() {
        var kId = KeychainHelper.load("apiId")?.trimmingCharacters(in: .whitespacesAndNewlines)
        var kHash = KeychainHelper.load("apiHash")?.trimmingCharacters(in: .whitespacesAndNewlines)
        if apiId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let id = kId, !id.isEmpty {
            apiId = id
        }
        if apiHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let h = kHash, !h.isEmpty {
            apiHash = h
        }
        let uiId = apiId.trimmingCharacters(in: .whitespacesAndNewlines)
        let uiHash = apiHash.trimmingCharacters(in: .whitespacesAndNewlines)
        if kId == nil, !uiId.isEmpty {
            KeychainHelper.save("apiId", value: uiId)
            kId = uiId
        }
        if kHash == nil, !uiHash.isEmpty {
            KeychainHelper.save("apiHash", value: uiHash)
            kHash = uiHash
        }
        let idOk = !(kId ?? "").isEmpty
        let hashOk = !(kHash ?? "").isEmpty
        telegramCredentialsCommitted = idOk && hashOk
    }

    private func checkDependencies() {
        tdlibStatus = "Ready — TDLib is embedded in the app (SPM)"

        Task {
            let version = await YtDlpClient.peekInstalledVersion()
            await MainActor.run {
                ytDlpVersion = version ?? "Not installed"
            }
        }
    }

    private static var isAppSandboxed: Bool {
        ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
    }

    private func ytDlpBootstrapInstall(log: SettingsInstallLog) async {
        do {
            try await YtDlpClient.installToApplicationSupportIfNeeded()
            await MainActor.run {
                log.append("yt-dlp installed to Application Support (bundled file or GitHub download).\n")
            }
        } catch {
            await MainActor.run {
                log.append("yt-dlp install failed: \(error.localizedDescription)\n")
            }
        }
    }

    private func installYtDlp() {
        installLog.isInstalling = true
        showInstallLog = true
        installLog.resetLog()

        Task { @MainActor in
            defer {
                installLog.isInstalling = false
                checkDependencies()
            }

            if Self.isAppSandboxed {
                installLog.append(
                    "App Sandbox is on: StreamDrop cannot execute Homebrew (macOS blocks it — the “brew doesn’t exist” error is normal). Using bundled yt-dlp or downloading the official macOS build from GitHub…\n\n"
                )
                await ytDlpBootstrapInstall(log: installLog)
                return
            }

            installLog.append("Checking for Homebrew…\n")
            var env = ProcessInfo.processInfo.environment
            let pathPrefix = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
            env["PATH"] = pathPrefix + ":" + (env["PATH"] ?? "")

            let brewPath: String = await withCheckedContinuation { cont in
                DispatchQueue.global(qos: .userInitiated).async {
                    cont.resume(returning: YtDlpBrewInstallRunner.findBrew(env: env))
                }
            }

            if !brewPath.isEmpty {
                installLog.append("Found Homebrew at \(brewPath)\nRunning: brew install yt-dlp\n\n")
                let exitCode: Int32 = await withCheckedContinuation { cont in
                    DispatchQueue.global(qos: .userInitiated).async {
                        let code = YtDlpBrewInstallRunner.runBrewInstall(brewPath: brewPath, env: env) { chunk in
                            DispatchQueue.main.async {
                                installLog.append(chunk)
                            }
                        }
                        cont.resume(returning: code)
                    }
                }
                if exitCode == 0 {
                    installLog.append("\nHomebrew finished. StreamDrop uses `/opt/homebrew/bin/yt-dlp` or `/usr/local/bin/yt-dlp` when present.\n")
                } else {
                    installLog.append("\nHomebrew install failed (exit \(exitCode)). Trying bundled / GitHub download…\n")
                    await ytDlpBootstrapInstall(log: installLog)
                }
            } else {
                installLog.append("Homebrew not found on PATH. Using bundled yt-dlp or GitHub download…\n")
                await ytDlpBootstrapInstall(log: installLog)
            }
        }
    }

    private func saveAndConnect() {
        let trimmedId = apiId.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHash = apiHash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let id = Int32(trimmedId), !trimmedHash.isEmpty else { return }
        apiId = trimmedId
        apiHash = trimmedHash
        KeychainHelper.save("apiId", value: trimmedId)
        KeychainHelper.save("apiHash", value: trimmedHash)
        telegramCredentialsCommitted = true
        telegramClient.errorMessage = nil
        telegramClient.configure(apiId: id, apiHash: trimmedHash)
    }
}

// `Process.waitUntilExit()` on the main actor freezes the menu-bar UI; brew runs here on a utility queue.
private enum YtDlpBrewInstallRunner {
    static func findBrew(env: [String: String]) -> String {
        let candidates = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        for path in candidates where FileManager.default.fileExists(atPath: path) {
            return path
        }
        let which = Process()
        which.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        which.arguments = ["brew"]
        which.environment = env
        let whichPipe = Pipe()
        which.standardOutput = whichPipe
        which.standardError = Pipe()
        try? which.run()
        which.waitUntilExit()
        return String(data: whichPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func runBrewInstall(brewPath: String, env: [String: String], append: @escaping (String) -> Void) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: brewPath)
        process.arguments = ["install", "yt-dlp"]
        process.environment = env
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            append(chunk)
        }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus
        } catch {
            append("Process error: \(error.localizedDescription)\n")
            return -1
        }
    }
}
