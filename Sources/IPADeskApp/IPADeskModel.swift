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
    case checkingCompatibility
    case checkingNetwork(StoreLoginNetwork.Step)
    case waitingForPassword
    case confirmCodeReceipt
    case twoFactor
    case authenticating
    case verifyingCode
    case readingSession
}

enum WorkspaceRoute: Equatable {
    case detail
    case setup
    case job
    case settings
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
    private let fileManager = FileManager.default

    @Published private(set) var accountState: AccountState = .checking
    @Published private(set) var isBootstrapped = false
    @Published private(set) var searchResults: [AppListing] = []
    @Published private(set) var selectedApp: AppListing?
    @Published private(set) var isSearching = false
    @Published private(set) var isLoadingDetails = false
    @Published private(set) var searchError: String?
    @Published private(set) var loginError: String?
    @Published private(set) var networkReport: StoreLoginNetwork.Report?
    var localCheckSummary: String {
        guard let compatibility else { return "" }
        return "ipatool \(compatibility.version) · 本机检查完成\n\(compatibility.dependencies)"
    }
    @Published private(set) var loginDiagnostics: String?
    @Published private(set) var didCopyLoginDiagnostics = false
    @Published private(set) var accountActionError: String?
    @Published private(set) var settingsActionError: String?
    @Published private(set) var isLoggingOut = false
    @Published private(set) var environmentError: String?
    @Published private(set) var storeDownloadIssue: String?
    @Published private(set) var enrollmentRefreshMessage = ""
    @Published private(set) var didCopyEnrollmentCommand = false
    @Published private(set) var modelAvailability: ModelAvailability = .checking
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
    @Published private(set) var countryCode: String?
    @Published private(set) var accountRegionError: String?
    @Published private(set) var loginPrompt: LoginPrompt = .credentials {
        didSet { updateLoginTimeout() }
    }
    @Published var loginTwoFactorCode = ""
    var isLoggingIn: Bool { loginPrompt != .credentials }

    private var loginTimeout: Task<Void, Never>?
    private var compatibility: LoginCompatibility?
    private var networkStatus: String?
    private var loginTask: Task<Void, Never>?
    private var loginSession: InteractiveCommandSession?
    private var pendingPassword = ""
    private var loginOutputBuffer = ""
    private var paths: AppPaths?
    private var jobTask: Task<Void, Never>?
    private var waitingForStoreReturn = false
    private var environmentRefreshGeneration = 0
    private var accountRegionGeneration = 0
    private var accountStorefrontIdentifier: String?
    private var searchGeneration = 0

    var isAuthenticated: Bool {
        if case .signedIn = accountState { return true }
        return false
    }

    var accountEmail: String? {
        if case .signedIn(let email) = accountState { return email }
        return nil
    }

    var selectedStoreURL: URL? { selectedApp?.storeURL }
    var accountRegionName: String {
        guard let countryCode else { return "地区未识别" }
        return Locale(identifier: "zh_Hans_CN").localizedString(forRegionCode: countryCode.uppercased())
            ?? countryCode.uppercased()
    }
    var macAppStoreAccountReminder: String {
        "更换本软件账号不会自动切换 Mac App Store 账号。首次配置或重新导出 enrollment 前，请在 Mac App Store 中确认使用同一 Apple Account，并核对商店地区。若系统商店仍登录旧账号或地区不一致，可能导致下载授权失败、模型不匹配或解密失败。确认一致后，再安装并打开兼容 App，并导出 enrollment。"
    }
    var isRunningJob: Bool { jobTask != nil && !jobState.stage.isTerminal }
    var canContinueSetup: Bool { enrollmentSnapshotExists || hasUsableModel }
    var hasStoredModel: Bool { hasUsableModel }
    var hasEnrollmentSnapshot: Bool { enrollmentSnapshotExists }
    var enrollmentExportCommand: String {
        let tool = (try? ToolLocator().url(for: .unfairplay))
            ?? URL(fileURLWithPath: ".tools/bin/unfairplay", relativeTo: URL(fileURLWithPath: fileManager.currentDirectoryPath, isDirectory: true))
        guard let profile = currentAccountProfilePaths else { return "" }
        return EnrollmentExportCommand.make(tool: tool, profile: profile)
    }
    var modelDescription: String {
        switch modelAvailability {
        case .checking: "正在检查…"
        case .missing: "尚未生成模型"
        case .available(let count): "\(count) 个此账号的本地模型；会对目标 IPA 单独验证"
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

    private var currentAccountProfilePaths: AccountProfilePaths? {
        guard let paths, let accountEmail else { return nil }
        return try? paths.accountProfile(for: accountEmail, fileManager: fileManager)
    }

    func bootstrap() async {
        guard !isBootstrapped else { return }
        defer { isBootstrapped = true }

        do {
            paths = try AppPaths()
            if let account = await ipatool.accountInfo() {
                accountState = .signedIn(account.email)
                await refreshEnvironment()
            } else {
                accountState = .signedOut
            }
        } catch {
            accountState = .signedOut
            resetAccountRegion()
            loginError = "无法初始化本地工作目录：\(error.localizedDescription)"
        }
    }

    func beginLogin(email: String, password: String) {
        guard !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !password.isEmpty else {
            loginError = "请输入 Apple Account 和密码。"
            return
        }
        cancelPendingCodeRequest()
        checkLoginNetwork { [self] in
            loginPrompt = .waitingForPassword
            let session = try ipatool.beginLogin(email: email.trimmingCharacters(in: .whitespacesAndNewlines))
            loginSession = session
            pendingPassword = password
            session.onOutput = { [weak self] output in self?.receiveLoginOutput(output) }
            session.onTermination = { [weak self] status in self?.finishLogin(status: status) }
            try session.start()
        }
    }

    // 手动检查额外探测设备认证接口，登录时只检查必需的基础连接。
    func checkLoginNetwork(then startLogin: (() throws -> Void)? = nil) {
        guard !isLoggingIn else { return }
        loginError = nil
        loginDiagnostics = nil
        didCopyLoginDiagnostics = false
        compatibility = nil
        networkStatus = nil
        networkReport = nil
        loginPrompt = .checkingCompatibility
        loginTask = Task {
            do {
                let local = try await ipatool.checkCompatibility()
                try Task.checkCancellation()
                compatibility = local
                let result = try await StoreLoginNetwork.check(detailed: startLogin == nil) {
                    loginPrompt = .checkingNetwork($0)
                }
                try Task.checkCancellation()
                networkStatus = result.diagnostic
                if let startLogin {
                    try startLogin()
                } else {
                    networkReport = result
                    loginError = local.warning
                    loginPrompt = .credentials
                    recordLoginDiagnostics()
                }
                loginTask = nil
            } catch {
                guard !Task.isCancelled else { return }
                let reason = IPAToolService.safeLoginError(error)
                switch loginPrompt {
                case .checkingCompatibility: loginError = "检查本机 ipatool 失败。\(reason)"
                case .checkingNetwork: loginError = reason
                default: loginError = "启动 ipatool 失败。\(reason)"
                }
                resetLogin()
            }
        }
    }

    // 网络请求和会话查询自带超时。等待用户输入验证码时不计时。
    private func updateLoginTimeout() {
        loginTimeout?.cancel()
        loginTimeout = nil
        let seconds: Int
        let step: String
        switch loginPrompt {
        case .checkingCompatibility: (seconds, step) = (20, "检查本机环境")
        case .waitingForPassword: (seconds, step) = (30, "等待 ipatool 密码提示")
        case .authenticating: (seconds, step) = (300, "Apple 账号认证")
        case .verifyingCode: (seconds, step) = (180, "双重认证")
        default: return
        }
        loginTimeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            guard !Task.isCancelled, let self else { return }
            let hint = loginPrompt == .authenticating || loginPrompt == .verifyingCode
                ? "无法确定具体接口，可点「检查环境与网络」逐项排查。"
                : "请检查钥匙串及系统授权提示。"
            loginError = "\(step)超时（\(seconds) 秒），已停止本次登录。\(hint)"
            resetLogin()
        }
    }

    // 这里只汇总已筛选的提示，不复制终端内容、用户名、代理地址或钥匙串条目。
    private func recordLoginDiagnostics() {
        loginDiagnostics = [
            "IPA Decryption 登录诊断", LoginCompatibility.systemSummary,
            compatibility?.summary ?? "ipatool 版本未获取",
            networkStatus ?? StoreLoginNetwork.proxySummary,
            loginError
        ].compactMap { $0 }.joined(separator: "\n")
    }

    func copyLoginDiagnostics() {
        guard let loginDiagnostics else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        didCopyLoginDiagnostics = pasteboard.setString(loginDiagnostics, forType: .string)
    }

    func closeNetworkReport() {
        networkReport = nil
        loginError = nil
    }

    // ipatool 也可能在密码错误时请求验证码。只有用户确认收到后才进入输入页。
    func confirmCodeReceived() {
        guard loginPrompt == .confirmCodeReceipt, loginSession != nil else { return }
        loginPrompt = .twoFactor
    }

    func cancelPendingCodeRequest() {
        guard loginPrompt == .confirmCodeReceipt else { return }
        cancelLogin()
    }

    func submitTwoFactorCode() {
        guard loginPrompt == .twoFactor, let loginSession else { return }
        let code = loginTwoFactorCode.filter { !$0.isWhitespace }
        guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            loginError = "验证码格式错误。请输入 Apple 发送的六位数字。"
            return
        }
        do {
            try loginSession.send(code)
            loginError = nil
            loginTwoFactorCode = ""
            loginPrompt = .verifyingCode
        } catch {
            loginError = "提交验证码失败，无法写入 ipatool 登录会话。请重新登录。"
            resetLogin()
        }
    }

    func cancelLogin() {
        loginError = nil
        resetLogin()
    }

    private func resetLogin() {
        if loginError != nil { recordLoginDiagnostics() }
        loginTask?.cancel()
        loginTask = nil
        loginSession?.onOutput = nil
        loginSession?.onTermination = nil
        loginSession?.cancel()
        loginOutputBuffer = ""
        loginSession = nil
        pendingPassword = ""
        loginTwoFactorCode = ""
        loginPrompt = .credentials
    }

    func logout() async {
        guard !isLoggingOut else { return }
        isLoggingOut = true
        defer { isLoggingOut = false }

        do {
            try await ipatool.logout()
            accountState = .signedOut
            resetAccountRegion()
            accountActionError = nil
            searchResults = []
            selectedApp = nil
            searchQuery = ""
            searchError = nil
            enrollmentSnapshotExists = false
            modelAvailability = .missing
            environmentError = nil
            didCopyEnrollmentCommand = false
            route = .detail
        } catch {
            accountActionError = "退出 Apple Account 失败：\(error.localizedDescription)"
        }
    }

    func clearAccountActionError() {
        accountActionError = nil
    }

    func showSettings() {
        guard !isRunningJob else { return }
        route = .settings
    }

    func openCurrentAccountFiles() {
        guard let profile = currentAccountProfilePaths else {
            settingsActionError = "无法定位当前账号的文件目录。"
            return
        }
        guard NSWorkspace.shared.open(profile.root) else {
            settingsActionError = "无法在 Finder 中打开当前账号的文件目录。"
            return
        }
        settingsActionError = nil
    }

    func resetCurrentAccountFiles() {
        guard !isRunningJob, !isLoggingOut else {
            settingsActionError = "请等待当前操作完成后再重置账号配置。"
            return
        }
        guard let profile = currentAccountProfilePaths else {
            settingsActionError = "无法定位当前账号的文件目录。"
            return
        }

        do {
            try fileManager.removeItem(at: profile.root)
            environmentRefreshGeneration += 1
            enrollmentSnapshotExists = false
            modelAvailability = .missing
            environmentError = nil
            enrollmentRefreshMessage = "当前账号的 enrollment 和模型已清空，请重新配置。"
            didCopyEnrollmentCommand = false
            settingsActionError = nil
            route = .setup
        } catch {
            settingsActionError = "清空当前账号配置失败：\(error.localizedDescription)"
        }
    }

    func clearSettingsActionError() {
        settingsActionError = nil
    }

    private func receiveLoginOutput(_ chunk: String) {
        let normalized = chunk.replacingOccurrences(of: "\r", with: "").lowercased()
        loginOutputBuffer = String((loginOutputBuffer + normalized).suffix(1024))

        guard let request = LoginInputRequest.detect(in: loginOutputBuffer) else { return }
        loginOutputBuffer = ""
        switch request {
        case .credentialsRejected:
            loginError = LoginInputRequest.credentialsMessage
            resetLogin()
        case .unlockStorage:
            // 文件存储的解锁口令与 Apple 密码不同，绝不把 Apple 密码发给该提示。
            loginError = LoginInputRequest.unlockMessage
            resetLogin()
        case .password:
            guard loginPrompt == .waitingForPassword, let loginSession else {
                loginError = "ipatool 重复请求密码，已停止本次登录。"
                resetLogin()
                return
            }
            let password = pendingPassword
            pendingPassword = ""
            do {
                try loginSession.send(password)
                loginPrompt = .authenticating
            } catch {
                loginError = "提交密码失败，无法写入 ipatool 登录会话。请重新登录。"
                resetLogin()
            }
        case .verificationCode, .retryCode:
            loginTwoFactorCode = ""
            if loginPrompt == .verifyingCode {
                loginError = "验证未通过。请检查验证码，或返回核对账号和密码。"
                loginPrompt = .twoFactor
            } else if loginPrompt == .authenticating {
                loginPrompt = .confirmCodeReceipt
            }
        }
    }

    private func finishLogin(status: Int32) {
        if status != 0 {
            loginError = IPAToolService.loginFailure(
                output: loginOutputBuffer, status: status,
                verifyingCode: loginPrompt == .verifyingCode, waitingForPassword: loginPrompt == .waitingForPassword
            )
            resetLogin()
            return
        }

        resetLogin()
        loginPrompt = .readingSession
        loginTask = Task {
            let account: StoreAccount
            do {
                account = try await ipatool.readAccount()
                try Task.checkCancellation()
            } catch {
                guard !Task.isCancelled else { return }
                loginError = "登录后读取本机会话失败。\(IPAToolService.safeLoginError(error))"
                resetLogin()
                return
            }
            loginTask = nil
            loginPrompt = .credentials
            accountState = .signedIn(account.email)
            resetAccountRegion()
            loginError = nil
            await refreshEnvironment()
            await search()
        }
    }

    func search() async {
        guard isAuthenticated else {
            accountState = .signedOut
            return
        }
        searchGeneration += 1
        let generation = searchGeneration
        let email = accountEmail
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            isSearching = false
            searchResults = []
            searchError = nil
            return
        }

        isSearching = true
        searchError = nil
        defer { if searchGeneration == generation { isSearching = false } }
        await refreshAccountRegion()
        guard searchGeneration == generation, accountEmail == email else { return }
        guard let countryCode else {
            searchResults = []
            searchError = accountRegionError
            return
        }
        do {
            let results = try await searchService.search(query, country: countryCode)
            guard searchGeneration == generation, accountEmail == email,
                  self.countryCode == countryCode else { return }
            searchResults = results
            if let selectedApp, !searchResults.contains(where: { $0.id == selectedApp.id }) {
                self.selectedApp = nil
            }
        } catch {
            guard searchGeneration == generation, accountEmail == email,
                  self.countryCode == countryCode else { return }
            searchResults = []
            searchError = "App Store 搜索失败：\(error.localizedDescription)"
        }
    }

    func clearSearch() {
        searchGeneration += 1
        isSearching = false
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
        guard let countryCode, let email = accountEmail else { return }
        selectedApp = app
        storeDownloadIssue = nil
        route = .detail
        isLoadingDetails = true
        defer { if selectedApp?.id == app.id { isLoadingDetails = false } }
        do {
            let details = try await searchService.lookup(appID: app.id, country: countryCode)
            guard accountEmail == email, self.countryCode == countryCode,
                  selectedApp?.id == app.id else { return }
            selectedApp = details ?? app
        } catch {
            guard accountEmail == email, self.countryCode == countryCode,
                  selectedApp?.id == app.id else { return }
            selectedApp = app
        }
    }

    private func resetAccountRegion() {
        accountRegionGeneration += 1
        searchGeneration += 1
        isSearching = false
        countryCode = nil
        accountStorefrontIdentifier = nil
        accountRegionError = nil
    }

    private func refreshAccountRegion() async {
        guard let email = accountEmail else { return }
        accountRegionGeneration += 1
        let generation = accountRegionGeneration
        do {
            let identifier = try await ipatool.storefrontIdentifier(for: email)
            guard accountRegionGeneration == generation, accountEmail == email else { return }
            if accountStorefrontIdentifier == identifier, countryCode != nil { return }
            let country = try await searchService.countryCode(forStorefrontIdentifier: identifier)
            guard accountRegionGeneration == generation, accountEmail == email else { return }
            if countryCode != country {
                searchResults = []
                selectedApp = nil
                isLoadingDetails = false
            }
            accountStorefrontIdentifier = identifier
            countryCode = country
            accountRegionError = nil
        } catch {
            guard accountRegionGeneration == generation, accountEmail == email else { return }
            countryCode = nil
            accountStorefrontIdentifier = nil
            searchResults = []
            selectedApp = nil
            isLoadingDetails = false
            accountRegionError = error.localizedDescription
        }
    }

    func showSetup() {
        route = .setup
        enrollmentRefreshMessage = ""
        Task { await refreshEnvironment() }
    }

    func refreshEnvironment() async {
        environmentRefreshGeneration += 1
        let refreshGeneration = environmentRefreshGeneration
        guard let paths else {
            modelAvailability = .invalid
            environmentError = "本地应用目录不可用。"
            return
        }

        guard let accountEmail else {
            enrollmentSnapshotExists = false
            modelAvailability = .missing
            environmentError = nil
            return
        }

        await refreshAccountRegion()
        guard environmentRefreshGeneration == refreshGeneration,
              self.accountEmail == accountEmail else { return }

        let accountProfile: AccountProfilePaths
        do {
            accountProfile = try paths.accountProfile(for: accountEmail, fileManager: fileManager)
            try migrateLegacyModelData(to: accountProfile)
        } catch {
            enrollmentSnapshotExists = false
            modelAvailability = .invalid
            environmentError = "无法准备当前账号的模型目录：\(error.localizedDescription)"
            return
        }
        enrollmentSnapshotExists = fileManager.isReadableFile(atPath: accountProfile.enrollmentSnapshot.path)

        let modelFiles = (try? fileManager.contentsOfDirectory(at: accountProfile.models, includingPropertiesForKeys: nil))?
            .filter { $0.pathExtension == "bin" } ?? []
        guard !modelFiles.isEmpty else {
            modelAvailability = .missing
            environmentError = nil
            return
        }

        modelAvailability = .checking
        do {
            let report = try await unfairPlay.doctor(modelDirectory: accountProfile.models)
            guard environmentRefreshGeneration == refreshGeneration,
                  self.accountEmail == accountEmail else { return }
            if report.checks.modelValid, !report.models.isEmpty {
                modelAvailability = .available(report.models.count)
                environmentError = nil
            } else {
                modelAvailability = .invalid
                environmentError = "本地模型存在，但检查未通过。请重新准备 enrollment。"
            }
        } catch {
            guard environmentRefreshGeneration == refreshGeneration,
                  self.accountEmail == accountEmail else { return }
            modelAvailability = .invalid
            environmentError = "无法检查本地模型：\(error.localizedDescription)"
        }
    }

    func copyEnrollmentExportCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(enrollmentExportCommand, forType: .string)
        didCopyEnrollmentCommand = true
    }

    func refreshEnrollment() async {
        await refreshEnvironment()
        guard let profile = currentAccountProfilePaths,
              fileManager.isReadableFile(atPath: profile.enrollmentSnapshot.path) else {
            enrollmentRefreshMessage = "尚未找到可读取的 enrollment。请先在终端运行上方命令，再刷新状态。"
            return
        }
        enrollmentRefreshMessage = "已发现 enrollment 快照，可以继续砸壳。"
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
        guard let countryCode else {
            openNativeAppStore()
            return
        }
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
                await refreshEnrollment()
            }
        }
    }

    private func migrateLegacyModelData(to accountProfile: AccountProfilePaths) throws {
        guard let paths else { return }
        let migrationMarker = paths.root.appendingPathComponent(".account-profile-migration-v1")
        guard !fileManager.fileExists(atPath: migrationMarker.path) else { return }

        _ = try LegacyModelMigrator.migrate(
            from: paths.models,
            to: accountProfile.models,
            enrollmentSnapshot: accountProfile.enrollmentSnapshot,
            additionalSnapshots: [paths.enrollmentSnapshot],
            fileManager: fileManager
        )

        if let source = legacyModelDirectory(),
           source.standardizedFileURL != paths.models.standardizedFileURL {
            _ = try LegacyModelMigrator.migrate(
                from: source,
                to: accountProfile.models,
                enrollmentSnapshot: accountProfile.enrollmentSnapshot,
                fileManager: fileManager
            )
        }

        try Data(accountProfile.identifier.utf8).write(to: migrationMarker, options: .atomic)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: migrationMarker.path)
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
        guard countryCode != nil else {
            searchError = accountRegionError ?? "请先刷新当前账号的商店地区。"
            return
        }
        guard let selectedApp else { return }
        guard jobTask == nil else { return }
        guard let accountProfile = currentAccountProfilePaths else { return }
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
            await runCrack(for: selectedApp, accountProfile: accountProfile)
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

    private func runCrack(for app: AppListing, accountProfile: AccountProfilePaths) async {
        do {
            try Task.checkCancellation()
            guard let email = accountEmail, let expectedStorefront = accountStorefrontIdentifier else {
                throw PipelineError.accountRegionChanged
            }
            let currentStorefront = try await ipatool.storefrontIdentifier(for: email)
            guard currentStorefront == expectedStorefront else {
                throw PipelineError.accountRegionChanged
            }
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
            let modelFiles = (try? fileManager.contentsOfDirectory(at: accountProfile.models, includingPropertiesForKeys: nil))?
                .filter { $0.pathExtension == "bin" } ?? []

            var storedModelUsable = false
            if !modelFiles.isEmpty {
                if let report = try? await unfairPlay.verify(ipa: ipaURL, modelDirectory: accountProfile.models), report.success {
                    storedModelUsable = true
                    plaintextVerified = report.plaintextVerified
                }
            }
            try Task.checkCancellation()

            if !storedModelUsable {
                let snapshotURL = accountProfile.enrollmentSnapshot
                guard fileManager.isReadableFile(atPath: snapshotURL.path) else {
                    try? advanceJob(to: .failed)
                    route = .setup
                    enrollmentRefreshMessage = "当前模型无法处理此 IPA。请按上方步骤导出 enrollment，再刷新状态。"
                    return
                }
                guard accountStateIsSignedIn else { throw PipelineError.accountExpired }
                let setupResult = try await unfairPlay.setup(
                    enrollment: snapshotURL,
                    ipa: ipaURL,
                    modelDirectory: accountProfile.models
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
            let verification = try await unfairPlay.verify(ipa: ipaURL, modelDirectory: accountProfile.models)
            guard verification.success else { throw PipelineError.verificationFailed }
            plaintextVerified = verification.plaintextVerified

            try advanceJob(to: .decrypting, detail: "正在解密\(verification.encryptedImages) 个加密镜像…")
            let stagedOutput = jobDirectory.appendingPathComponent("decrypted.ipa")
            let report = jobDirectory.appendingPathComponent("report.json")
            let decryptResult = try await unfairPlay.decrypt(
                ipa: ipaURL,
                output: stagedOutput,
                report: report,
                modelDirectory: accountProfile.models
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
        case accountRegionChanged
        case invalidStageTransition

        var errorDescription: String? {
            switch self {
            case .modelSetupFailed:
                "模型生成失败。可能尚未同步切换 Mac App Store 账号，或当前 enrollment 缺少对应授权；请按页面提示核对。"
            case .verificationFailed:
                "此 IPA 与当前 enrollment 模型不匹配，或无法完整验证。请按页面提示核对本软件与 Mac App Store 的账号及商店地区。"
            case .decryptionFailed:
                "解密没有生成有效 IPA。"
            case .outputStillEncrypted:
                "输出 IPA 的主程序仍显示加密，已阻止交付。"
            case .invalidDecryptionReport:
                "解密报告缺失或格式无效，已阻止发布 IPA。"
            case .selectorMismatch:
                "Enrollment 与目标 IPA 的授权标识不匹配。请核对 Mac App Store 是否与本软件使用同一账号和商店地区，并重新准备 enrollment。"
            case .accountExpired:
                "App Store 登录已失效。"
            case .accountRegionChanged:
                "账号的商店地区已变化，请刷新后重新搜索 App。"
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
