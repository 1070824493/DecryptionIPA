import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: IPADeskModel
    @State private var isConfirmingReset = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    Button { model.backToDetail() } label: {
                        Label("返回", systemImage: "chevron.left")
                    }
                    .buttonStyle(.plain)
                    Spacer()
                }

                Text("设置")
                    .font(.title2.weight(.semibold))

                VStack(alignment: .leading, spacing: 14) {
                    SectionHeading(title: "Apple Account", symbol: "person.crop.circle")
                    LabeledContent("当前账号", value: model.accountEmail ?? "")
                    LabeledContent("商店地区", value: model.accountRegionName)
                }

                Divider()

                VStack(alignment: .leading, spacing: 14) {
                    SectionHeading(title: "Enrollment 与模型", symbol: "externaldrive")
                    Text("当前账号的 enrollment 快照和解密模型保存在专属目录中。")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    Button {
                        model.openCurrentAccountFiles()
                    } label: {
                        Label("打开当前账号文件目录", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)

                    Button(role: .destructive) {
                        isConfirmingReset = true
                    } label: {
                        Label("清空当前账号 enrollment 和模型", systemImage: "trash")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.isRunningJob || model.isLoggingOut)
                }
            }
            .padding(28)
            .frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .confirmationDialog(
            "清空当前账号配置？",
            isPresented: $isConfirmingReset,
            titleVisibility: .visible
        ) {
            Button("清空 enrollment 和模型", role: .destructive) {
                model.resetCurrentAccountFiles()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将删除 \(model.accountEmail ?? "当前账号") 的 enrollment 快照和模型文件。App Store 登录会保留，之后需要重新导出 enrollment。")
        }
        .alert("设置操作失败", isPresented: Binding(
            get: { model.settingsActionError != nil },
            set: { if !$0 { model.clearSettingsActionError() } }
        )) {
            Button("好", role: .cancel) { model.clearSettingsActionError() }
        } message: {
            Text(model.settingsActionError ?? "")
        }
    }
}
