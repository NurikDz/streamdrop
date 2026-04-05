import Foundation

enum AuthState: Equatable {
    /// TDLib is starting; waiting for `setTdlibParameters` to finish (before phone/code steps).
    case preparing
    case idle
    case waitingPhone
    case waitingCode
    case waitingPassword
    case ready
    case error(String)

    var displayLabel: String {
        switch self {
        case .preparing: return "Starting Telegram…"
        case .idle: return "Not connected"
        case .waitingPhone: return "Enter phone number"
        case .waitingCode: return "Enter verification code"
        case .waitingPassword: return "Enter 2FA password"
        case .ready: return "Connected"
        case .error(let msg): return "Error: \(msg)"
        }
    }

    var symbolName: String {
        switch self {
        case .preparing: return "arrow.triangle.2.circlepath"
        case .idle: return "circle"
        case .waitingPhone: return "phone.fill"
        case .waitingCode: return "number.circle.fill"
        case .waitingPassword: return "lock.fill"
        case .ready: return "checkmark.circle.fill"
        case .error: return "exclamationmark.circle.fill"
        }
    }

    var isConnected: Bool { self == .ready }
}
