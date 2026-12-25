import SwiftUI
import UniformTypeIdentifiers

struct Cover: View {
    let song: Song
    let size: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                let folder = song.guessed
                folder.gradient
                Image(systemName: folder.icon).font(.system(size: size * 0.38)).foregroundColor(.white.opacity(0.75))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size > 100 ? 14 : 7, style: .continuous))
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
            VStack(alignment: .leading, spacing: 22) {
                header
                if library.songs.isEmpty { welcome } else { mixAll }
                VStack(alignment: .leading, spacing: 10) {
                    heading("Carpetas")
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Folder.allCases) { folder in
                            NavigationLink { SongList(title: folder.title, songs: nil, folder: folder) } label: {
                                FolderTile(folder: folder, count: library.folders[folder]?.count ?? 0)
                            }
                        }
                    }
                }
                if !library.songs.isEmpty { recent }
                VStack(alignment: .leading, spacing: 10) {
                    heading("Para ti")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(SmartList.allCases) { list in
                                NavigationLink { SongList(title: list.title, songs: library.songs(in: list)) } label: {
                                    Label(list.title, systemImage: list.icon).font(.subheadline.weight(.medium))
                                        .padding(.horizontal, 14).frame(height: 44).background(Theme.surface).clipShape(Capsule())
                                }
                            }
                        }
                    }
                }
                VStack(spacing: 0) {
                    row("Canciones", "music.note", "\(library.songs.count)") { SongList(title: "Canciones", songs: nil) }
                    row("Artistas", "person.2.fill", "\(library.artists.count)") { ArtistsView() }
                    row("Mis listas", "music.note.list", "\(library.playlists.count)") { PlaylistsView() }
                    row("Añadir música", "plus.circle.fill", "", last: true) { AddView() }
                }
                .background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(.horizontal, 14).padding(.bottom, 20)
        }
        .buttonStyle(Press())
        .background(LinearGradient(colors: [Theme.music.opacity(0.16), Theme.ink], startPoint: .top, endPoint: .center).background(Theme.ink).ignoresSafeArea())
        .navigationTitle("Música").navigationBarHidden(true)
        .fullScreenCover(isPresented: $wheel) {
            WheelView().environmentObject(library).environmentObject(player)
        }
    }

    private var header: some View {
        HStack {
            Text("Tu música").font(.system(size: 30, weight: .bold))
            Spacer()
            Button { wheel = true } label: {
                Image(systemName: "dial.min").font(.title3).frame(width: 44, height: 44).background(Theme.surface).clipShape(Circle())
            }
            .accessibilityLabel("Modo rueda").disabled(library.songs.isEmpty)
        }
        .padding(.top, 10)
    }

    private var welcome: some View {
        NavigationLink { AddView() } label: {
            Label("Trae tu primera música", systemImage: "arrow.down.circle.fill").font(.headline).foregroundColor(Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 52).background(Theme.music).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var mixAll: some View {
        Button { player.play(library.songs.shuffled(), at: 0) } label: {
            HStack(spacing: 12) {
                Image(systemName: "shuffle").font(.title3.weight(.bold))
                VStack(alignment: .leading, spacing: 1) {
                    Text("Mezclar todo").font(.headline)
                    Text(library.songs.count == 1 ? "1 canción" : "\(library.songs.count) canciones").font(.footnote).opacity(0.7)
                }
                Spacer()
                Image(systemName: "play.fill")
            }
            .foregroundColor(Theme.ink).padding(.horizontal, 16).frame(minHeight: 60)
            .background(Theme.music).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private var recent: some View {
        let songs = Array(library.songs.sorted { (library.stats[$0.id]?.added ?? .distantPast) > (library.stats[$1.id]?.added ?? .distantPast) }.prefix(12))
        return VStack(alignment: .leading, spacing: 10) {
            heading("Lo último que has traído")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(Array(songs.enumerated()), id: \.element.id) { i, song in
                        Button { player.play(songs, at: i) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Cover(song: song, size: 112).padding(.bottom, 3)
                                Text(song.title).font(.footnote.weight(.semibold)).lineLimit(1)
                                Text(song.artist).font(.caption).foregroundColor(Theme.soft).lineLimit(1)
                            }
                            .frame(width: 112, alignment: .leading)
                        }
                    }
                }
                .frame(height: 156)
            }
        }
    }

    private func heading(_ text: String) -> some View { Text(text).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader) }

    private func row<V: View>(_ title: String, _ icon: String, _ detail: String, last: Bool = false, @ViewBuilder _ to: @escaping () -> V) -> some View {
        NavigationLink { to() } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).foregroundColor(Theme.music).frame(width: 26)
                Text(title)
                Spacer()
                Text(detail).foregroundColor(Theme.soft)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(Theme.soft.opacity(0.6))
            }
            .padding(.horizontal, 14).frame(minHeight: 50).contentShape(Rectangle())
            .overlay(alignment: .bottom) { if !last { Color.white.opacity(0.07).frame(height: 1).padding(.leading, 52) } }
        }
    }
}

struct FolderTile: View {
    let folder: Folder
    let count: Int

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            folder.gradient
            Image(systemName: folder.icon).font(.system(size: 28)).foregroundColor(.white.opacity(0.35))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing).padding(12)
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.title).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(count == 0 ? "Vacía" : count == 1 ? "1 canción" : "\(count) canciones").font(.caption).opacity(0.8)
            }
            .foregroundColor(.white).padding(12)
        }
        .frame(height: 92)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .opacity(count == 0 ? 0.45 : 1)
        .accessibilityElement(children: .combine)
    }
}

struct SongList: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    let title: String
    let songs: [Song]?      // nil = toda la biblioteca (o la carpeta), siempre al día
    var folder: Folder?
    @State private var search = ""
    @State private var toDelete: Song?

    private var shown: [Song] {
        let alive = Set(library.songs.map(\.id))
        let all = folder.map { library.folders[$0] ?? [] } ?? songs?.filter { alive.contains($0.id) } ?? library.songs
        return search.isEmpty ? all : all.filter { "\($0.title) \($0.artist) \($0.album)".localizedStandardContains(search) }
    }

    var body: some View {
        let list = shown
        List {
            if search.isEmpty, !list.isEmpty { hero(list).listRowInsets(EdgeInsets()).listRowBackground(Color.clear).listRowSeparator(.hidden) }
            ForEach(Array(list.enumerated()), id: \.element.id) { i, song in
                Button { player.play(list, at: i) } label: { SongRow(song: song) }
                    .buttonStyle(.plain)
                    .rowLine()
                    .contextMenu {
                        Button { player.playNext(song) } label: { Label("Poner a continuación", systemImage: "text.insert") }
                        Button { player.enqueue(song) } label: { Label("Añadir a la cola", systemImage: "text.append") }
                        ForEach(library.playlists) { p in
                            Button { library.add(song, to: p) } label: { Label("Añadir a \(p.name)", systemImage: "music.note.list") }
                        }
                        Menu {
                            ForEach(Folder.allCases) { f in Button { library.move(song, to: f) } label: { Label(f.title, systemImage: f.icon) } }
                        } label: { Label("Cambiar de carpeta", systemImage: "folder") }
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
        .confirmationDialog("¿Borrar de este aparato?", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                            titleVisibility: .visible, presenting: toDelete) { song in
            Button("Borrar «\(song.title)»", role: .destructive) {
                player.forget(song)
                library.delete(song)
            }
        }
    }

    private func hero(_ list: [Song]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let folder = folder {
                VStack(alignment: .leading, spacing: 2) {
                    Image(systemName: folder.icon).font(.title2).padding(.bottom, 4)
                    Text(folder.title).font(.title2.weight(.bold))
                    Text("\(list.count) canciones · \(clock(list.map(\.duration).reduce(0, +)))").font(.footnote).opacity(0.8)
                }
                .foregroundColor(.white)
            }
            HStack(spacing: 10) {
                Button { player.play(list, at: 0) } label: {
                    Label("Escuchar", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundColor(Theme.ink).background(folder == nil ? Theme.music : .white).clipShape(Capsule())
                }
                Button { player.play(list.shuffled(), at: 0) } label: {
                    Label("Mezclar", systemImage: "shuffle").frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundColor(.white).background(Color.white.opacity(0.16)).clipShape(Capsule())
                }
            }
            .font(.subheadline.weight(.semibold)).buttonStyle(Press())
        }
        .padding(14)
        .background { if let folder = folder { folder.gradient } }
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
            .rowLine()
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
                    Button { player.play(songs, at: i) } label: { SongRow(song: song) }.buttonStyle(.plain).rowLine()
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
            } header: { Text("Desde este aparato") } footer: { Text("También puedes usar Compartir en otra app y elegir Base.") }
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
    @State private var drag = CGSize.zero

    /// Deslizar a un lado o hacia abajo la quita; hacia arriba abre la canción.
    private var swipe: some Gesture {
        DragGesture(minimumDistance: 12)
            .onChanged { value in
                let t = value.translation
                drag = abs(t.width) > abs(t.height) ? CGSize(width: t.width, height: 0) : CGSize(width: 0, height: max(0, t.height))
            }
            .onEnded { value in
                let t = value.translation, end = value.predictedEndTranslation
                if abs(t.width) > abs(t.height), abs(t.width) > 90 || abs(end.width) > 220 { leave(CGSize(width: t.width > 0 ? 400 : -400, height: 0)) }
                else if abs(t.height) >= abs(t.width), t.height > 30 { leave(CGSize(width: 0, height: 120)) }
                else {
                    if abs(t.height) > abs(t.width), t.height < -30 { open = true }
                    withAnimation(.spring()) { drag = .zero }
                }
            }
    }

    private func leave(_ way: CGSize) {
        let song = player.current?.id
        withAnimation(.easeOut(duration: 0.2)) { drag = way }
        Task {
            try? await Task.sleep(nanoseconds: 200_000_000)
            if player.current?.id == song { player.close() }
            drag = .zero
        }
    }

    var body: some View {
        if let song = player.current {
            HStack(spacing: 10) {
                Cover(song: song, size: 42)
                VStack(alignment: .leading, spacing: 1) {
                    Text(song.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(song.artist).font(.caption).foregroundColor(Theme.soft).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title3).frame(width: 44, height: 44)
                }
                .accessibilityLabel(player.isPlaying ? "Pausar" : "Reproducir")
                Button { player.next() } label: { Image(systemName: "forward.fill").frame(width: 40, height: 44) }
                    .accessibilityLabel("Siguiente")
            }
            .foregroundColor(Theme.text)
            .padding(.leading, 8).padding(.trailing, 4).padding(.vertical, 6)
            .background(Theme.surface)
            .overlay(alignment: .bottomLeading) {
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    GeometryReader { g in Theme.music.frame(width: g.size.width * CGFloat(min(1, player.time / max(player.duration, 1)))) }
                }
                .frame(height: 2)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .padding(.horizontal, 8).padding(.vertical, 5)
            .contentShape(Rectangle())
            .onTapGesture { open = true }
            .offset(drag).opacity(1 - Double(min(1, abs(drag.width) / 300 + drag.height / 120)))
            .gesture(swipe)
            .accessibilityElement(children: .contain).accessibilityIdentifier("Barra de la canción")
            .accessibilityAction(named: "Quitar") { player.close() }
            .sheet(isPresented: $open) { NowPlaying().environmentObject(player).preferredColorScheme(.dark).foregroundColor(Theme.text) }
        }
    }
}

/// La barra del tiempo. Solo enseña otra cosa mientras el dedo está encima; al soltar, siempre el tiempo real de la canción.
/// No usa el Slider del sistema: al soltarlo se quedaba enganchado en un tiempo falso.
struct Scrubber: View {
    @EnvironmentObject var player: Player
    @GestureState private var finger: Double?     // de 0 a 1; se borra solo aunque el gesto se corte

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let total = max(player.duration, 1)
            let position = min(finger.map { $0 * total } ?? player.time, total)
            VStack(spacing: 0) {
                GeometryReader { g in
                    let width = max(g.size.width, 1), x = width * CGFloat(position / total)
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.25)).frame(height: 5)
                        Capsule().fill(Color.white).frame(width: x, height: 5)
                        Circle().fill(Color.white).frame(width: 18, height: 18).scaleEffect(finger == nil ? 1 : 1.35)
                            .offset(x: min(max(x - 9, 0), width - 18))
                    }
                    .frame(width: width, height: g.size.height)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($finger) { value, state, _ in state = part(value.location.x, width) }
                        .onEnded { player.seek(part($0.location.x, width) * player.duration) })
                }
                .frame(height: 44)
                .accessibilityElement()
                .accessibilityLabel("Posición").accessibilityValue(clock(position))
                .accessibilityAdjustableAction { way in player.seek(player.time + (way == .increment ? 15 : -15)) }
                HStack { Text(clock(position)); Spacer(); Text("-" + clock(total - position)) }
                    .font(.caption.monospacedDigit()).foregroundColor(Theme.soft)
            }
        }
    }

    private func part(_ x: CGFloat, _ width: CGFloat) -> Double { Double(min(max(x / width, 0), 1)) }
}

/// La portada, muy desenfocada, de fondo.
struct Backdrop: View {
    @EnvironmentObject var player: Player

    var body: some View {
        ZStack {
            Theme.ink
            if let image = player.artwork {
                GeometryReader { g in
                    Image(uiImage: image).resizable().scaledToFill().frame(width: g.size.width, height: g.size.height).blur(radius: 50, opaque: true)
                }
            } else if let song = player.current { song.guessed.gradient }
            LinearGradient(colors: [Theme.ink.opacity(0.35), Theme.ink.opacity(0.88)], startPoint: .top, endPoint: .bottom)
        }
        .clipped().ignoresSafeArea().accessibilityHidden(true)
    }
}

struct NowPlaying: View {
    @EnvironmentObject var player: Player
    @AppStorage("showLyrics") private var showLyrics = false
    @State private var showQueue = false

    var body: some View {
        VStack(spacing: 12) {
            Capsule().fill(Color.white.opacity(0.35)).frame(width: 40, height: 5).padding(.top, 8)
            if showQueue { QueueView() } else if let song = player.current {
                if showLyrics {
                    HStack(spacing: 10) { Cover(song: song, size: 48); names(song, .headline, .leading); Spacer(minLength: 0) }
                    LyricsView(song: song)
                } else {
                    Spacer(minLength: 0)
                    Cover(song: song, size: 236).shadow(color: .black.opacity(0.45), radius: 18, y: 10)
                    Spacer(minLength: 0)
                    names(song, .title3.weight(.bold), .center)
                }
            } else { Empty(icon: "music.note", text: "No suena nada.") }
            Scrubber()
            HStack(spacing: 26) {
                control("backward.fill", "Anterior", .title2) { player.previous() }
                Button { player.toggle() } label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title).foregroundColor(Theme.ink)
                        .frame(width: 64, height: 64).background(Color.white).clipShape(Circle())
                }
                .accessibilityLabel(player.isPlaying ? "Pausar" : "Reproducir")
                control("forward.fill", "Siguiente", .title2) { player.next() }
            }
            HStack {
                control("shuffle", "Aleatorio", .body, on: player.shuffle) { player.toggleShuffle() }
                Spacer()
                control(player.repeatMode == .one ? "repeat.1" : "repeat", "Repetir", .body, on: player.repeatMode != .off) {
                    player.repeatMode = Player.Repeat(rawValue: (player.repeatMode.rawValue + 1) % 3) ?? .off
                }
                Spacer()
                control("quote.bubble", "Letra", .body, on: showLyrics && !showQueue) {
                    if showQueue { showQueue = false; showLyrics = true } else { showLyrics.toggle() }
                }
                Spacer()
                Menu {
                    if player.sleepAt != nil { Button("Quitar temporizador") { player.sleep(minutes: nil) } }
                    ForEach([15, 30, 45, 60], id: \.self) { m in Button("\(m) minutos") { player.sleep(minutes: m) } }
                } label: {
                    Image(systemName: player.sleepAt == nil ? "moon" : "moon.fill")
                        .foregroundColor(player.sleepAt == nil ? Color.white.opacity(0.6) : Theme.music).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Apagar al dormir")
                Spacer()
                control("list.bullet", "Cola", .body, on: showQueue) { showQueue.toggle() }
            }
        }
        .buttonStyle(Press())
        .padding(.horizontal, 20).padding(.bottom, 8)
        .background(Backdrop())
    }

    private func names(_ song: Song, _ font: Font, _ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 3) {
            Text(song.title).font(font).lineLimit(side == .center ? 2 : 1).multilineTextAlignment(side == .center ? .center : .leading)
            Text(song.artist).font(.subheadline).foregroundColor(.white.opacity(0.7)).lineLimit(1)
        }
    }

    /// `on` nil = botón normal; si no, encendido o apagado.
    private func control(_ icon: String, _ label: String, _ font: Font, on: Bool? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(font)
                .foregroundColor(on == nil ? .white : on == true ? Theme.music : .white.opacity(0.6)).frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel(label).accessibilityAddTraits(on == true ? .isSelected : [])
    }
}

struct LyricsView: View {
    @EnvironmentObject var player: Player
    let song: Song
    @State private var lyrics: Lyrics?
    @State private var raw = ""
    @State private var loaded = false
    @State private var editing = false

    var body: some View {
        Group {
            if let lyrics = lyrics {
                TimelineView(.periodic(from: .now, by: 0.3)) { _ in
                    LyricLines(lyrics: lyrics, active: lyrics.synced ? lyrics.active(at: player.time) : nil) { player.seek($0) }
                }
                .overlay(alignment: .topTrailing) {
                    Button { editing = true } label: { Image(systemName: "pencil").frame(width: 44, height: 44) }.accessibilityLabel("Editar letra")
                }
            } else if loaded {
                VStack(spacing: 14) {
                    Text("Esta canción no trae letra.").foregroundColor(.white.opacity(0.7))
                    Button("Pegar letra") { editing = true }.font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 20).frame(height: 44).background(Color.white.opacity(0.16)).clipShape(Capsule())
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { Color.clear }
        }
        .task(id: song.id) { await load() }
        .sheet(isPresented: $editing) {
            NavigationView {
                TextEditor(text: $raw).padding(8)
                    .navigationTitle("Letra").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { editing = false; Task { await load() } } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Guardar") { Library.saveLyrics(raw, for: song); editing = false; Task { await load() } }
                        }
                    }
            }
            .preferredColorScheme(.dark)
        }
    }

    private func load() async {
        let text = await Library.lyrics(for: song)
        guard !Task.isCancelled else { return }
        raw = text ?? ""
        lyrics = text.map { Lyrics($0) }
        loaded = true
    }
}

private struct LyricLines: View {
    let lyrics: Lyrics
    let active: Int?
    let seek: (Double) -> Void

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(lyrics.lines.enumerated()), id: \.offset) { i, line in
                        Text(line.text.isEmpty ? " " : line.text).font(.title3.weight(.bold))
                            .foregroundColor(.white.opacity(!lyrics.synced || i == active ? 1 : 0.4))
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            .onTapGesture { if let time = line.time { seek(time) } }
                            .id(i)
                    }
                }
                .padding(.vertical, 20).padding(.trailing, 40)
            }
            .onChange(of: active) { i in if let i = i { withAnimation { reader.scrollTo(i, anchor: .center) } } }
            .onAppear { if let i = active { reader.scrollTo(i, anchor: .center) } }
        }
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
                    .rowLine()
                }
                .onMove(perform: player.moveUpcoming)
                .onDelete(perform: player.removeUpcoming)
            } header: { Text(songs.isEmpty ? "No hay nada más en la cola" : "A continuación") }
        }
        .listStyle(.plain)
        .environment(\.editMode, .constant(.active))
    }
}
