import Foundation
import ServiceManagement

enum LaunchAtLogin {
    /// Reflects whether the app is registered to open when the user logs in (macOS 13+ API).
    static var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    static var isEnabled: Bool {
        status == .enabled
    }

    /// `true` if registered or waiting for the user to approve in System Settings → General → Login Items.
    static var isOnOrPending: Bool {
        switch status {
        case .enabled, .requiresApproval:
            return true
        default:
            return false
        }
    }

    static func setEnabled(_ on: Bool) throws {
        if on {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
