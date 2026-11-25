import SwiftUI

struct SetupGuideView: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Button { model.backToDetail() } label: {
                        Label("返回详情", systemImage: "chevron.left")
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button {
                        Task { await model.refreshEnvironment() }
                    } label: {
                        Label("刷新状态", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }

                VStack(alignment: .leading, spacing: 7) {
                    Text("首次配置砸壳环境").font(.title2.weight(.semibold))
                    Text("Enrollment 和解密模型只保存在此 Mac 用户目录中。")
                        .foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 14) {
                    SectionHeading(title: "环境检查", symbol: "checkmark.shield")
                    SetupStatusRow(
                        title: "App Store 下载会话",
                        detail: model.accountEmail ?? "需要用与 Mac App Store 相同的 Apple Account 登录",
                        state: model.isAuthenticated ? SetupRowState(kind: .ready) : SetupRowState(kind: .attention)
                    )
                    SetupStatusRow(
                        title: "Enrollment helper",
                        detail: model.helperDescription,
                        state: model.helperStatusPresentation
                    )
                    if model.hasEnrollmentSnapshot {
                        SetupStatusRow(
                            title: "本机 enrollment 快照",
                            detail: "已找到此前导出的快照；可在下载目标 IPA 后重新验证模型",
                            state: SetupRowState(kind: .ready)
                        )
                    }
                    SetupStatusRow(
                        title: "本地解密模型",
                        detail: model.modelDescription,
                        state: model.modelStatusPresentation
                    )
                }

                if let issue = model.storeDownloadIssue {
                    InlineNotice(text: issue, style: .warning)
                }

                if !model.canContinueSetup && (model.helperState == .notRegistered || model.helperState == .requiresApproval) {
                    HStack(spacing: 10) {
                        Button {
                            Task { await model.requestEnrollmentHelperApproval() }
                        } label: {
                            Label("批准 enrollment helper", systemImage: "lock.shield")
                        }
                        .buttonStyle(.borderedProminent)

                        if model.helperState == .requiresApproval {
                            Button("打开系统设置") { model.openHelperApprovalSettings() }
                                .buttonStyle(.bordered)
                        }
                    }
                } else if !model.canContinueSetup && model.helperState == .unavailable {
                    InlineNotice(
                        text: "此开发构建未安装可批准的 helper。正式分发包需要 Developer ID 签名并公证。",
                        style: .warning
                    )
                }

                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "在 Mac 上准备 enrollment", symbol: "1.circle")
                    Text(model.canContinueSetup
                        ? "已发现本机模型或 enrollment 快照。继续后会先下载目标 IPA 并验证是否匹配；无需重复安装 App。"
                        : "使用与 IPA Decryption 相同的 Apple Account，在 Mac App Store 安装并打开一款可在此 Mac 运行的 iPhone 或 iPad App。系统商店需要单独登录；若目标 App 不能在 Mac 安装，可用其他兼容 App 建立 enrollment。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 10) {
                        Button { model.openNativeAppStore() } label: {
                            Label("打开 Mac App Store", systemImage: "bag")
                        }
                        .buttonStyle(.bordered)

                        if model.selectedStoreURL != nil {
                            Button { model.openSelectedStorePage() } label: {
                                Label(
                                    model.storeDownloadIssue == nil ? "查看所选 App" : "在 App Store 中获取该 App",
                                    systemImage: "arrow.up.right.square"
                                )
                            }
                            .buttonStyle(.bordered)
                        }

                        Button { model.openCompatibleAppStoreSearch() } label: {
                            Label("选择其他兼容 App", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        Task { await model.refreshEnrollment() }
                    } label: {
                        if model.isExportingEnrollment {
                            ProgressView().controlSize(.small)
                            Text("正在读取 enrollment…")
                        } else {
                            Label("已安装并打开，刷新 enrollment", systemImage: "arrow.clockwise")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isExportingEnrollment || model.helperState != .enabled)
                }

                if !model.setupMessage.isEmpty {
                    InlineNotice(
                        text: model.setupMessage,
                        style: model.enrollmentSnapshotExists ? .success : .info
                    )
                }

                Divider()
                HStack {
                    Text("此步骤只读取系统 enrollment；目标 IPA 下载、模型验证和解密会在继续后执行。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { model.continueSetup() } label: {
                        Label("继续砸壳", systemImage: "arrow.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canContinueSetup || model.isExportingEnrollment)
                }
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
