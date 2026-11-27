import SwiftUI
import AppKit

struct AccountLoginView: View {
    @EnvironmentObject private var model: IPADeskModel
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 12) {
                    AppBrandIcon(size: 42)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("IPA Decryption").font(.title3.weight(.semibold))
                        Text("使用自己的 Apple Account 下载 App")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                if model.loginPrompt == .twoFactor {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("双重认证").font(.headline)
                        TextField("输入 Apple 发送的验证码", text: $model.loginTwoFactorCode)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { model.submitTwoFactorCode() }
                        Text("验证码只在本次登录流程中使用。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        model.submitTwoFactorCode()
                    } label: {
                        Label("验证并登录", systemImage: "arrow.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.loginTwoFactorCode.isEmpty)
                } else if model.isLoggingIn {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(model.loginPrompt == .waitingForPassword ? "正在安全提交登录信息…" : "正在连接 App Store…")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("取消") { model.cancelLogin() }
                                .buttonStyle(.borderless)
                        }
                        Text("首次登录可能需要较长时间，请保持此窗口打开并耐心等待。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("请登录与此 Mac 上 App Store 相同的 Apple Account。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("Apple Account 邮箱或手机号", text: $email)
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                        SecureField("密码", text: $password)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(signIn)
                    }
                    Button(action: signIn) {
                        Label("登录并继续", systemImage: "arrow.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                    Text("密码通过交互式 PTY 交给 ipatool，不会放进进程参数或日志；登录会话保存在本机 Keychain。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error = model.loginError { InlineNotice(text: error, style: .warning) }
            }
            .padding(24)
            .frame(width: 390)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func signIn() {
        model.beginLogin(email: email, password: password)
        password = ""
    }
}
