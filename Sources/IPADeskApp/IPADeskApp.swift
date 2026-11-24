import SwiftUI

@main
struct IPADeskApp: App {
    @StateObject private var model = IPADeskModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .frame(minWidth: 1000, minHeight: 660)
                .task { await model.bootstrap() }
        }
        .defaultSize(width: 1160, height: 780)
        .windowToolbarStyle(.unifiedCompact)
    }
}

private struct RootView: View {
    @EnvironmentObject private var model: IPADeskModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if !model.isBootstrapped {
                ProgressView("正在检查本机状态…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if !model.isAuthenticated {
                AccountLoginView()
            } else {
                WorkspaceView()
            }
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active { model.appDidBecomeActive() }
        }
    }
}
