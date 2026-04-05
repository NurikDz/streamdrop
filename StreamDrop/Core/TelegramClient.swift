import Combine
import Foundation
import TDLibKit

@MainActor
final class TelegramClient: ObservableObject {
    @Published var authState: AuthState = .idle
    @Published var phoneNumber: String = ""
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?

    private let tdLibManager = TDLibClientManager()
    private var tdClient: TDLibClient?
    /// TDLib client id we last successfully ran `setTdlibParameters` for. If `authState` is still `.ready` but
    /// `tdClient` was recreated (stale unregister / `authorizationStateClosed`), we must configure again — the old
    /// early-return only compared `authState`, which broke reconnect.
    private var tdlibConfiguredClientId: Int32?
    private var configureParametersTask: Task<Void, Never>?

    private var pendingDownloads: [Int: CheckedContinuation<URL, Swift.Error>] = [:]
    private var downloadProgressHandlers: [Int: (Int64, Int64) -> Void] = [:]

    private static let updateDecoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()

    init() {}

    // MARK: - Configuration

    /// Loads API ID/hash from Keychain (trimmed), then `@AppStorage` UserDefaults, persists missing Keychain entries, and calls `configure` when valid.
    func applyStoredCredentials() {
        let kIdOpt = KeychainHelper.load("apiId")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let kHashOpt = KeychainHelper.load("apiHash")?.trimmingCharacters(in: .whitespacesAndNewlines)
        let idRaw: String = {
            if let s = kIdOpt, !s.isEmpty { return s }
            return UserDefaults.standard.string(forKey: "apiId")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }()
        let hashRaw: String = {
            if let s = kHashOpt, !s.isEmpty { return s }
            return UserDefaults.standard.string(forKey: "apiHash")?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        }()
        guard !idRaw.isEmpty, !hashRaw.isEmpty, let id = Int32(idRaw) else { return }
        if kIdOpt?.isEmpty != false { KeychainHelper.save("apiId", value: idRaw) }
        if kHashOpt?.isEmpty != false { KeychainHelper.save("apiHash", value: hashRaw) }
        configure(apiId: id, apiHash: hashRaw)
    }

    func configure(apiId: Int32, apiHash: String) {
        phoneNumber = KeychainHelper.load("phone") ?? ""

        // TDLibKit drops the client from routing when authorizationStateClosed arrives (e.g. session
        // terminated in the official Telegram app). We must not keep using that reference.
        if let existing = tdClient, tdLibManager.clients[existing.id] == nil {
            tdClient = nil
            tdlibConfiguredClientId = nil
        }

        if tdClient == nil {
            let client = tdLibManager.createClient { [weak self] data, _ in
                guard let self else { return }
                Task { @MainActor in
                    self.dispatchRawUpdate(data)
                }
            }
            tdClient = client
        }

        guard let client = tdClient else { return }

        let clientId = client.id
        // Skip re-sending parameters only for this same live client instance (not a stale `.ready` + new client).
        if tdlibConfiguredClientId == clientId {
            switch authState {
            case .ready, .waitingPhone, .waitingCode, .waitingPassword:
                return
            case .preparing, .idle, .error:
                break
            }
        }

        configureParametersTask?.cancel()
        let hash = apiHash
        let numericId = apiId

        configureParametersTask = Task { [weak self] in
            guard let self else { return }
            do {
                try Task.checkCancellation()
                _ = try await client.setLogVerbosityLevel(newVerbosityLevel: 0)
                try Task.checkCancellation()
                _ = try await client.setTdlibParameters(
                    apiHash: hash,
                    apiId: Int(numericId),
                    applicationVersion: "1.0",
                    databaseDirectory: Self.databaseDirectory,
                    databaseEncryptionKey: nil,
                    deviceModel: "Mac",
                    filesDirectory: Self.filesDirectory,
                    systemLanguageCode: "en",
                    systemVersion: "macOS",
                    useChatInfoDatabase: true,
                    useFileDatabase: true,
                    useMessageDatabase: true,
                    useSecretChats: false,
                    useTestDc: false
                )
                try Task.checkCancellation()
                let auth = try await client.getAuthorizationState()
                await MainActor.run {
                    self.tdlibConfiguredClientId = clientId
                    self.errorMessage = nil
                    self.handleAuthUpdate(auth)
                }
            } catch is CancellationError {
                // Replaced by a newer configure() call.
            } catch {
                await MainActor.run {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    private func dispatchRawUpdate(_ data: Data) {
        guard let update = try? Self.updateDecoder.decode(Update.self, from: data) else { return }
        handleUpdate(update)
    }

    // MARK: - Auth

    func sendPhone(_ phone: String) async throws {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        guard let client = tdClient else { throw TGError.notConfigured }
        try await client.setAuthenticationPhoneNumber(
            phoneNumber: phone,
            settings: PhoneNumberAuthenticationSettings(
                allowFlashCall: false,
                allowMissedCall: false,
                allowSmsRetrieverApi: false,
                authenticationTokens: [],
                firebaseAuthenticationSettings: nil,
                hasUnknownPhoneNumber: false,
                isCurrentPhoneNumber: false
            )
        )
        KeychainHelper.save("phone", value: phone)
        phoneNumber = phone
        handleAuthUpdate(try await client.getAuthorizationState())
    }

    func sendCode(_ code: String) async throws {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        guard let client = tdClient else { throw TGError.notConfigured }
        _ = try await client.checkAuthenticationCode(code: code)
        handleAuthUpdate(try await client.getAuthorizationState())
    }

    func sendPassword(_ password: String) async throws {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        guard let client = tdClient else { throw TGError.notConfigured }
        _ = try await client.checkAuthenticationPassword(password: password)
        handleAuthUpdate(try await client.getAuthorizationState())
    }

    func signOut() async throws {
        guard let client = tdClient else { return }
        _ = try await client.logOut()
        KeychainHelper.deleteAll()
        phoneNumber = ""
        authState = .idle
    }

    // MARK: - Channel / Message fetching

    func resolveChannel(_ linkOrUsername: String) async throws -> Int64 {
        guard let client = tdClient else { throw TGError.notConfigured }
        var username = linkOrUsername
        if username.contains("t.me/") {
            username = username.components(separatedBy: "t.me/").last ?? username
        }
        username = username.trimmingCharacters(in: CharacterSet(charactersIn: "@/"))
        if let slash = username.firstIndex(of: "/") {
            username = String(username[..<slash])
        }
        let chat = try await client.searchPublicChat(username: username)
        return chat.id
    }

    /// Resolves pasted `t.me/...` / `https://t.me/...` input: single post → one item; channel → recent downloadable files.
    func fileMessagesForUserInput(_ raw: String) async throws -> [TelegramFileMessage] {
        guard let client = tdClient else { throw TGError.notConfigured }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TGError.invalidLink }

        let urlForInfo = Self.normalizedTelegramURL(trimmed)
        if let info = try? await client.getMessageLinkInfo(url: urlForInfo) {
            if let msg = info.message, info.chatId != 0 {
                guard let fileMsg = Self.mapMessageToFileMessage(msg, chatId: info.chatId) else {
                    throw TGError.notDownloadableContent
                }
                return [fileMsg]
            }
            if info.chatId != 0 {
                throw TGError.channelUseBrowse
            }
        }

        guard let parsed = URL(string: urlForInfo) else {
            throw TGError.invalidLink
        }
        if Self.telegramPathIsPublicUsernameOnly(path: parsed.path) {
            throw TGError.channelUseBrowse
        }
        if Self.telegramPathSuggestsMessageLink(path: parsed.path) {
            throw TGError.messageLinkUnavailable
        }

        let chatId = try await resolveChannel(trimmed)
        let batch = try await fetchMessages(chatId: chatId)
        if batch.isEmpty { throw TGError.noFilesInRecentMessages }
        return batch
    }

    func fetchMessages(chatId: Int64, limit: Int = 50) async throws -> [TelegramFileMessage] {
        guard let client = tdClient else { throw TGError.notConfigured }
        let history = try await client.getChatHistory(
            chatId: chatId,
            fromMessageId: 0,
            limit: limit,
            offset: 0,
            onlyLocal: false
        )
        return history.messages?.compactMap { Self.mapMessageToFileMessage($0, chatId: chatId) } ?? []
    }

    private static func normalizedTelegramURL(_ raw: String) -> String {
        if raw.hasPrefix("http://") || raw.hasPrefix("https://") { return raw }
        if raw.hasPrefix("t.me/") { return "https://" + raw }
        let path = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "https://t.me/\(path)"
    }

    /// Path like `/channel` — no post id (TDLib did not return a message above).
    private static func telegramPathIsPublicUsernameOnly(path: String) -> Bool {
        let parts = path.split(separator: "/").filter { !$0.isEmpty }
        return parts.count == 1
    }

    /// Path like `/c/<internal>/<msg>` or `/channel/<msgId>`.
    private static func telegramPathSuggestsMessageLink(path: String) -> Bool {
        let parts = path.split(separator: "/").filter { !$0.isEmpty }.map(String.init)
        guard let first = parts.first else { return false }
        if first == "c", parts.count >= 3, Int(parts[1]) != nil, Int(parts[2]) != nil { return true }
        if parts.count >= 2, Int(parts[1]) != nil { return true }
        return false
    }

    private static func mapMessageToFileMessage(_ msg: Message, chatId: Int64) -> TelegramFileMessage? {
        let date = Date(timeIntervalSince1970: TimeInterval(msg.date))
        switch msg.content {
        case .messageDocument(let doc):
            let file = doc.document.document
            return TelegramFileMessage(
                id: msg.id,
                chatId: chatId,
                fileId: file.id,
                fileName: doc.document.fileName,
                fileSize: file.size,
                mimeType: doc.document.mimeType,
                date: date
            )
        case .messageVideo(let mv):
            let file = mv.video.video
            let name = mv.video.fileName
            return TelegramFileMessage(
                id: msg.id,
                chatId: chatId,
                fileId: file.id,
                fileName: name.isEmpty ? "video.mp4" : name,
                fileSize: file.size,
                mimeType: mv.video.mimeType,
                date: date
            )
        case .messageAudio(let ma):
            let file = ma.audio.audio
            let name = ma.audio.fileName
            return TelegramFileMessage(
                id: msg.id,
                chatId: chatId,
                fileId: file.id,
                fileName: name.isEmpty ? "audio.mp3" : name,
                fileSize: file.size,
                mimeType: ma.audio.mimeType,
                date: date
            )
        default:
            return nil
        }
    }

    // MARK: - File Download (Multi-DC parallel, priority 32)

    func downloadFile(
        fileId: Int,
        priority: Int32 = 32,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> URL {
        guard let client = tdClient else { throw TGError.notConfigured }

        let id = fileId
        downloadProgressHandlers[id] = { d, t in
            progress(d, t)
        }

        return try await withCheckedThrowingContinuation { continuation in
            pendingDownloads[id] = continuation

            Task {
                do {
                    let file = try await client.downloadFile(
                        fileId: id,
                        limit: 0,
                        offset: 0,
                        priority: Int(priority),
                        synchronous: false
                    )
                    await MainActor.run {
                        if file.local.isDownloadingCompleted, !file.local.path.isEmpty,
                           let cont = self.pendingDownloads.removeValue(forKey: id) {
                            self.downloadProgressHandlers.removeValue(forKey: id)
                            cont.resume(returning: URL(fileURLWithPath: file.local.path))
                        }
                    }
                } catch {
                    await MainActor.run {
                        if let cont = self.pendingDownloads.removeValue(forKey: id) {
                            self.downloadProgressHandlers.removeValue(forKey: id)
                            cont.resume(throwing: error)
                        }
                    }
                }
            }
        }
    }

    func cancelDownload(fileId: Int) {
        let id = fileId
        guard let client = tdClient else {
            pendingDownloads[id]?.resume(throwing: TGError.cancelled)
            pendingDownloads.removeValue(forKey: id)
            downloadProgressHandlers.removeValue(forKey: id)
            return
        }
        Task {
            _ = try? await client.cancelDownloadFile(fileId: id, onlyIfPending: false)
            await MainActor.run {
                self.pendingDownloads[id]?.resume(throwing: TGError.cancelled)
                self.pendingDownloads.removeValue(forKey: id)
                self.downloadProgressHandlers.removeValue(forKey: id)
            }
        }
    }

    // MARK: - Update handling

    private func handleUpdate(_ update: Update) {
        switch update {
        case .updateAuthorizationState(let u):
            handleAuthUpdate(u.authorizationState)
        case .updateFile(let u):
            handleFileUpdate(u.file)
        default:
            break
        }
    }

    private func handleAuthUpdate(_ state: AuthorizationState) {
        switch state {
        case .authorizationStateWaitTdlibParameters:
            authState = .preparing
        case .authorizationStateWaitPhoneNumber:
            authState = .waitingPhone
        case .authorizationStateWaitCode:
            authState = .waitingCode
        case .authorizationStateWaitPassword:
            authState = .waitingPassword
        case .authorizationStateReady:
            authState = .ready
        case .authorizationStateLoggingOut, .authorizationStateClosing:
            authState = .idle
        case .authorizationStateClosed:
            authState = .idle
            tearDownTdClientAfterRemoteClose()
        default:
            break
        }
    }

    /// After `authorizationStateClosed`, TDLibKit unregisters the client — our `tdClient` must be discarded
    /// so the next `configure` creates a new one (e.g. after ending the session in the official Telegram app).
    private func tearDownTdClientAfterRemoteClose() {
        configureParametersTask?.cancel()
        configureParametersTask = nil
        tdlibConfiguredClientId = nil
        failAllPendingDownloads(TGError.sessionEnded)
        tdClient = nil
    }

    private func failAllPendingDownloads(_ error: some Swift.Error) {
        for (_, cont) in pendingDownloads {
            cont.resume(throwing: error)
        }
        pendingDownloads.removeAll()
        downloadProgressHandlers.removeAll()
    }

    private func handleFileUpdate(_ file: File) {
        let fileId = file.id
        let downloaded = file.local.downloadedSize
        let total = file.expectedSize

        downloadProgressHandlers[fileId]?(downloaded, total)

        if file.local.isDownloadingCompleted, !file.local.path.isEmpty,
           let continuation = pendingDownloads.removeValue(forKey: fileId) {
            downloadProgressHandlers.removeValue(forKey: fileId)
            continuation.resume(returning: URL(fileURLWithPath: file.local.path))
        }
    }

    // MARK: - Paths

    private static var databaseDirectory: String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("StreamDrop/tdlib")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.path
    }

    private static var filesDirectory: String {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("StreamDrop/files")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.path
    }
}

// MARK: - Supporting types

struct TelegramFileMessage: Identifiable {
    let id: Int64
    let chatId: Int64
    let fileId: Int
    let fileName: String
    let fileSize: Int64
    let mimeType: String
    let date: Foundation.Date
}

enum TGError: LocalizedError, Sendable {
    case notConfigured
    case sessionEnded
    case cancelled
    case invalidLink
    case notDownloadableContent
    case noFilesInRecentMessages
    case channelUseBrowse
    case messageLinkUnavailable

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Telegram not configured. Add API credentials in Settings."
        case .sessionEnded:
            return "Telegram session ended (for example, the account was signed out elsewhere). Open Settings → Telegram and tap Save & Connect to sign in again."
        case .cancelled:
            return "Download cancelled."
        case .invalidLink:
            return "Invalid Telegram link."
        case .notDownloadableContent:
            return "This Telegram message has no downloadable file (document, video, or audio)."
        case .noFilesInRecentMessages:
            return "No downloadable files in recent channel messages. Use “Browse channel files” to pick one."
        case .channelUseBrowse:
            return "That link is a channel, not a single file. Tap “Browse channel files”, select files, then Download."
        case .messageLinkUnavailable:
            return "Could not open this Telegram post. Try again or use “Browse channel files”."
        }
    }
}
