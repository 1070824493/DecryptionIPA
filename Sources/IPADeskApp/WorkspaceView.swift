import AppKit
import SwiftUI
import IPADeskCore

struct WorkspaceView: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        NavigationSplitView {
            SearchSidebar()
                .id(model.jobState.stage.isTerminal)
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 360)
        } detail: {
            Group {
                switch model.route {
                case .detail: AppDetailView()
                case .setup: SetupGuideView()
                case .job:
                    // Keep the result's height from expanding the shared split layout.
                    ScrollView { CrackProgressView() }
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Menu {
                        if let email = model.accountEmail {
                            Text(email)
                            Divider()
                        }
                        Button(role: .destructive) {
                            Task { await model.logout() }
                        } label: {
                            Label("退出 Apple Account", systemImage: "rectangle.portrait.and.arrow.right")
                        }
                        .disabled(model.isLoggingOut || model.isRunningJob)
                    } label: {
                        HStack(spacing: 8) {
                            Circle().fill(.green).frame(width: 7, height: 7)
                            Text(model.accountEmail ?? "App Store 已登录")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.down")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .help("Apple Account")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        model.showSettings()
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .help("设置")
                    .accessibilityLabel("设置")
                    .disabled(model.isRunningJob)
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .alert("无法退出 Apple Account", isPresented: Binding(
            get: { model.accountActionError != nil },
            set: { if !$0 { model.clearAccountActionError() } }
        )) {
            Button("好", role: .cancel) { model.clearAccountActionError() }
        } message: {
            Text(model.accountActionError ?? "")
        }
    }
}

private struct SearchSidebar: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        VStack(spacing: 0) {
            SearchSidebarHeader()

            List {
                if model.isSearching && model.searchResults.isEmpty {
                    ProgressView("正在搜索…")
                        .frame(maxWidth: .infinity, alignment: .center)
                        .listRowSeparator(.hidden)
                } else if let error = model.searchError {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("搜索失败").font(.headline)
                            Text(error).font(.callout).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "wifi.exclamationmark").foregroundStyle(.secondary)
                    }
                    .listRowSeparator(.hidden)
                } else if model.searchResults.isEmpty {
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("搜索 App Store").font(.headline)
                            Text("输入 App 名称或关键词。")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    }
                    .listRowSeparator(.hidden)
                } else {
                    Section("搜索结果 · \(model.searchResults.count)") {
                        ForEach(model.searchResults) { app in
                            Button {
                                Task { await model.select(app) }
                            } label: {
                                SearchResultRow(app: app, selected: model.selectedApp?.id == app.id)
                            }
                            .buttonStyle(.plain)
                            .listRowInsets(EdgeInsets(top: 4, leading: 8, bottom: 4, trailing: 8))
                            .listRowBackground(
                                model.selectedApp?.id == app.id
                                    ? Color.accentColor.opacity(0.13)
                                    : Color.clear
                            )
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            SearchSidebarAccountFooter()
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct SearchSidebarHeader: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    AppBrandIcon(size: 30)
                    Text("IPA Decryption").font(.headline)
                    Spacer()
                    StorefrontMenu()
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.tertiary)
                    TextField("搜索 App Store", text: $model.searchQuery)
                        .textFieldStyle(.plain)
                        .onSubmit { Task { await model.search() } }
                    if !model.searchQuery.isEmpty {
                        Button {
                            model.clearSearch()
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("清除搜索")
                    }
                    Button {
                        Task { await model.search() }
                    } label: {
                        Image(systemName: "arrow.right")
                    }
                    .buttonStyle(.plain)
                    .disabled(model.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.isSearching)
                    .help("搜索")
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 7))
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 12)
            Divider()
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

private struct SearchSidebarAccountFooter: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 8) {
                Circle().fill(model.isAuthenticated ? .green : .orange).frame(width: 7, height: 7)
                Text("Apple Account 已连接")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    Task { await model.refreshEnvironment() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.plain)
                .help("刷新环境状态")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
    }
}

struct AppBrandIcon: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct StorefrontMenu: View {
    @EnvironmentObject private var model: IPADeskModel
    private let storefronts = [("US", "us"), ("中国", "cn"), ("日本", "jp"), ("英国", "gb")]

    var body: some View {
        Menu {
            ForEach(storefronts, id: \.1) { storefront in
                Button {
                    model.countryCode = storefront.1
                    if !model.searchQuery.isEmpty { Task { await model.search() } }
                } label: {
                    if model.countryCode == storefront.1 {
                        Label(storefront.0, systemImage: "checkmark")
                    } else {
                        Text(storefront.0)
                    }
                }
            }
        } label: {
            Text(model.countryCode.uppercased())
                .font(.caption.weight(.medium).monospaced())
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 5))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("App Store 地区")
    }
}

private struct SearchResultRow: View {
    let app: AppListing
    let selected: Bool

    var body: some View {
        HStack(spacing: 10) {
            AppArtwork(url: app.artworkURL, size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(app.name).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Text(metadata(for: app))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if selected {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }

    private func metadata(for app: AppListing) -> String {
        let price = app.formattedPrice ?? (app.price == 0 ? "免费" : "价格未知")
        return [app.developer, app.version.map { "v\($0)" }, price]
            .compactMap { $0 }
            .joined(separator: " · ")
    }
}

private struct AppDetailView: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        if let app = model.selectedApp {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack(alignment: .top, spacing: 18) {
                        AppArtwork(url: app.artworkURL, size: 76)
                        VStack(alignment: .leading, spacing: 7) {
                            Text(app.name)
                                .font(.title2.weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Text(app.developer).foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                MetadataText("版本 \(app.version ?? "—")")
                                MetadataText(app.formattedPrice ?? (app.price == 0 ? "免费" : "App Store"))
                                if let minimumOS = app.minimumOSVersion { MetadataText("iOS \(minimumOS)+") }
                                if let fileSize = app.formattedFileSize { MetadataText("包体积 \(fileSize)") }
                            }
                        }
                        Spacer(minLength: 12)
                    }

                    HStack(spacing: 10) {
                        Button {
                            model.showSetupOrStart()
                        } label: {
                            Label(model.hasStoredModel ? "开始砸壳" : "配置并砸壳", systemImage: "shippingbox")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        if app.storeURL != nil {
                            Button {
                                model.openSelectedStorePage()
                            } label: {
                                Label("App Store", systemImage: "arrow.up.right.square")
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeading(title: "本机环境", symbol: "checkmark.shield")
                        EnvironmentSummary()
                    }

                    if model.isLoadingDetails {
                        ProgressView("正在获取 App 详情…").padding(.top, 8)
                    } else if let description = app.summary, !description.isEmpty {
                        VStack(alignment: .leading, spacing: 9) {
                            SectionHeading(title: "简介", symbol: "text.alignleft")
                            Text(description)
                                .font(.body)
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let bundleID = app.bundleIdentifier {
                        HStack(spacing: 8) {
                            Text("Bundle ID").foregroundStyle(.secondary)
                            Text(bundleID).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        }
                    }
                }
                .padding(28)
                .frame(maxWidth: 820, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .overlay(alignment: .top) {
                if let error = model.environmentError {
                    InlineNotice(text: error, style: .warning).padding(.horizontal, 24).padding(.top, 12)
                }
            }
        } else {
            ContentMessage(symbol: "app.dashed", title: "选择一个 App", detail: "从左侧列表选择 App Store 搜索结果查看详情。")
        }
    }
}

struct AppArtwork: View {
    let url: URL?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url) { phase in
            if let image = phase.image {
                image.resizable().scaledToFill()
            } else if phase.error != nil {
                fallback
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.2).fill(.quaternary)
                    ProgressView().controlSize(.small)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.2))
        .overlay {
            RoundedRectangle(cornerRadius: size * 0.2).strokeBorder(.primary.opacity(0.07), lineWidth: 1)
        }
    }

    private var fallback: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.2).fill(.quaternary)
            Image(systemName: "app.fill")
                .font(.system(size: size * 0.35))
                .foregroundStyle(.tertiary)
        }
    }
}

struct SectionHeading: View {
    let title: String
    let symbol: String
    var body: some View { Label(title, systemImage: symbol).font(.headline) }
}

struct MetadataText: View {
    let value: String
    init(_ value: String) { self.value = value }
    var body: some View {
        Text(value)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
    }
}

private struct EnvironmentSummary: View {
    @EnvironmentObject private var model: IPADeskModel

    var body: some View {
        HStack(spacing: 14) {
            Label(model.modelDescription, systemImage: model.hasStoredModel ? "checkmark.circle.fill" : "circle.dashed")
                .foregroundStyle(model.hasStoredModel ? .green : .secondary)
        }
        .font(.caption)
        .lineLimit(1)
    }
}

struct ContentMessage: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 25)).foregroundStyle(.tertiary).padding(.bottom, 3)
            Text(title).font(.headline)
            Text(detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 300)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(24)
    }
}

struct InlineNotice: View {
    enum Style { case info, success, warning }
    let text: String
    let style: Style

    private var color: Color {
        switch style {
        case .info: .blue
        case .success: .green
        case .warning: .orange
        }
    }

    private var symbol: String {
        switch style {
        case .info: "info.circle"
        case .success: "checkmark.circle"
        case .warning: "exclamationmark.triangle"
        }
    }

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.callout)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(11)
            .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
    }
}

struct SetupRowState {
    enum Kind { case ready, attention, pending, unavailable }
    let kind: Kind

    var symbol: String {
        switch kind {
        case .ready: "checkmark.circle.fill"
        case .attention: "exclamationmark.circle.fill"
        case .pending: "circle.dashed"
        case .unavailable: "xmark.circle.fill"
        }
    }
    var color: Color {
        switch kind {
        case .ready: .green
        case .attention: .orange
        case .pending: .secondary
        case .unavailable: .red
        }
    }
}

struct SetupStatusRow: View {
    let title: String
    let detail: String
    let state: SetupRowState

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: state.symbol).foregroundStyle(state.color).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
