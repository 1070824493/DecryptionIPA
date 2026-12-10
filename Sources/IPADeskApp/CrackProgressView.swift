import AppKit
import SwiftUI

struct CrackProgressView: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Button { model.backToDetail() } label: {
                    Label("返回详情", systemImage: "chevron.left")
                }
                .buttonStyle(.plain)
                Spacer()
                if model.isRunningJob {
                    Button("取消", role: .cancel) { model.cancelJob() }
                        .buttonStyle(.bordered)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(model.jobState.stage == .completed ? "砸壳完成" : "正在砸壳")
                    .font(.title2.weight(.semibold))
                Text(model.selectedApp?.name ?? "App")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    if model.jobState.stage == .completed {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    } else if model.jobState.stage == .failed || model.jobState.stage == .cancelled {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(model.jobDetail).font(.callout.weight(.medium))
                    Spacer()
                    if let fraction = model.jobFraction {
                        Text(fraction, format: .percent.precision(.fractionLength(0)))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                if model.isRunningJob {
                    if let fraction = model.jobFraction {
                        ProgressView(value: fraction)
                    } else {
                        ProgressView()
                    }
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.38), in: RoundedRectangle(cornerRadius: 8))

            if let error = model.jobError {
                InlineNotice(text: error, style: .warning)
                InlineNotice(text: "可能的账号或地区问题：\n\(model.macAppStoreAccountReminder)", style: .info)
                Button("检查账号与 enrollment") { model.showSetup() }
                    .buttonStyle(.bordered)
            }

            if let output = model.outputURL {
                VStack(alignment: .leading, spacing: 12) {
                    SetupStatusRow(
                        title: "IPA 完整性",
                        detail: model.archiveIntegrityVerified == true ? "ZIP 展开检查通过" : "尚未验证",
                        state: SetupRowState(kind: model.archiveIntegrityVerified == true ? .ready : .attention)
                    )
                    SetupStatusRow(
                        title: "主程序加密标志",
                        detail: model.mainExecutableDecrypted == true ? "cryptid = 0" : "未通过解密标志检查",
                        state: SetupRowState(kind: model.mainExecutableDecrypted == true ? .ready : .unavailable)
                    )
                    SetupStatusRow(
                        title: "明文完整性",
                        detail: model.plaintextVerified == true ? "IPA 内嵌哈希校验通过" : "此 App 未提供完整明文哈希，无法完整验证",
                        state: SetupRowState(kind: model.plaintextVerified == true ? .ready : .attention)
                    )
                    SetupStatusRow(
                        title: "账号信息",
                        detail: model.accountDataStripped
                            ? "已移除 \(model.removedLicenseFiles) 个 license 文件和 \(model.removedMetadataFields) 个 metadata 字段"
                            : "报告未确认账号数据已清理",
                        state: SetupRowState(kind: model.accountDataStripped ? .ready : .attention)
                    )
                    HStack(spacing: 10) {
                        Button {
                            NSWorkspace.shared.activateFileViewerSelecting([output])
                        } label: {
                            Label("在 Finder 中显示", systemImage: "folder")
                        }
                        .buttonStyle(.borderedProminent)
                        Text(output.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(28)
        .frame(maxWidth: 860, alignment: .leading)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
