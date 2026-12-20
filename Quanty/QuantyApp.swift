import SwiftUI

@main
struct QuantyApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var connector = MobileConnectorService()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .environmentObject(connector)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
                .onOpenURL { url in
                    Task { await appState.handleIncomingURL(url, connector: connector) }
                }
                .task {
                    await appState.bootstrap(connector: connector)
                }
        }
    }
}
