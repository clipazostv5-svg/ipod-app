import SwiftUI
import UniformTypeIdentifiers

func clock(_ seconds: Double) -> String {
    let s = seconds.isFinite ? Int(max(0, seconds)) : 0
    return String(format: "%d:%02d", s / 60, s % 60)
}

struct RootView: View {
    @EnvironmentObject var player: Player

    var body: some View {
        TabView {
            NavigationView { SongsView() }
                .navigationViewStyle(.stack)
                .safeAreaInset(edge: .bottom) { MiniPlayer() }
                .tabItem { Label("Canciones", systemImage: "music.note") }
            NavigationView { PlaylistsView() }
                .navigationViewStyle(.stack)
                .safeAreaInset(edge: .bottom) { MiniPlayer() }
                .tabItem { Label("Listas", systemImage: "music.note.list") }
            NavigationView { AddView() }
                .navigationViewStyle(.stack)
                .safeAreaInset(edge: .bottom) { MiniPlayer() }
                .tabItem { Label("Añadir", systemImage: "plus.circle") }
        }
        .alert("Aviso", isPresented: Binding(get: { player.error != nil }, set: { if !$0 { player.error = nil } })) {
            Button("Vale", role: .cancel) {}
        } message: { Text(player.error ?? "") }
    }
}

struct Cover: View {
    let song: Song
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color.gray.opacity(0.25)
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundColor(.gray)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size > 100 ? 12 : 6))
        .task(id: song.id) { image = await Artwork.load(song) }
        .accessibilityHidden(true)
    }
}

struct SongRow: View {
    @EnvironmentObject var player: Player
    let song: Song

    var body: some View {
        HStack(spacing: 12) {
            Cover(song: song, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).lineLimit(1)
                    .foregroundColor(player.current?.id == song.id ? .yellow : .primary)
                Text(song.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
            Spacer()
            Text(clock(song.duration)).font(.caption).foregroundColor(.secondary)
        }
        .contentShape(Rectangle())
    }
}

struct SongsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var search = ""
    @State private var toDelete: Song?

    private var shown: [Song] {
        guard !search.isEmpty else { return library.songs }
        return library.songs.filter { "\($0.title) \($0.artist) \($0.album)".localizedStandardContains(search) }
    }

    var body: some View {
        let songs = shown
        List {
            if library.songs.isEmpty {
                Text("Aún no hay música. Ve a la pestaña Añadir.").foregroundColor(.secondary)
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                Button { player.play(songs, at: i) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .contextMenu {
                        ForEach(library.playlists) { list in
                            Button("Añadir a \(list.name)") { library.add(song, to: list) }
                        }
                    }
                    .swipeActions {
                        Button("Borrar") { toDelete = song }.tint(.red)
                    }
            }
        }
        .listStyle(.plain)
        .searchable(text: $search, prompt: "Buscar")
        .navigationTitle("Canciones")
        .confirmationDialog("¿Borrar del iPod?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible, presenting: toDelete) { song in
            Button("Borrar «\(song.title)»", role: .destructive) {
                player.forget(song)
                library.delete(song)
            }
        }
    }
}

struct PlaylistsView: View {
    @EnvironmentObject var library: Library
    @State private var name = ""

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Nueva lista", text: $name).onSubmit(create)
                    Button("Crear", action: create).disabled(name.isEmpty)
                }
            } footer: { Text("Para meter canciones, mantén pulsada una en Canciones.") }
            ForEach(library.playlists) { list in
                NavigationLink { PlaylistView(id: list.id) } label: {
                    HStack {
                        Text(list.name)
                        Spacer()
                        Text("\(library.songs(in: list).count)").foregroundColor(.secondary)
                    }
                }
            }
            .onDelete { offsets in
                offsets.map { library.playlists[$0] }.forEach(library.deletePlaylist)
            }
        }
        .navigationTitle("Listas")
    }

    private func create() {
        library.createPlaylist(name)
        name = ""
    }
}

struct PlaylistView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let id: UUID

    var body: some View {
        if let list = library.playlists.first(where: { $0.id == id }) {
            let songs = library.songs(in: list)
            List {
                ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                    Button { player.play(songs, at: i) } label: { SongRow(song: song) }.buttonStyle(.plain)
                }
                .onDelete { offsets in offsets.map { songs[$0] }.forEach { library.remove($0, from: list) } }
            }
            .listStyle(.plain)
            .navigationTitle(list.name)
        }
    }
}

struct AddView: View {
    @EnvironmentObject var library: Library
    @StateObject private var sync = Sync()
    @AppStorage("pcAddress") private var address = ""
    @AppStorage("pcCode") private var code = ""
    @State private var picking = false
    @State private var message = ""

    var body: some View {
        Form {
            Section {
                TextField("Dirección, p. ej. 192.168.1.10:8020", text: $address)
                    .keyboardType(.URL).autocapitalization(.none).disableAutocorrection(true)
                TextField("Código", text: $code)
                    .autocapitalization(.none).disableAutocorrection(true)
                Button(sync.running ? "Trayendo música…" : "Traer música del PC") {
                    Task { await sync.run(address: address, code: code, library: library) }
                }
                .disabled(sync.running || address.isEmpty || code.isEmpty)
                if sync.running { ProgressView(value: sync.progress) }
                if !sync.status.isEmpty { Text(sync.status).font(.footnote).foregroundColor(.secondary) }
            } header: { Text("Desde el PC por Wi-Fi") } footer: { Text("Deja la app abierta mientras se copian.") }
            Section {
                Button("Elegir archivos") { picking = true }
                if !message.isEmpty { Text(message).font(.footnote).foregroundColor(.secondary) }
            } header: { Text("Desde el iPod") }
        }
        .navigationTitle("Añadir")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task {
                let failed = await library.importFiles(urls)
                message = "\(urls.count - failed) añadidas" + (failed > 0 ? ", \(failed) con error." : ".")
            }
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var player: Player
    @State private var open = false

    var body: some View {
        if let song = player.current {
            HStack(spacing: 12) {
                Cover(song: song, size: 40)
                VStack(alignment: .leading) {
                    Text(song.title).font(.subheadline).lineLimit(1)
                    Text(song.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }
                Spacer()
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(player.isPlaying ? "Pausar" : "Reproducir")
            }
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(.ultraThinMaterial)
            .contentShape(Rectangle())
            .onTapGesture { open = true }
            .sheet(isPresented: $open) { NowPlaying().environmentObject(player).preferredColorScheme(.dark) }
        }
    }
}

struct NowPlaying: View {
    @EnvironmentObject var player: Player
    @State private var dragging: Double?

    var body: some View {
        VStack(spacing: 22) {
            Capsule().fill(Color.gray).frame(width: 40, height: 5).padding(.top, 10)
            Spacer(minLength: 0)
            if let song = player.current {
                Cover(song: song, size: 240)
                VStack(spacing: 4) {
                    Text(song.title).font(.title3.bold()).lineLimit(2).multilineTextAlignment(.center)
                    Text(song.artist).foregroundColor(.secondary).lineLimit(1)
                }
            }
            TimelineView(.periodic(from: .now, by: 0.5)) { _ in
                let position = dragging ?? player.time
                VStack(spacing: 2) {
                    Slider(value: Binding(get: { min(position, max(player.duration, 1)) }, set: { dragging = $0 }),
                           in: 0...max(player.duration, 1)) { editing in
                        if !editing, let value = dragging { player.seek(value); dragging = nil }
                    }
                    .accessibilityLabel("Posición")
                    HStack { Text(clock(position)); Spacer(); Text(clock(player.duration)) }
                        .font(.caption.monospacedDigit()).foregroundColor(.secondary)
                }
            }
            HStack(spacing: 24) {
                control("shuffle", "Aleatorio", .body, on: player.shuffle) { player.toggleShuffle() }
                control("backward.fill", "Anterior", .title) { player.previous() }
                control(player.isPlaying ? "pause.circle.fill" : "play.circle.fill", player.isPlaying ? "Pausar" : "Reproducir",
                        .system(size: 60)) { player.toggle() }
                control("forward.fill", "Siguiente", .title) { player.next() }
                control(player.repeatMode == .one ? "repeat.1" : "repeat", "Repetir", .body, on: player.repeatMode != .off) {
                    player.repeatMode = Player.Repeat(rawValue: (player.repeatMode.rawValue + 1) % 3) ?? .off
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24)
    }

    private func control(_ icon: String, _ label: String, _ font: Font, on: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(font).foregroundColor(on ? .yellow : .gray).frame(minWidth: 36, minHeight: 44)
        }
        .accessibilityLabel(label)
    }
}
