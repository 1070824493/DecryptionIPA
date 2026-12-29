import SwiftUI
import AppKit
import IPADeskCore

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

                if let report = model.networkReport {
                    networkResults(report)
                } else if model.loginPrompt == .twoFactor {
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
                        if model.loginDiagnostics != nil { copyButton }
                    }
                    .buttonStyle(.link)
                    Text("ipatool 采用直连模式。密码通过交互式 PTY 提交，不写入进程参数或日志。登录会话保存在本机钥匙串。")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let error = model.loginError, model.networkReport == nil {
                    InlineNotice(text: error, style: .warning).textSelection(.enabled)
                }
            }
            .padding(24)
            .frame(width: model.networkReport == nil ? 390 : 490)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var copyButton: some View {
        Button { model.copyLoginDiagnostics() } label: {
            Label(model.didCopyLoginDiagnostics ? "已复制" : "复制脱敏诊断",
                  systemImage: model.didCopyLoginDiagnostics ? "checkmark" : "doc.on.doc")
        }
        .help("包含系统、芯片、工具版本、连接模式和检查结果，不含账号或凭据。")
    }

    @ViewBuilder
    private func networkResults(_ report: StoreLoginNetwork.Report) -> some View {
        let failures = report.failures
        VStack(alignment: .leading, spacing: 5) {
            Text(failures.isEmpty ? "\(report.probes.count) 个接口已响应" : "\(failures.count) 个接口检查失败")
                .font(.headline)
            Text("直连检查不会提交账号或密码。VPN、TUN 和透明代理仍可能影响连接。匿名 HEAD 请求返回 401、403、404 或 405 也表示服务器已响应。")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(failures + report.probes.filter { $0.failure == nil }, id: \.address) { probe in
                    VStack(alignment: .leading, spacing: 3) {
                        Label(probe.title, systemImage: probe.failure == nil ? "checkmark.circle" : "exclamationmark.triangle")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(probe.failure == nil ? Color.primary : Color.orange)
                        if let failure = probe.failure { Text(failure).foregroundStyle(.orange) }
                        Text(probe.address).font(.system(.caption, design: .monospaced))
                        Text(probe.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Divider()
                }
                if !report.skipped.isEmpty {
                    Text("配置地址不可用，未检测\(report.skipped.joined(separator: "、"))。").foregroundStyle(.orange)
                }
                Text(model.localCheckSummary).font(.callout)
                if let warning = model.loginError { InlineNotice(text: warning, style: .warning) }
            }
            .padding(.trailing, 10)
            .textSelection(.enabled)
        }
        .frame(height: 330)
        HStack {
            copyButton.buttonStyle(.link)
            Spacer()
            Button("重新检查") { model.checkLoginNetwork() }
            Button("返回登录") { model.closeNetworkReport() }.buttonStyle(.borderedProminent)
        }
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
