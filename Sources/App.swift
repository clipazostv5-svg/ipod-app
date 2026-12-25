import SwiftUI

@main
struct IpodApp: App {
    @StateObject private var library = Library()
    @StateObject private var player = Player()
    @StateObject private var trips = TripStore()
    @Environment(\.scenePhase) private var phase

    init() { Theme.setUp() }

    var body: some Scene {
        WindowGroup {
            root
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(trips)
                .preferredColorScheme(.dark)
                .foregroundColor(Theme.text)
                .task {
                    player.onListened = { [weak library] song in library?.listened(song) }
                    await library.rescan()
                }
                .onChange(of: phase) { value in
                    // Por si se han copiado canciones por cable mientras estaba cerrada.
                    if value == .active { Task { await library.rescan() } }
                }
        }
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
        if let screen = UserDefaults.standard.string(forKey: "pantalla") {
            if UserDefaults.standard.bool(forKey: "completa") { Preview(screen: screen) }
            else { Preview(screen: screen).frame(width: 320, height: 548).clipped() }
        } else { RootView() }
        #else
        RootView()
        #endif
    }
}

struct RootView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @EnvironmentObject var trips: TripStore
    @State var tab = 0
    @State private var notice: String?

    var body: some View {
        TabView(selection: Binding(get: { tab }, set: { new in
            if new == tab { TabHome.show() } else { tab = new }
        })) {
            page { MusicHome() }
                .tabItem { Label("Música", systemImage: "music.note") }.tag(0).accentColor(Theme.music)
            page { ClipsHome() }
                .tabItem { Label("Clipazos", systemImage: "chart.bar.fill") }.tag(1).accentColor(Theme.video)
            page { TripHome() }
                .tabItem { Label("Viaje", systemImage: "map") }.tag(2).accentColor(Theme.trip)
        }
        .accentColor([Theme.music, Theme.video, Theme.trip][tab])
        .onOpenURL { url in
            Task {
                if url.pathExtension.lowercased() == "json" {
                    notice = trips.open(url) ?? "Viaje guardado."
                    tab = 2
                } else {
                    let failed = await library.importFiles([url])
                    notice = failed == 0 ? "Canción añadida." : "No se ha podido añadir ese archivo."
                    tab = 0
                }
            }
        }
        .alert("Base", isPresented: Binding(get: { notice != nil || player.error != nil },
                                              set: { if !$0 { notice = nil; player.error = nil } })) {
            Button("Vale", role: .cancel) {}
        } message: { Text(notice ?? player.error ?? "") }
    }

    private func page<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(spacing: 0) {
            NavigationView { content() }.navigationViewStyle(.stack)
            MiniPlayer()
        }
        .inkBackground()
    }
}

/// Pulsar la pestaña en la que ya estás: vuelve a su inicio o, si ya estás ahí, sube arriba del todo.
enum TabHome {
    static func show() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let root = (windows.first(where: \.isKeyWindow) ?? windows.first)?.rootViewController,
              let tabs = first(UITabBarController.self, in: root),
              let nav = tabs.selectedViewController.flatMap({ first(UINavigationController.self, in: $0) }) else { return }
        if nav.viewControllers.count > 1 {
            nav.popToRootViewController(animated: true)
        } else if let scroll = nav.topViewController.flatMap({ scrollView(in: $0.view) }) {
            scroll.setContentOffset(CGPoint(x: 0, y: -scroll.adjustedContentInset.top), animated: true)
        }
    }

    private static func first<T: UIViewController>(_ type: T.Type, in controller: UIViewController) -> T? {
        if let found = controller as? T { return found }
        return controller.children.lazy.compactMap { first(type, in: $0) }.first
    }

    private static func scrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap { scrollView(in: $0) }.first
    }
}

#if DEBUG
/// Pantallas sueltas al tamaño del iPod, para sacar capturas al compilar.
struct Preview: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let screen: String
    @StateObject private var sync = Sync()

    var body: some View {
        Group {
            switch screen {
            case "rueda": WheelView().onAppear { UserDefaults.standard.set("plata", forKey: "wheelFinish") }
            case "rueda2": WheelView(openPlaying: true).onAppear { UserDefaults.standard.set("plata", forKey: "wheelFinish") }
            case "rueda3": WheelView(openPlaying: true).onAppear { UserDefaults.standard.set("grafito", forKey: "wheelFinish") }
            case "rueda4": WheelView().onAppear { UserDefaults.standard.set("grafito", forKey: "wheelFinish") }
            case "mesa": DeskPreview()
            case "totales": TotalsPreview()
            case "youtube", "tiktok": RootView(tab: 1).onAppear { UserDefaults.standard.set(screen == "tiktok" ? "tt" : "yt", forKey: "clipsNet") }
            case "sonando": NowPlaying().onAppear { UserDefaults.standard.set(false, forKey: "showLyrics") }
            case "letra": NowPlaying().onAppear { UserDefaults.standard.set(true, forKey: "showLyrics") }
            case "carpeta": NavigationView { SongList(title: "Makina", songs: nil, folder: .makina) }.navigationViewStyle(.stack)
            case "videos": RootView(tab: 1).onAppear { UserDefaults.standard.set("all", forKey: "clipsNet") }
            case "traer": NavigationView { SongList(title: sync.status, songs: nil) }.navigationViewStyle(.stack)
            case "viaje": RootView(tab: 2)
            case "canal": ChannelPreview()
            case "hoy": TodayPreview()
            default: RootView()
            }
        }
        .task {
            await library.rescan()
            for _ in 0..<20 where library.songs.isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
            if screen == "traer" { await sync.run(library: library); return }
            if !["videos", "viaje", "canal", "hoy", "mesa", "youtube", "tiktok"].contains(screen), !library.songs.isEmpty { player.play(library.songs, at: 0) }
        }
    }
}
#endif
