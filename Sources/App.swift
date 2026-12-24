import SwiftUI

@main
struct IpodApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .preferredColorScheme(.dark)
                .accentColor(.yellow)
                .task { await library.rescan() }
                .onChange(of: phase) { value in
                    // Por si se han copiado canciones por cable mientras estaba cerrada.
                    if value == .active { Task { await library.rescan() } }
                }
        }
    }
}
