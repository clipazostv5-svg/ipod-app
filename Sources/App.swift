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
            Preview(screen: screen).frame(width: 320, height: 548).clipped()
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
        TabView(selection: $tab) {
            page { MusicHome() }
                .tabItem { Label("Música", systemImage: "music.note") }.tag(0).accentColor(Theme.music)
            page { ClipsHome() }
                .tabItem { Label("Vídeos", systemImage: "play.rectangle.on.rectangle") }.tag(1).accentColor(Theme.video)
            page { TripHome() }
                .tabItem { Label("Viaje", systemImage: "map") }.tag(2).accentColor(Theme.trip)
        }
        .accentColor([Theme.music, Theme.video, Theme.trip][tab])
        .onOpenURL { url in
            Task {
                if url.pathExtension.lowercased() == "json" {
                    notice = trips.open(url) ?? "Viaje guardado en el iPod."
                    tab = 2
                } else {
                    let failed = await library.importFiles([url])
                    notice = failed == 0 ? "Canción añadida." : "No se ha podido añadir ese archivo."
                    tab = 0
                }
            }
        }
        .alert("Mi iPod", isPresented: Binding(get: { notice != nil || player.error != nil },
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

#if DEBUG
/// Pantallas sueltas al tamaño del iPod, para sacar capturas al compilar.
struct Preview: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let screen: String
    @StateObject private var sync = Sync()
    @State private var clips: [Clip] = []

    var body: some View {
        Group {
            switch screen {
            case "rueda": WheelView()
            case "sonando": NowPlaying().onAppear { UserDefaults.standard.set(false, forKey: "showLyrics") }
            case "letra": NowPlaying().onAppear { UserDefaults.standard.set(true, forKey: "showLyrics") }
            case "carpeta": NavigationView { SongList(title: "Makina", songs: nil, folder: .makina) }.navigationViewStyle(.stack)
            case "videos": RootView(tab: 1)
            case "revisar": Reviewer(kind: .review, clips: clips, index: 0).id(clips.count)
            case "traer": NavigationView { SongList(title: sync.status, songs: nil) }.navigationViewStyle(.stack)
            case "viaje": RootView(tab: 2)
            default: RootView()
            }
        }
        .task {
            await library.rescan()
            for _ in 0..<20 where library.songs.isEmpty { try? await Task.sleep(nanoseconds: 200_000_000) }
            if screen == "revisar" { clips = (try? await PC.get("/clipazos/revisar")) ?? []; return }
            if screen == "traer" { await sync.run(library: library); return }
            if screen != "videos" && screen != "viaje", !library.songs.isEmpty { player.play(library.songs, at: 0) }
        }
    }
}
#endif
