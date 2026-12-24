import SwiftUI
import UniformTypeIdentifiers

struct Cover: View {
    let song: Song
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Theme.surface
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundColor(Theme.soft)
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
        HStack(spacing: 10) {
            Cover(song: song, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title).font(.callout).lineLimit(1).foregroundColor(player.current?.id == song.id ? Theme.music : Theme.text)
                Text(song.artist).font(.footnote).foregroundColor(Theme.soft).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(clock(song.duration)).font(.footnote.monospacedDigit()).foregroundColor(Theme.soft)
        }
        .contentShape(Rectangle())
    }
}

struct MusicHome: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @State private var wheel = false
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if library.songs.isEmpty {
                    NavigationLink { AddView() } label: {
                        Label("Trae tu primera música", systemImage: "arrow.down.circle.fill").foregroundColor(Theme.music).card()
                    }
                } else {
                    Button { player.play(library.songs.shuffled(), at: 0) } label: {
                        Label("Mezclar todo", systemImage: "shuffle").font(.headline).foregroundColor(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 48).background(Theme.music).cornerRadius(12)
                    }
                }
                LazyVGrid(columns: columns, spacing: 10) {
                    ForEach(SmartList.allCases) { list in
                        let songs = library.songs(in: list)
                        NavigationLink { SongList(title: list.title, songs: songs) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Image(systemName: list.icon).foregroundColor(Theme.music)
                                Text(list.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                                Text("\(songs.count)").font(.footnote).foregroundColor(Theme.soft)
                            }
                            .card()
                        }
                    }
                }
                row("Canciones", "music.note", "\(library.songs.count)") { SongList(title: "Canciones", songs: nil) }
                row("Artistas", "person.2", "\(library.artists.count)") { ArtistsView() }
                row("Mis listas", "music.note.list", "\(library.playlists.count)") { PlaylistsView() }
                row("Añadir música", "plus.circle", "") { AddView() }
            }
            .padding(12)
        }
        .buttonStyle(.plain)
        .inkBackground()
        .navigationTitle("Música").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button { wheel = true } label: { Image(systemName: "dial.min") }
                .accessibilityLabel("Modo rueda").disabled(library.songs.isEmpty)
        }
        .fullScreenCover(isPresented: $wheel) {
            WheelView().environmentObject(library).environmentObject(player).preferredColorScheme(.dark).foregroundColor(Theme.text)
        }
    }

    private func row<V: View>(_ title: String, _ icon: String, _ detail: String, @ViewBuilder _ to: @escaping () -> V) -> some View {
        NavigationLink { to() } label: {
            HStack {
                Image(systemName: icon).foregroundColor(Theme.music).frame(width: 26)
                Text(title)
                Spacer()
                Text(detail).foregroundColor(Theme.soft)
                Image(systemName: "chevron.right").font(.footnote).foregroundColor(Theme.soft)
            }
            .card()
        }
    }
}

struct SongList: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let title: String
    let songs: [Song]?      // nil = toda la biblioteca, siempre al día
    @State private var search = ""
    @State private var toDelete: Song?

    private var shown: [Song] {
        let alive = Set(library.songs.map(\.id))
        let all = songs?.filter { alive.contains($0.id) } ?? library.songs
        return search.isEmpty ? all : all.filter { "\($0.title) \($0.artist) \($0.album)".localizedStandardContains(search) }
    }

    var body: some View {
        let list = shown
        List {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, song in
                Button { player.play(list, at: i) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .listRowBackground(Theme.ink)
                    .contextMenu {
                        Button { player.playNext(song) } label: { Label("Poner a continuación", systemImage: "text.insert") }
                        Button { player.enqueue(song) } label: { Label("Añadir a la cola", systemImage: "text.append") }
                        ForEach(library.playlists) { p in
                            Button { library.add(song, to: p) } label: { Label("Añadir a \(p.name)", systemImage: "music.note.list") }
                        }
                    }
                    .swipeActions(edge: .leading) { Button("Siguiente") { player.playNext(song) }.tint(Theme.music) }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) { Button("Borrar") { toDelete = song }.tint(.red) }
            }
        }
        .listStyle(.plain)
        .overlay { if list.isEmpty { Empty(icon: "music.note", text: search.isEmpty ? "Aquí no hay nada todavía." : "Sin resultados.") } }
        .searchable(text: $search, prompt: "Buscar")
        .inkBackground()
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("¿Borrar del iPod?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible, presenting: toDelete) { song in
            Button("Borrar «\(song.title)»", role: .destructive) {
                player.forget(song)
                library.delete(song)
            }
        }
    }
}

struct ArtistsView: View {
    @EnvironmentObject var library: Library

    var body: some View {
        List(library.artists, id: \.name) { artist in
            NavigationLink { SongList(title: artist.name, songs: artist.songs) } label: {
                HStack {
                    Text(artist.name).lineLimit(1)
                    Spacer()
                    Text("\(artist.songs.count)").foregroundColor(Theme.soft)
                }
            }
            .listRowBackground(Theme.ink)
        }
        .listStyle(.plain).inkBackground()
        .navigationTitle("Artistas").navigationBarTitleDisplayMode(.inline)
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
                .listRowBackground(Theme.surface)
            } footer: { Text("Para llenarla, mantén pulsada una canción.") }
            ForEach(library.playlists) { list in
                NavigationLink { PlaylistView(id: list.id) } label: {
                    HStack {
                        Text(list.name)
                        Spacer()
                        Text("\(library.songs(in: list).count)").foregroundColor(Theme.soft)
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .onDelete { offsets in offsets.map { library.playlists[$0] }.forEach(library.deletePlaylist) }
        }
        .inkBackground()
        .navigationTitle("Mis listas").navigationBarTitleDisplayMode(.inline)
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
                    Button { player.play(songs, at: i) } label: { SongRow(song: song) }.buttonStyle(.plain).listRowBackground(Theme.ink)
                }
                .onDelete { offsets in offsets.map { songs[$0] }.forEach { library.remove($0, from: list) } }
            }
            .listStyle(.plain)
            .overlay { if songs.isEmpty { Empty(icon: "music.note.list", text: "Mantén pulsada una canción para añadirla aquí.") } }
            .inkBackground()
            .navigationTitle(list.name).navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct PCFields: View {
    @AppStorage("pcAddress") private var address = ""
    @AppStorage("pcCode") private var code = ""
    @State private var newAddress = ""
    @State private var newCode = ""

    var body: some View {
        Group {
            TextField("Dirección, p. ej. 192.168.1.10", text: $newAddress).keyboardType(.numbersAndPunctuation)
            TextField("Código", text: $newCode)
            if newAddress != address || newCode != code {
                Button("Guardar conexión") {
                    address = newAddress
                    code = newCode
                }
                .disabled(newAddress.isEmpty || newCode.isEmpty)
            }
        }
        .autocapitalization(.none).disableAutocorrection(true)
        .onAppear {
            if newAddress.isEmpty { newAddress = address }
            if newCode.isEmpty { newCode = code }
        }
    }
}

struct AddView: View {
    @EnvironmentObject var library: Library
    @StateObject private var sync = Sync()
    @State private var picking = false
    @State private var message = ""

    var body: some View {
        Form {
            Section {
                PCFields()
                Button(sync.running ? "Trayendo música…" : "Traer música del PC") {
                    Task {
                        UIApplication.shared.isIdleTimerDisabled = true
                        await sync.run(library: library)
                        UIApplication.shared.isIdleTimerDisabled = false
                    }
                }
                .disabled(sync.running)
                if sync.running { ProgressView(value: sync.progress) }
                if !sync.status.isEmpty { Text(sync.status).font(.footnote).foregroundColor(Theme.soft) }
            } header: { Text("Desde el PC por Wi-Fi") } footer: { Text("Deja la app abierta mientras se copian.") }
            .listRowBackground(Theme.surface)
            Section {
                Button("Elegir archivos") { picking = true }
                if !message.isEmpty { Text(message).font(.footnote).foregroundColor(Theme.soft) }
            } header: { Text("Desde el iPod") } footer: { Text("También puedes usar Compartir en otra app y elegir Mi iPod.") }
            .listRowBackground(Theme.surface)
        }
        .inkBackground()
        .navigationTitle("Añadir música").navigationBarTitleDisplayMode(.inline)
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
            HStack(spacing: 10) {
                Cover(song: song, size: 38)
                VStack(alignment: .leading) {
                    Text(song.title).font(.subheadline).lineLimit(1)
                    Text(song.artist).font(.caption).foregroundColor(Theme.soft).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title2).frame(width: 44, height: 44)
                }
                .accessibilityLabel(player.isPlaying ? "Pausar" : "Reproducir")
                Button { player.next() } label: { Image(systemName: "forward.fill").frame(width: 40, height: 44) }
                    .accessibilityLabel("Siguiente")
            }
            .foregroundColor(Theme.text)
            .padding(.horizontal, 12).padding(.vertical, 5)
            .background(Theme.surface)
            .contentShape(Rectangle())
            .onTapGesture { open = true }
            .sheet(isPresented: $open) { NowPlaying().environmentObject(player).preferredColorScheme(.dark).foregroundColor(Theme.text) }
        }
    }
}

struct Scrubber: View {
    @EnvironmentObject var player: Player
    @State private var dragging: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let total = max(player.duration, 1)
            let position = min(dragging ?? player.time, total)
            VStack(spacing: 0) {
                Slider(value: Binding(get: { position }, set: { dragging = $0 }), in: 0...total) { editing in
                    if !editing, let value = dragging { player.seek(value); dragging = nil }
                }
                .accentColor(Theme.music)
                .accessibilityLabel("Posición").accessibilityValue(clock(position))
                HStack { Text(clock(position)); Spacer(); Text("-" + clock(total - position)) }
                    .font(.caption.monospacedDigit()).foregroundColor(Theme.soft)
            }
        }
    }
}

struct NowPlaying: View {
    @EnvironmentObject var player: Player
    @State private var showQueue = false

    var body: some View {
        VStack(spacing: 14) {
            Capsule().fill(Theme.soft.opacity(0.5)).frame(width: 40, height: 5).padding(.top, 8)
            if showQueue { QueueView() } else if let song = player.current {
                Spacer(minLength: 0)
                Cover(song: song, size: 220)
                VStack(spacing: 4) {
                    Text(song.title).font(.title3.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                    Text(song.artist).foregroundColor(Theme.soft).lineLimit(1)
                }
                Spacer(minLength: 0)
            } else { Empty(icon: "music.note", text: "No suena nada.") }
            Scrubber()
            HStack(spacing: 20) {
                control("backward.fill", "Anterior", .title) { player.previous() }
                control(player.isPlaying ? "pause.circle.fill" : "play.circle.fill", player.isPlaying ? "Pausar" : "Reproducir",
                        .system(size: 58)) { player.toggle() }
                control("forward.fill", "Siguiente", .title) { player.next() }
            }
            HStack {
                control("shuffle", "Aleatorio", .body, on: player.shuffle) { player.toggleShuffle() }
                Spacer()
                control(player.repeatMode == .one ? "repeat.1" : "repeat", "Repetir", .body, on: player.repeatMode != .off) {
                    player.repeatMode = Player.Repeat(rawValue: (player.repeatMode.rawValue + 1) % 3) ?? .off
                }
                Spacer()
                Menu {
                    if player.sleepAt != nil { Button("Quitar temporizador") { player.sleep(minutes: nil) } }
                    ForEach([15, 30, 45, 60], id: \.self) { m in Button("\(m) minutos") { player.sleep(minutes: m) } }
                } label: {
                    Image(systemName: player.sleepAt == nil ? "moon" : "moon.fill")
                        .foregroundColor(player.sleepAt == nil ? Theme.soft : Theme.music).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Apagar al dormir")
                Spacer()
                control("list.bullet", "Cola", .body, on: showQueue) { showQueue.toggle() }
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 8)
        .inkBackground()
    }

    private func control(_ icon: String, _ label: String, _ font: Font, on: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(font).foregroundColor(on ? Theme.music : Theme.soft).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(label)
    }
}

struct QueueView: View {
    @EnvironmentObject var player: Player

    var body: some View {
        let songs = player.upcoming
        List {
            Section {
                ForEach(Array(songs.enumerated()), id: \.offset) { i, song in
                    Button { player.playUpcoming(i) } label: {
                        VStack(alignment: .leading) {
                            Text(song.title).font(.callout).lineLimit(1)
                            Text(song.artist).font(.footnote).foregroundColor(Theme.soft).lineLimit(1)
                        }
                    }
                    .listRowBackground(Theme.ink)
                }
                .onMove(perform: player.moveUpcoming)
                .onDelete(perform: player.removeUpcoming)
            } header: { Text(songs.isEmpty ? "No hay nada más en la cola" : "A continuación") }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(.active))
    }
}
