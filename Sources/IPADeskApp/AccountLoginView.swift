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
                        HStack {
                            Text("双重认证").font(.headline)
                            Spacer()
                            Button("返回修改账号或密码") { model.cancelLogin() }.buttonStyle(.borderless)
                        }
                        TextField("输入六位验证码", text: $model.loginTwoFactorCode)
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
                } else if model.isLoggingIn && model.loginPrompt != .confirmCodeReceipt {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text(progressTitle).foregroundStyle(.secondary)
                            Spacer()
                            Button("取消") { model.cancelLogin() }
                                .buttonStyle(.borderless)
                        }
                        Text(progressHint)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    if model.loginPrompt == .confirmCodeReceipt {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("收到 Apple 验证码了吗？").font(.headline)
                            Text("账号或密码有误时也可能出现此提示。若未收到验证码，请核对账号并重新输入密码。")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            HStack {
                                Button("已收到，输入验证码") { model.confirmCodeReceived() }
                                    .buttonStyle(.borderedProminent)
                                Button("取消本次登录") { model.cancelLogin() }
                                    .buttonStyle(.borderless)
                            }
                        }
                        Divider()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("请登录与此 Mac 上 App Store 相同的 Apple Account。")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        TextField("Apple Account 邮箱或手机号", text: credentialBinding($email))
                            .textFieldStyle(.roundedBorder)
                            .autocorrectionDisabled()
                        SecureField("密码", text: credentialBinding($password))
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(signIn)
                    }
                    Button(action: signIn) {
                        Label("登录并继续", systemImage: "arrow.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                    HStack {
                        Button { model.checkLoginNetwork() } label: {
                            Label("检查环境与网络", systemImage: "network")
                        }
                        .disabled(model.isLoggingIn)
                        Spacer()
                        if model.loginDiagnostics != nil {
                            Button { model.copyLoginDiagnostics() } label: {
                                Label(model.didCopyLoginDiagnostics ? "已复制" : "复制脱敏诊断",
                                      systemImage: model.didCopyLoginDiagnostics ? "checkmark" : "doc.on.doc")
                            }
                            .help("包含系统、芯片、工具版本、代理类型和检查结果，不含账号或凭据。")
                        }
                    }
                    .buttonStyle(.link)
                    Text("密码通过交互式 PTY 交给 ipatool，不会放进进程参数或日志；登录会话保存在本机 Keychain。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error = model.loginError {
                    InlineNotice(text: error, style: .warning).textSelection(.enabled)
                }
                if let result = model.networkCheckResult {
                    InlineNotice(text: result, style: .success).textSelection(.enabled)
                }
            }
            .padding(24)
            .frame(width: 390)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var progressTitle: String {
        switch model.loginPrompt {
        case .checkingCompatibility: "正在检查 ipatool 和本机环境…"
        case .checkingNetwork(let step): "正在\(step.rawValue)…"
        case .waitingForPassword: "正在等待 ipatool 读取密码…"
        case .verifyingCode: "正在验证双重认证码…"
        case .readingSession: "正在读取本机登录会话…"
        default: "正在验证 Apple 账号…"
        }
    }

    private var progressHint: String {
        switch model.loginPrompt {
        case .checkingCompatibility, .checkingNetwork: "检查期间不会提交账号和密码。"
        case .readingSession: "如系统提示，请允许 ipatool 访问钥匙串。"
        default: "首次登录可能需要几分钟，请保持此窗口打开。"
        }
    }

    // 仅在用户编辑时结束旧会话，提交后主动清空密码不触发取消。
    private func credentialBinding(_ field: Binding<String>) -> Binding<String> {
        Binding(get: { field.wrappedValue }, set: { value in
            guard value != field.wrappedValue else { return }
            model.cancelPendingCodeRequest()
            field.wrappedValue = value
        })
    }

    private func signIn() {
        model.beginLogin(email: email, password: password)
        password = ""
    }
}
