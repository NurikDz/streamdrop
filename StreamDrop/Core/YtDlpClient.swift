import Foundation

private enum YtDlpPaths {
    private static var streamDropSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("StreamDrop", isDirectory: true)
    }

    static func applicationSupportBinaryURL() -> URL {
        streamDropSupportDirectory.appendingPathComponent("yt-dlp")
    }

    static func ensureApplicationSupportBinaryURL() throws -> URL {
        try FileManager.default.createDirectory(at: streamDropSupportDirectory, withIntermediateDirectories: true)
        return applicationSupportBinaryURL()
    }
}

extension YtDlpClient {
    private static let systemYtDlpPaths = ["/opt/homebrew/bin/yt-dlp", "/usr/local/bin/yt-dlp"]

    /// Prefer Homebrew / standard paths so status matches `brew install` without copying.
    nonisolated static func preferredExecutableURL() -> URL? {
        for path in systemYtDlpPaths where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// Read-only: does **not** download or copy. Used by Settings to show accurate “installed” state.
    nonisolated static func peekInstalledVersion() async -> String? {
        if let sys = preferredExecutableURL(), let v = await runVersionOnly(executable: sys) {
            return v
        }
        let dest = YtDlpPaths.applicationSupportBinaryURL()
        if FileManager.default.fileExists(atPath: dest.path),
           let v = await runVersionOnly(executable: dest) {
            return v
        }
        if let bundled = Bundle.main.url(forResource: "yt-dlp", withExtension: nil),
           FileManager.default.fileExists(atPath: bundled.path),
           let v = await runVersionOnly(executable: bundled) {
            return v
        }
        return nil
    }

    nonisolated private static func runVersionOnly(executable: URL) async -> String? {
        await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let process = Process()
                process.executableURL = executable
                process.arguments = ["--version"]
                let out = Pipe()
                let err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do {
                    try process.run()
                    process.waitUntilExit()
                    let data = out.fileHandleForReading.readDataToEndOfFile()
                    let s = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if process.terminationStatus == 0, !s.isEmpty {
                        cont.resume(returning: s)
                    } else {
                        cont.resume(returning: nil)
                    }
                } catch {
                    cont.resume(returning: nil)
                }
            }
        }
    }
}

actor YtDlpClient {

    /// Official macOS binary (PyInstaller). Used when the app bundle does not include `yt-dlp`.
    private static let officialMacOSBinaryURL = URL(
        string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos"
    )!

    /// Avoids system proxy / PAC prompts when fetching the binary from GitHub.
    private static let githubDownloadSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [
            "HTTPEnable": 0,
            "HTTPSEnable": 0,
            "SOCKSEnable": 0,
            "FTPEnable": 0,
        ] as [AnyHashable: Any]
        return URLSession(configuration: config)
    }()

    /// Ensures `~/Library/Application Support/StreamDrop/yt-dlp` exists: bundle copy, else download from GitHub.
    static func installToApplicationSupportIfNeeded() async throws {
        let dest = try YtDlpPaths.ensureApplicationSupportBinaryURL()
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            return
        }
        if let bundled = Bundle.main.url(forResource: "yt-dlp", withExtension: nil),
           FileManager.default.fileExists(atPath: bundled.path) {
            try FileManager.default.copyItem(at: bundled, to: dest)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
            return
        }
        try await downloadOfficialBinary(to: dest)
    }

    private static func downloadOfficialBinary(to dest: URL) async throws {
        let (tempURL, response) = try await githubDownloadSession.download(from: officialMacOSBinaryURL)
        guard let http = response as? HTTPURLResponse else {
            throw YtDlpError.downloadFailed("Invalid response downloading yt-dlp")
        }
        guard (200 ... 299).contains(http.statusCode) else {
            throw YtDlpError.downloadFailed("yt-dlp download HTTP \(http.statusCode)")
        }
        if FileManager.default.fileExists(atPath: dest.path) {
            try FileManager.default.removeItem(at: dest)
        }
        try FileManager.default.moveItem(at: tempURL, to: dest)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: dest.path)
    }

    private func resolvedBinaryURL() async throws -> URL {
        if let sys = Self.preferredExecutableURL() {
            return sys
        }
        try await Self.installToApplicationSupportIfNeeded()
        let dest = YtDlpPaths.applicationSupportBinaryURL()
        guard FileManager.default.fileExists(atPath: dest.path) else {
            throw YtDlpError.binaryNotFound
        }
        return dest
    }

    func download(
        url: String,
        destination: URL,
        progress: @escaping @Sendable (Double, Int64, Int64, Double) -> Void
    ) async throws {
        let binary = try await resolvedBinaryURL()

        let outputTemplate = destination.deletingPathExtension().path + ".%(ext)s"

        let process = Process()
        process.executableURL = binary
        process.arguments = [
            url,
            "-o", outputTemplate,
            "--concurrent-fragments", "16",
            "--no-part",
            "--newline",
            "--progress-template",
            "%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress.speed)s|%(progress.eta)s",
            "-f", "best/bestvideo+bestaudio/bestvideo/bestaudio/worst",
            "--merge-output-format", "mp4",
            "--no-playlist",
            "--retries", "10",
            "--fragment-retries", "10",
        ]

        // Progress lines go to stderr by default; discard stdout so its pipe cannot fill and block the process.
        let progressPipe = Pipe()
        guard let stdoutSink = FileHandle(forWritingAtPath: "/dev/null") else {
            throw YtDlpError.downloadFailed("Could not open /dev/null")
        }
        process.standardOutput = stdoutSink
        process.standardError = progressPipe

        try process.run()

        for try await line in progressPipe.fileHandleForReading.bytes.lines {
            if line.hasPrefix("{") { continue }
            let parts = line.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 4 else { continue }

            let downloaded = Int64(parts[0].trimmingCharacters(in: .whitespaces)) ?? 0
            let total = Int64(parts[1].trimmingCharacters(in: .whitespaces))
                ?? Int64(parts[2].trimmingCharacters(in: .whitespaces))
                ?? 0
            let speed = Double(parts[3].trimmingCharacters(in: .whitespaces)) ?? 0
            let prog = total > 0 ? Double(downloaded) / Double(total) : 0

            await MainActor.run {
                progress(prog, downloaded, total, speed)
            }
        }

        process.waitUntilExit()
        if process.terminationStatus != 0 {
            throw YtDlpError.downloadFailed("yt-dlp exited with code \(process.terminationStatus)")
        }
    }

    func getFormats(url: String) async throws -> [VideoFormat] {
        let binary = try await resolvedBinaryURL()
        let process = Process()
        process.executableURL = binary
        process.arguments = [url, "-J", "--no-playlist"]

        let pipe = Pipe()
        process.standardOutput = pipe
        guard let stderrSink = FileHandle(forWritingAtPath: "/dev/null") else {
            throw YtDlpError.downloadFailed("Could not open /dev/null")
        }
        process.standardError = stderrSink
        try process.run()

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let formats = json["formats"] as? [[String: Any]] else {
            return []
        }

        return formats.compactMap { f -> VideoFormat? in
            guard let id = f["format_id"] as? String else { return nil }
            let ext = f["ext"] as? String ?? "mp4"
            let width = Self.jsonInt(f["width"])
            let height = Self.jsonInt(f["height"])
            let resolution: String
            if width > 0 {
                resolution = "\(width)x\(height)"
            } else {
                resolution = (f["resolution"] as? String) ?? "audio"
            }
            let filesize = Self.jsonInt64(f["filesize"]) ?? Self.jsonInt64(f["filesize_approx"]) ?? 0
            let tbr = Self.jsonDouble(f["tbr"])
            return VideoFormat(id: id, ext: ext, resolution: resolution, fileSizeBytes: filesize, bitrateKbps: tbr)
        }
    }

    func version() async throws -> String {
        let binary = try await resolvedBinaryURL()
        let process = Process()
        process.executableURL = binary
        process.arguments = ["--version"]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
    }

    private static func jsonInt(_ value: Any?) -> Int {
        if let i = value as? Int { return i }
        if let d = value as? Double { return Int(d) }
        return 0
    }

    private static func jsonInt64(_ value: Any?) -> Int64? {
        if let i = value as? Int64 { return i }
        if let i = value as? Int { return Int64(i) }
        if let d = value as? Double { return Int64(d) }
        return nil
    }

    private static func jsonDouble(_ value: Any?) -> Double {
        if let d = value as? Double { return d }
        if let i = value as? Int { return Double(i) }
        return 0
    }
}

struct VideoFormat: Identifiable {
    let id: String
    let ext: String
    let resolution: String
    let fileSizeBytes: Int64
    let bitrateKbps: Double

    var displayLabel: String { "\(resolution) • \(ext.uppercased()) • \(FormatHelper.size(fileSizeBytes))" }
}

enum YtDlpError: LocalizedError {
    case binaryNotFound
    case downloadFailed(String)

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return "yt-dlp binary not found and could not be downloaded."
        case .downloadFailed(let m):
            return "Download failed: \(m)"
        }
    }
}
