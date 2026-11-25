import AppKit
import Combine
import Foundation
import IPADeskCore
import OSLog

enum AccountState: Equatable {
    case checking
    case signedOut
    case signedIn(String)
}

enum LoginPrompt: Equatable {
    case credentials
    case waitingForPassword
    case twoFactor
    case authenticating
}

enum WorkspaceRoute: Equatable {
    case detail
    case setup
    case job
}

enum ModelAvailability: Equatable {
    case checking
    case missing
    case available(Int)
    case invalid
}

@MainActor
final class IPADeskModel: ObservableObject {
    private let searchService = AppleSearchService()
    private let ipatool = IPAToolService()
    private let unfairPlay = UnfairPlayService()
    private let enrollmentHelper = EnrollmentHelperClient()
    private let fileManager = FileManager.default

    @Published private(set) var accountState: AccountState = .checking
    @Published private(set) var isBootstrapped = false
    @Published private(set) var searchResults: [AppListing] = []
    @Published private(set) var selectedApp: AppListing?
    @Published private(set) var isSearching = false
    @Published private(set) var isLoadingDetails = false
    @Published private(set) var searchError: String?
    @Published private(set) var loginError: String?
    @Published private(set) var accountActionError: String?
    @Published private(set) var isLoggingOut = false
    @Published private(set) var environmentError: String?
    @Published private(set) var setupMessage = ""
    @Published private(set) var storeDownloadIssue: String?
    @Published private(set) var isExportingEnrollment = false
    @Published private(set) var modelAvailability: ModelAvailability = .checking
    @Published private(set) var helperState: EnrollmentHelperState = .unavailable
    @Published private(set) var enrollmentSnapshotExists = false
    @Published private(set) var route: WorkspaceRoute = .detail
    @Published private(set) var jobState = CrackJobState()
    @Published private(set) var jobFraction: Double?
    @Published private(set) var jobDetail = ""
    @Published private(set) var jobError: String?
    @Published private(set) var outputURL: URL?
    @Published private(set) var plaintextVerified: Bool?
    @Published private(set) var archiveIntegrityVerified: Bool?
    @Published private(set) var mainExecutableDecrypted: Bool?
    @Published private(set) var removedLicenseFiles = 0
    @Published private(set) var removedMetadataFields = 0
    @Published private(set) var accountDataStripped = false

    @Published var searchQuery = ""
    @Published var countryCode = "us"
    @Published var loginPrompt: LoginPrompt = .credentials
    @Published var loginTwoFactorCode = ""
    @Published var isLoggingIn = false

    private var loginSession: InteractiveCommandSession?
    private var pendingPassword = ""
    private var loginOutputBuffer = ""
    private var paths: AppPaths?
    private var jobTask: Task<Void, Never>?
    private var waitingForStoreReturn = false

    var isAuthenticated: Bool {
        if case .signedIn = accountState { return true }
        return false
    }

    var accountEmail: String? {
        if case .signedIn(let email) = accountState { return email }
        return nil
    }

    var selectedStoreURL: URL? { selectedApp?.storeURL }
    var isRunningJob: Bool { jobTask != nil && !jobState.stage.isTerminal }
    var canContinueSetup: Bool { enrollmentSnapshotExists || hasUsableModel }
    var hasStoredModel: Bool { hasUsableModel }
    var hasEnrollmentSnapshot: Bool { enrollmentSnapshotExists }
    var helperDescription: String {
        switch helperState {
        case .enabled: "已批准；只用于读取本机 enrollment"
        case .requiresApproval: "等待在系统设置中批准"
        case .notRegistered: "尚未注册"
        case .unavailable where canContinueSetup: "当前构建无法注册 helper；已发现本机模型或快照，可直接尝试砸壳"
        case .unavailable: "当前构建未包含可批准的签名 helper"
        }
    }
    var helperStatusPresentation: SetupRowState {
        switch helperState {
        case .enabled: SetupRowState(kind: .ready)
        case .requiresApproval, .notRegistered: SetupRowState(kind: .attention)
        case .unavailable: SetupRowState(kind: canContinueSetup ? .attention : .unavailable)
        }
    }
    var modelDescription: String {
        switch modelAvailability {
        case .checking: "正在检查…"
        case .missing: "尚未生成模型"
        case .available(let count): "\(count) 个本地模型；会对目标 IPA 单独验证"
        case .invalid: "模型不可用或检查失败"
        }
    }
    var modelStatusPresentation: SetupRowState {
        switch modelAvailability {
        case .checking: SetupRowState(kind: .pending)
        case .missing: SetupRowState(kind: .attention)
        case .available: SetupRowState(kind: .ready)
        case .invalid: SetupRowState(kind: .unavailable)
        }
    }

    private var hasUsableModel: Bool {
        if case .available = modelAvailability { return true }
        return false
    }

    private var enrollmentSnapshotURL: URL? {
        paths?.root.appendingPathComponent("enrollment.snapshot")
    }

    func bootstrap() async {
        guard !isBootstrapped else { return }
        defer { isBootstrapped = true }

        do {
            paths = try AppPaths()
            migrateLegacyModelData()
            helperState = enrollmentHelper.state
            if let account = await ipatool.accountInfo() {
                accountState = .signedIn(account.email)
                await refreshEnvironment()
            } else {
                accountState = .signedOut
            }
        } catch {
            accountState = .signedOut
            loginError = "无法初始化本地工作目录：\(error.localizedDescription)"
        }
    }

    func beginLogin(email: String, password: String) {
        guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            loginError = "请输入 Apple Account 和密码。"
            return
        }
        guard !isLoggingIn else { return }

        do {
            let session = try ipatool.beginLogin(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
            loginSession = session
            pendingPassword = password
            loginOutputBuffer = ""
            loginError = nil
            loginPrompt = .waitingForPassword
            isLoggingIn = true
            session.onOutput = { [weak self] output in self?.receiveLoginOutput(output) }
            session.onTermination = { [weak self] status in self?.finishLogin(status: status) }
            try session.start()
        } catch {
            isLoggingIn = false
            pendingPassword = ""
            loginError = "无法启动安全登录流程：\(error.localizedDescription)"
        }
    }

    func submitTwoFactorCode() {
        guard loginPrompt == .twoFactor, !loginTwoFactorCode.isEmpty else { return }
        do {
            try loginSession?.send(loginTwoFactorCode)
            loginTwoFactorCode = ""
            loginPrompt = .authenticating
        } catch {
            loginError = "无法提交验证码。请重试登录。"
        }
    }

    func cancelLogin() {
        loginSession?.cancel()
        loginSession = nil
        pendingPassword = ""
        loginTwoFactorCode = ""
        isLoggingIn = false
        loginPrompt = .credentials
    }

    func logout() async {
        guard !isLoggingOut else { return }
        isLoggingOut = true
        defer { isLoggingOut = false }

        do {
            try await ipatool.logout()
            accountState = .signedOut
            accountActionError = nil
            searchResults = []
            selectedApp = nil
            searchQuery = ""
            searchError = nil
            route = .detail
        } catch {
            accountActionError = "退出 Apple Account 失败：\(error.localizedDescription)"
        }
    }

    func clearAccountActionError() {
        accountActionError = nil
    }

    private func receiveLoginOutput(_ chunk: String) {
        let normalized = chunk.replacingOccurrences(of: "\r", with: "").lowercased()
        loginOutputBuffer = String((loginOutputBuffer + normalized).suffix(1024))

        if loginOutputBuffer.contains("enter password:") || loginOutputBuffer.contains("enter password") {
            let password = pendingPassword
            pendingPassword = ""
            do {
                try loginSession?.send(password)
                loginPrompt = .authenticating
            } catch {
                loginError = "无法提交密码。请重试登录。"
                cancelLogin()
            }
            loginOutputBuffer = ""
        } else if loginOutputBuffer.contains("enter 2fa code") || loginOutputBuffer.contains("enter auth code") {
            loginPrompt = .twoFactor
            loginOutputBuffer = ""
        }
    }

    private func finishLogin(status: Int32) {
        loginSession = nil
        pendingPassword = ""
        isLoggingIn = false
        loginPrompt = .credentials

        Task {
            guard status == 0, let account = await ipatool.accountInfo() else {
                accountState = .signedOut
                loginError = "登录未完成。请确认账号、密码和双重认证验证码后重试。"
                return
            }
            accountState = .signedIn(account.email)
            loginError = nil
            await search()
            await refreshEnvironment()
        }
    }

    func search() async {
        guard isAuthenticated else {
            accountState = .signedOut
            return
        }
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            searchResults = []
            searchError = nil
            return
        }

        isSearching = true
        searchError = nil
        defer { isSearching = false }
        do {
            searchResults = try await searchService.search(query, country: countryCode)
            if let selectedApp, !searchResults.contains(where: { $0.id == selectedApp.id }) {
                self.selectedApp = nil
            }
        } catch {
            searchResults = []
            searchError = "App Store 搜索失败：\(error.localizedDescription)"
        }
    }

    func clearSearch() {
        searchQuery = ""
        searchResults = []
        searchError = nil
    }

    func showSetupOrStart() {
        if hasUsableModel || enrollmentSnapshotExists {
            startCrack()
        } else {
            showSetup()
        }
    }

    func select(_ app: AppListing) async {
        selectedApp = app
        storeDownloadIssue = nil
        route = .detail
        isLoadingDetails = true
        defer { isLoadingDetails = false }
        do {
            selectedApp = try await searchService.lookup(appID: app.id, country: countryCode) ?? app
        } catch {
            selectedApp = app
        }
    }

    func showSetup() {
        route = .setup
        setupMessage = ""
        Task { await refreshEnvironment() }
    }

    func refreshEnvironment() async {
        helperState = enrollmentHelper.state
        guard let paths else {
            modelAvailability = .invalid
            environmentError = "本地应用目录不可用。"
            return
        }

        migrateLegacyModelData()
        enrollmentSnapshotExists = enrollmentSnapshotURL.map { fileManager.fileExists(atPath: $0.path) } ?? false

        let modelFiles = (try? fileManager.contentsOfDirectory(at: paths.models, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "bin" } ?? []
        guard !modelFiles.isEmpty else {
            modelAvailability = .missing
            environmentError = nil
            return
        }

        modelAvailability = .checking
        do {
            let report = try await unfairPlay.doctor(modelDirectory: paths.models)
            if report.checks.modelValid, !report.models.isEmpty {
                modelAvailability = .available(report.models.count)
                environmentError = nil
            } else {
                modelAvailability = .invalid
                environmentError = "本地模型存在，但检查未通过。请重新准备 enrollment。"
            }
        } catch {
            modelAvailability = .invalid
            environmentError = "无法检查本地模型：\(error.localizedDescription)"
        }
    }

    func requestEnrollmentHelperApproval() async {
        do {
            try enrollmentHelper.requestRegistration()
            helperState = enrollmentHelper.state
            if helperState == .requiresApproval {
                setupMessage = "请在系统设置中允许 IPA Decryption enrollment helper，然后返回此处刷新。"
                enrollmentHelper.openApprovalSettings()
            } else if helperState == .enabled {
                setupMessage = "enrollment helper 已获批准。"
            } else {
                setupMessage = "helper 尚未就绪；请将 App 放在固定位置并使用 Developer ID 签名版本。"
            }
        } catch {
            helperState = enrollmentHelper.state
            setupMessage = "无法注册 enrollment helper：\(error.localizedDescription)"
        }
    }

    func openHelperApprovalSettings() {
        enrollmentHelper.openApprovalSettings()
    }

    func refreshEnrollment() async {
        await refreshEnvironment()
        guard helperState == .enabled else {
            setupMessage = helperState == .requiresApproval
                ? "请先在系统设置中允许 helper。"
                : "请先完成 enrollment helper 批准。"
            return
        }

        isExportingEnrollment = true
        defer { isExportingEnrollment = false }
        do {
            guard let paths, let snapshotURL = enrollmentSnapshotURL else { throw PathError.unavailable }
            let data = try await enrollmentHelper.exportEnrollment()
            try fileManager.createDirectory(at: paths.root, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
            try data.write(to: snapshotURL, options: .atomic)
            try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: snapshotURL.path)
            enrollmentSnapshotExists = true
            setupMessage = "已读取本机 enrollment。继续后将下载目标 IPA、生成/验证模型并解密。"
        } catch {
            setupMessage = "尚未读取到有效 enrollment。请确认已在原生 App Store 登录，并已安装、打开一款可在此 Mac 运行的 iPhone/iPad App。"
        }
    }

    func openSelectedStorePage() {
        guard let url = selectedApp?.storeURL else { return }
        waitingForStoreReturn = true
        if var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.scheme = "macappstore"
            components.host = "itunes.apple.com"
            if let nativeURL = components.url, NSWorkspace.shared.open(nativeURL) { return }
        }
        NSWorkspace.shared.open(url)
    }

    func openCompatibleAppStoreSearch() {
        var components = URLComponents(string: "https://apps.apple.com/\(countryCode)/search")!
        components.queryItems = [URLQueryItem(name: "term", value: "iPhone iPad apps")]
        guard let webURL = components.url else { return }
        waitingForStoreReturn = true
        components.scheme = "macappstore"
        components.host = "itunes.apple.com"
        if let nativeURL = components.url, NSWorkspace.shared.open(nativeURL) {
            return
        }
        NSWorkspace.shared.open(webURL)
    }

    func openNativeAppStore() {
        let appURL = URL(fileURLWithPath: "/Applications/App Store.app")
        guard fileManager.fileExists(atPath: appURL.path) else { return }
        waitingForStoreReturn = true
        NSWorkspace.shared.open(appURL)
    }

    func appDidBecomeActive() {
        guard isAuthenticated else { return }
        Task {
            await refreshEnvironment()
            if route == .setup && waitingForStoreReturn {
                waitingForStoreReturn = false
                if helperState == .enabled {
                    await refreshEnrollment()
                } else if canContinueSetup {
                    setupMessage = "已检测到此前保存的本机模型或 enrollment 快照。无需重新安装 App，可直接继续；重新读取系统 enrollment 需要已批准的 helper。"
                } else {
                    setupMessage = "已返回 IPA Decryption。此开发构建无法读取系统 enrollment；请使用已批准 helper 的正式签名版本，或从现有模型继续。"
                }
            }
        }
    }

    private func migrateLegacyModelData() {
        guard let paths, let source = legacyModelDirectory(), source.standardizedFileURL != paths.models.standardizedFileURL else {
            return
        }
        guard let snapshotURL = enrollmentSnapshotURL else { return }
        _ = try? LegacyModelMigrator.migrate(
            from: source,
            to: paths.models,
            enrollmentSnapshot: snapshotURL,
            fileManager: fileManager
        )
    }

    private func legacyModelDirectory() -> URL? {
        let roots = [
            Bundle.main.bundleURL.deletingLastPathComponent(),
            URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true)
        ]
        var visited = Set<String>()

        for root in roots {
            var candidate = root.standardizedFileURL
            for _ in 0..<8 {
                guard visited.insert(candidate.path).inserted else { break }
                let legacy = candidate.appendingPathComponent(".tools/data/unfairplay-model", isDirectory: true)
                var isDirectory: ObjCBool = false
                if fileManager.fileExists(atPath: legacy.path, isDirectory: &isDirectory), isDirectory.boolValue {
                    return legacy
                }
                let parent = candidate.deletingLastPathComponent()
                guard parent != candidate else { break }
                candidate = parent
            }
        }
        return nil
    }

    func continueSetup() {
        guard canContinueSetup else { return }
        startCrack()
    }

    func startCrack() {
        guard let selectedApp else { return }
        guard jobTask == nil else { return }
        if !hasUsableModel && !enrollmentSnapshotExists {
            showSetup()
            return
        }

        route = .job
        jobState = CrackJobState()
        jobFraction = nil
        jobDetail = "正在准备任务…"
        jobError = nil
        storeDownloadIssue = nil
        outputURL = nil
        plaintextVerified = nil
        archiveIntegrityVerified = nil
        mainExecutableDecrypted = nil
        removedLicenseFiles = 0
        removedMetadataFields = 0
        accountDataStripped = false
        jobTask = Task {
            await runCrack(for: selectedApp)
            jobTask = nil
            if jobState.stage == .completed { await refreshEnvironment() }
        }
    }

    func cancelJob() {
        guard isRunningJob else { return }
        jobTask?.cancel()
    }

    func backToDetail() {
        if route == .job { cancelJob() }
        route = .detail
    }

    private func runCrack(for app: AppListing) async {
        do {
            try Task.checkCancellation()
            guard let paths else { throw PathError.unavailable }
            let jobDirectory = paths.jobs.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try fileManager.createDirectory(at: jobDirectory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
            // The published IPA is moved out before this workspace is removed.
            defer {
                do {
                    try fileManager.removeItem(at: jobDirectory)
                } catch {
                    Logger(subsystem: "com.ipadesk.app", category: "JobStorage")
                        .error("Could not remove job workspace: \(error.localizedDescription, privacy: .private)")
                }
            }
            let ipaURL = jobDirectory.appendingPathComponent("source.ipa")
            let isPaidApp = app.price.map { $0 > 0 } ?? false
            try advanceJob(to: .downloading, detail: isPaidApp
                ? "正在检查账号是否已获取付费 App…"
                : "正在从 App Store 下载 \(app.name)…")
            let storeCommand = CommandRunner()
            if isPaidApp {
                let acquired: Bool
                do {
                    acquired = try await ipatool.hasAcquired(appID: app.id, using: storeCommand)
                } catch {
                    try Task.checkCancellation()
                    showStoreAcquisitionGuide(
                        for: app,
                        message: "无法确认账号是否已获取付费 App「\(app.name)」。为避免意外扣费，已跳过自动下载；请在 App Store 确认并获取后重试。"
                    )
                    return
                }
                try Task.checkCancellation()
                guard acquired else {
                    showStoreAcquisitionGuide(
                        for: app,
                        message: "账号尚未获取付费 App「\(app.name)」。为避免意外扣费，已跳过自动下载；请先在 App Store 手动获取后重试。"
                    )
                    return
                }
            }
            let downloadResult: CommandResult
            do {
                downloadResult = try await ipatool.download(
                    appID: app.id,
                    output: ipaURL,
                    using: storeCommand,
                    acquireLicenseIfNeeded: AppStoreDownloadPolicy.shouldAutomaticallyAcquireLicense(price: app.price)
                ) { [weak self] output in
                    self?.consumeProgress(output)
                }
            } catch {
                try Task.checkCancellation()
                showStoreAcquisitionGuide(for: app)
                return
            }
            try Task.checkCancellation()
            guard downloadResult.succeeded, fileManager.fileExists(atPath: ipaURL.path) else {
                showStoreAcquisitionGuide(for: app)
                return
            }

            try advanceJob(to: .preparingModel, detail: "正在检查并准备 enrollment 模型…")
            let modelFiles = (try? fileManager.contentsOfDirectory(at: paths.models, includingPropertiesForKeys: nil))?
                .filter { $0.pathExtension == "bin" } ?? []

            var storedModelUsable = false
            if !modelFiles.isEmpty {
                if let report = try? await unfairPlay.verify(ipa: ipaURL, modelDirectory: paths.models), report.success {
                    storedModelUsable = true
                    plaintextVerified = report.plaintextVerified
                }
            }
            try Task.checkCancellation()

            if !storedModelUsable {
                guard enrollmentSnapshotExists, let snapshotURL = enrollmentSnapshotURL else {
                    try? advanceJob(to: .failed)
                    route = .setup
                    setupMessage = "当前模型无法处理此 IPA。完成 enrollment 引导后继续。"
                    return
                }
                guard accountStateIsSignedIn else { throw PipelineError.accountExpired }
                let setupResult = try await unfairPlay.setup(
                    enrollment: snapshotURL,
                    ipa: ipaURL,
                    modelDirectory: paths.models
                ) { [weak self] output in
                    self?.consumeProgress(output)
                }
                guard setupResult.succeeded else {
                    if UnfairPlayError.isSelectorMismatch(setupResult.output) {
                        throw PipelineError.selectorMismatch
                    }
                    throw PipelineError.modelSetupFailed
                }
            }

            try advanceJob(to: .verifying, detail: "正在验证模型与目标 IPA…")
            let verification = try await unfairPlay.verify(ipa: ipaURL, modelDirectory: paths.models)
            guard verification.success else { throw PipelineError.verificationFailed }
            plaintextVerified = verification.plaintextVerified

            try advanceJob(to: .decrypting, detail: "正在解密\(verification.encryptedImages) 个加密镜像…")
            let stagedOutput = jobDirectory.appendingPathComponent("decrypted.ipa")
            let report = jobDirectory.appendingPathComponent("report.json")
            let decryptResult = try await unfairPlay.decrypt(
                ipa: ipaURL,
                output: stagedOutput,
                report: report,
                modelDirectory: paths.models
            ) { [weak self] output in
                self?.consumeProgress(output)
            }
            guard decryptResult.succeeded, fileManager.fileExists(atPath: stagedOutput.path) else {
                throw PipelineError.decryptionFailed
            }

            jobDetail = "正在校验 IPA 与主程序…"
            let inspection = try await IPAArchiveInspector().inspect(stagedOutput)
            try Task.checkCancellation()
            guard inspection.mainExecutableDecrypted else { throw PipelineError.outputStillEncrypted }
            archiveIntegrityVerified = true
            mainExecutableDecrypted = true

            guard let reportData = try? Data(contentsOf: report),
                  let reportSummary = try? JSONDecoder().decode(DecryptionReportSummary.self, from: reportData) else {
                throw PipelineError.invalidDecryptionReport
            }
            removedLicenseFiles = reportSummary.removedLicenseFiles
            removedMetadataFields = reportSummary.removedMetadataFields
            accountDataStripped = reportSummary.accountDataStripped
            let output = try OutputName.publish(
                stagedIPA: stagedOutput,
                to: paths.downloads,
                appName: app.name,
                version: app.version ?? ""
            )
            outputURL = output
            try advanceJob(to: .completed, detail: "解密完成。")
            jobFraction = 1
        } catch is CancellationError {
            finishJob(error: nil, cancelled: true)
        } catch {
            if Task.isCancelled {
                finishJob(error: nil, cancelled: true)
            } else if case PathError.unavailable = error {
                finishJob(error: "本地目录不可用。", cancelled: false)
            } else if case PipelineError.accountExpired = error {
                accountState = .signedOut
                finishJob(error: "App Store 登录已失效，请重新登录后重试。", cancelled: false)
            } else {
                finishJob(error: error.localizedDescription, cancelled: false)
            }
        }
    }

    private var accountStateIsSignedIn: Bool {
        if case .signedIn = accountState { return true }
        return false
    }

    private func advanceJob(to stage: CrackJobStage, detail: String? = nil) throws {
        guard jobState.advance(to: stage) else { throw PipelineError.invalidStageTransition }
        jobDetail = detail ?? stage.defaultDetail
        jobFraction = stage == .completed ? 1 : nil
    }

    private func consumeProgress(_ output: String) {
        guard jobTask?.isCancelled == false else { return }
        let lines = output.split(whereSeparator: \.isNewline)
        guard let line = lines.last else { return }
        let text = String(line)
        if let completed = integerValue(after: "completed=", in: text),
           let total = integerValue(after: "total=", in: text), total > 0 {
            jobFraction = min(Double(completed) / Double(total), 0.99)
            jobDetail = "已处理 \(completed.formatted()) / \(total.formatted())"
        }
    }

    private func integerValue(after token: String, in text: String) -> Int? {
        guard let range = text.range(of: token) else { return nil }
        let suffix = text[range.upperBound...]
        let digits = suffix.prefix(while: \.isNumber)
        return Int(digits)
    }

    private func finishJob(error: String?, cancelled: Bool) {
        jobError = error
        if cancelled {
            try? advanceJob(to: .cancelled, detail: "任务已取消。")
        } else if error != nil {
            try? advanceJob(to: .failed, detail: "任务未完成。")
        }
    }

    private func showStoreAcquisitionGuide(for app: AppListing, message: String? = nil) {
        try? advanceJob(to: .failed, detail: "App Store 下载失败。")

        if let message {
            storeDownloadIssue = message
        } else if app.price == 0 {
            storeDownloadIssue = "免费 App「\(app.name)」自动获取或下载失败。请在 App Store 中获取该 App 后返回重试。"
        } else if let price = app.price, price > 0 {
            storeDownloadIssue = "「\(app.name)」是付费 App，未自动购买。请先在 App Store 手动获取该 App 后返回重试。"
        } else {
            storeDownloadIssue = "无法确认「\(app.name)」的价格，因此未自动获取 license。请在 App Store 确认价格并获取该 App 后返回重试。"
        }
        route = .setup
    }

    private enum PathError: Error { case unavailable }
    private enum PipelineError: LocalizedError {
        case modelSetupFailed
        case verificationFailed
        case decryptionFailed
        case outputStillEncrypted
        case invalidDecryptionReport
        case selectorMismatch
        case accountExpired
        case invalidStageTransition

        var errorDescription: String? {
            switch self {
            case .modelSetupFailed:
                "模型生成失败。请确认原生 App Store 使用同一账号，并已安装并打开一款兼容 App。"
            case .verificationFailed:
                "此 IPA 与当前 enrollment 模型不匹配，或无法完整验证。"
            case .decryptionFailed:
                "解密没有生成有效 IPA。"
            case .outputStillEncrypted:
                "输出 IPA 的主程序仍显示加密，已阻止交付。"
            case .invalidDecryptionReport:
                "解密报告缺失或格式无效，已阻止发布 IPA。"
            case .selectorMismatch:
                "Enrollment selector 与目标 IPA 不匹配。请使用同一 Apple Account 在 Mac App Store 安装并打开一款兼容 App，再刷新 enrollment。"
            case .accountExpired:
                "App Store 登录已失效。"
            case .invalidStageTransition:
                "任务状态异常，请重新开始。"
            }
        }
    }
}

private extension CrackJobStage {
    var defaultDetail: String {
        switch self {
        case .idle: "等待开始"
        case .downloading: "正在下载 IPA…"
        case .preparingModel: "正在准备模型…"
        case .verifying: "正在验证 IPA…"
        case .decrypting: "正在解密…"
        case .completed: "解密完成。"
        case .failed: "任务未完成。"
        case .cancelled: "任务已取消。"
        }
    }
}
