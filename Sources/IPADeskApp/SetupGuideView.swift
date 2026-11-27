import SwiftUI

struct SetupGuideView: View {
    @EnvironmentObject private var model: IPADeskModel
    @State private var confirmedMacAppReady = false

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

                VStack(alignment: .leading, spacing: 13) {
                    SectionHeading(title: "在 Mac 上准备 enrollment", symbol: "1.circle")
                    Text(model.canContinueSetup
                        ? "已发现本机模型或 enrollment 快照。继续后会先下载目标 IPA 并验证是否匹配；无需重复安装 App。"
                        : "先使用与 IPA Decryption 相同的 Apple Account，在 Mac App Store 安装并打开一款可在此 Mac 运行的 iPhone 或 iPad App。系统商店需要单独登录；若目标 App 不能在 Mac 安装，可用其他兼容 App 建立 enrollment。完成后确认下方提示，再复制命令导出 enrollment。")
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

                    if !model.canContinueSetup {
                        Toggle("我已下载并运行 IPA Decryption Mac App", isOn: $confirmedMacAppReady)
                            .toggleStyle(.checkbox)

                        HStack {
                            Text(model.enrollmentExportCommand)
                                .font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                model.copyEnrollmentExportCommand()
                            } label: {
                                Label(model.didCopyEnrollmentCommand ? "已复制" : "复制命令", systemImage: model.didCopyEnrollmentCommand ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.bordered)
                            .disabled(!confirmedMacAppReady)
                        }
                        .padding(12)
                        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 6))
                    }

                    Button {
                        Task { await model.refreshEnrollment() }
                    } label: {
                        Label("刷新 enrollment 状态", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.borderedProminent)
                }

                if !model.enrollmentRefreshMessage.isEmpty {
                    InlineNotice(
                        text: model.enrollmentRefreshMessage,
                        style: model.enrollmentSnapshotExists ? .success : .info
                    )
                }

                Divider()
                HStack {
                    Text("Enrollment 快照由终端命令写入 App 用户目录；目标 IPA 下载、模型验证和解密会在继续后执行。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button { model.continueSetup() } label: {
                        Label("继续砸壳", systemImage: "arrow.right")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canContinueSetup)
                }
            }
            .padding(28)
            .frame(maxWidth: 860, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }
}
