import SwiftUI

struct AuthView: View {
    @EnvironmentObject var telegramClient: TelegramClient

    @State private var phone: String = ""
    @State private var code: String = ""
    @State private var password: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch telegramClient.authState {
            case .waitingPhone:
                Label("Phone number", systemImage: "phone.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: "#888888"))
                TextField("+1 555 000 0000", text: $phone)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(Color(hex: "#1A1A1A"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
                actionButton("Send Code", symbol: "arrow.right.circle.fill") {
                    Task { try? await telegramClient.sendPhone(phone) }
                }

            case .waitingCode:
                Label("Verification code", systemImage: "number.circle.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: "#888888"))
                TextField("12345", text: $code)
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(hex: "#2AABEE"))
                    .multilineTextAlignment(.center)
                    .padding(10)
                    .background(Color(hex: "#1A1A1A"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
                actionButton("Verify Code", symbol: "checkmark.circle.fill") {
                    Task { try? await telegramClient.sendCode(code) }
                }

            case .waitingPassword:
                Label("2FA Password", systemImage: "lock.fill")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color(hex: "#888888"))
                SecureField("Your 2FA password", text: $password)
                    .font(.system(size: 13, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(Color(hex: "#1A1A1A"))
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color(hex: "#2A2A2A"), lineWidth: 1))
                actionButton("Sign In", symbol: "arrow.right.square.fill") {
                    Task { try? await telegramClient.sendPassword(password) }
                }

            case .error(let msg):
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .foregroundStyle(Color(hex: "#FF4444"))
                    Text(msg)
                        .font(.system(size: 11))
                        .foregroundStyle(Color(hex: "#FF4444"))
                }

            case .preparing:
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.85)
                    Text("Connecting to Telegram…")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(hex: "#888888"))
                }

            default:
                EmptyView()
            }

            if telegramClient.isLoading {
                ProgressView()
                    .scaleEffect(0.8)
                    .frame(maxWidth: .infinity)
            }
        }
        .onAppear(perform: syncPhoneFromKeychainIfNeeded)
        .onChange(of: telegramClient.authState) { oldState, newState in
            if case .waitingPhone = newState { syncPhoneFromKeychainIfNeeded() }
            if newState == .waitingCode, oldState != .waitingCode { code = "" }
            if newState == .waitingPassword, oldState != .waitingPassword { password = "" }
        }
    }

    private func syncPhoneFromKeychainIfNeeded() {
        guard case .waitingPhone = telegramClient.authState else { return }
        if phone.isEmpty, !telegramClient.phoneNumber.isEmpty {
            phone = telegramClient.phoneNumber
        }
    }

    private func actionButton(_ label: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 12))
                Text(label).font(.system(size: 13, weight: .semibold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(Color(hex: "#2AABEE"))
            .cornerRadius(8)
        }
        .buttonStyle(.plain)
        .disabled(telegramClient.isLoading)
    }
}
