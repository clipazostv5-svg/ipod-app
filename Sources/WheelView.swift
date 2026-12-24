import AudioToolbox
import SwiftUI

/// Acabado del reproductor en el modo rueda.
enum Finish: String {
    case plata, grafito
    var dark: Bool { self == .grafito }
    var title: String { dark ? "Grafito" : "Plata" }
    var body: LinearGradient {
        LinearGradient(colors: dark ? [Color(white: 0.27), Color(white: 0.12), Color(white: 0.08)] : [Color(white: 0.93), Color(white: 0.80), Color(white: 0.70)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    var wheel: LinearGradient {
        LinearGradient(colors: dark ? [Color(white: 0.17), Color(white: 0.11)] : [.white, Color(white: 0.94)], startPoint: .top, endPoint: .bottom)
    }
    var glyph: Color { dark ? Color(white: 0.85) : Color(white: 0.42) }
    var screen: Color { dark ? Color(red: 0.06, green: 0.07, blue: 0.09) : .white }
    var text: Color { dark ? .white : .black }
    var soft: Color { dark ? Color(white: 0.66) : Color(white: 0.38) }
    var barTop: Color { dark ? Color(white: 0.24) : Color(white: 0.97) }
    var barBottom: Color { dark ? Color(white: 0.15) : Color(white: 0.82) }
    static let selection = LinearGradient(colors: [Color(red: 0.25, green: 0.56, blue: 0.93), Color(red: 0.07, green: 0.36, blue: 0.78)], startPoint: .top, endPoint: .bottom)
}

/// Modo rueda: se maneja todo con el pulgar, girando.
struct WheelView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("wheelClick") private var click = true
    @AppStorage("wheelFinish") private var finish = Finish.plata
    var openPlaying = false     // solo para las capturas

    private enum Action { case page(Page), songs([Song], Int), shuffle, sound, color, exit }
    private struct Item { let title: String; let detail: String; let action: Action; var song: Song? = nil; var folder: Folder? = nil; var icon = "music.note" }
    private indirect enum Page {
        case root, playing, artists, lists, folders
        case songs(String, [Song])

        var title: String {
            switch self {
            case .root: return "Mi iPod"
            case .playing: return "Sonando"
            case .artists: return "Artistas"
            case .lists: return "Listas"
            case .folders: return "Carpetas"
            case .songs(let title, _): return title
            }
        }
    }
    private struct Level { let page: Page; let items: [Item]; var selected = 0 }

    @State private var stack: [Level] = []
    @State private var forward = true
    @State private var battery = -1.0
    @State private var view = Visible()
    @State private var letter: String?
    @State private var letterTask: Task<Void, Never>?
    private let tick = UISelectionFeedbackGenerator()

    /// Qué trozo de la lista se ve. No es @Published: cambia a cada píxel y no debe redibujar nada.
    private final class Visible { var top: CGFloat = 0; var height: CGFloat = 0 }
    private var rowHeight: CGFloat { isSongs ? 44 : 38 }

    private var level: Level { stack.last ?? Level(page: .root, items: []) }
    private var isPlayingPage: Bool { if case .playing = level.page { return true } else { return false } }

    /// Las listas de canciones necesitan todo el ancho; los menús enseñan una portada al lado.
    private var isSongs: Bool { if case .songs = level.page { return true } else { return false } }

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 0) {
                statusBar
                ZStack {
                    Group { if isPlayingPage { playing } else { menu } }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .id(stack.count)
                        .transition(still ? .opacity : .asymmetric(insertion: .move(edge: forward ? .trailing : .leading), removal: .move(edge: forward ? .leading : .trailing)))
                }
                .clipped()
            }
            .background(finish.screen).foregroundColor(finish.text)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .padding(6).background(Color.black).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.white.opacity(finish.dark ? 0.12 : 0.5), lineWidth: 1))
            Wheel(finish: finish, onStep: turn, onCenter: press, onZone: zone, onHold: hold).frame(width: 244, height: 244)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 16)
        .background(finish.body.ignoresSafeArea())
        .preferredColorScheme(finish.dark ? .dark : .light)
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            battery = Double(UIDevice.current.batteryLevel)
            if stack.isEmpty {
                stack = [Level(page: .root, items: items(.root))]
                if openPlaying { stack.append(Level(page: .playing, items: [])) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in battery = Double(UIDevice.current.batteryLevel) }
    }

    // MARK: Pantalla

    private var statusBar: some View {
        ZStack {
            Text(level.page.title).font(.subheadline.weight(.semibold)).lineLimit(1).padding(.horizontal, 44)
            HStack {
                if player.current != nil {
                    Image(systemName: player.isPlaying ? "play.fill" : "pause.fill").font(.caption2).foregroundColor(Color(red: 0.12, green: 0.45, blue: 0.86))
                        .accessibilityLabel(player.isPlaying ? "Sonando" : "En pausa")
                }
                Spacer()
                if battery >= 0 {
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: 2).strokeBorder(finish.soft, lineWidth: 1)
                        RoundedRectangle(cornerRadius: 1).fill(battery < 0.2 ? Color.red : Color.green).frame(width: max(2, 18 * battery)).padding(2)
                    }
                    .frame(width: 22, height: 11)
                    .accessibilityElement().accessibilityLabel("Batería").accessibilityValue("\(Int(battery * 100)) %")
                }
            }
            .padding(.horizontal, 8)
        }
        .frame(height: 26)
        .background(LinearGradient(colors: [finish.barTop, finish.barBottom], startPoint: .top, endPoint: .bottom))
        .overlay(alignment: .bottom) { Color.black.opacity(0.25).frame(height: 0.5) }
    }

    private var menu: some View {
        HStack(spacing: 0) {
            rows
            if !isSongs {
                art.frame(width: 112).frame(maxHeight: .infinity).clipped()
                    .overlay(alignment: .leading) { LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .leading, endPoint: .trailing).frame(width: 8) }
                    .accessibilityHidden(true)
            }
        }
    }

    /// Se mueve con la rueda o arrastrando con el dedo.
    private var rows: some View {
        let height = rowHeight, count = level.items.count
        return GeometryReader { geo in
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(0..<count, id: \.self) { i in row(i).frame(height: height).id(i) }
                        if count == 0 { Text("Vacío").foregroundColor(finish.soft).padding(.top, 40).frame(maxWidth: .infinity) }
                    }
                    .background(GeometryReader { inner in Color.clear.preference(key: Top.self, value: -inner.frame(in: .named("lista")).minY) })
                }
                .coordinateSpace(name: "lista")
                .onPreferenceChange(Top.self) { view.top = $0 }
                .onChange(of: level.selected) { i in
                    // Como en el iPod: la lista solo se mueve cuando la selección llega al borde.
                    if CGFloat(i) * height < view.top { reader.scrollTo(i, anchor: .top) }
                    else if CGFloat(i + 1) * height > view.top + view.height { reader.scrollTo(i, anchor: .bottom) }
                }
                .onAppear {
                    view.top = 0
                    view.height = geo.size.height
                    if level.selected > 0 { reader.scrollTo(level.selected, anchor: .center) }
                }
            }
        }
        .overlay {
            if let letter = letter {
                Text(letter).font(.system(size: 44, weight: .bold)).foregroundColor(.white).frame(width: 84, height: 84)
                    .background(Color.black.opacity(0.72)).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityHidden(true)
            }
        }
    }

    private struct Top: PreferenceKey {
        static var defaultValue: CGFloat = 0
        static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
    }

    private func row(_ i: Int) -> some View {
        let item = level.items[i], on = i == level.selected
        var opens = false
        if case .page = item.action { opens = true }
        return HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 0) {
                Text(item.title).font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                if isSongs { Text(item.detail).font(.system(size: 12)).lineLimit(1).opacity(0.75) }
            }
            Spacer(minLength: 2)
            if isSongs, item.song?.id == player.current?.id { Image(systemName: "speaker.wave.2.fill").font(.system(size: 12)).accessibilityLabel("Sonando") }
            if !isSongs, !item.detail.isEmpty { Text(item.detail).font(.system(size: 13)).lineLimit(1).opacity(0.7) }
            if opens { Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).opacity(on ? 1 : 0.35) }
        }
        .foregroundColor(on ? .white : finish.text)
        .padding(.leading, 9).padding(.trailing, 8).frame(maxHeight: .infinity)
        .background { if on { Finish.selection } }
        .contentShape(Rectangle())
        .onTapGesture { stack[stack.count - 1].selected = i; press() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// Lo que se ve a la derecha del menú: la portada o el color de lo que está elegido.
    @ViewBuilder private var art: some View {
        let item = level.items.indices.contains(level.selected) ? level.items[level.selected] : nil
        if let folder = item?.folder {
            ZStack { folder.gradient; Image(systemName: folder.icon).font(.system(size: 46)).foregroundColor(.white.opacity(0.85)) }
        } else if let song = item?.title == "Sonando" ? player.current : item?.song {
            FillCover(song: song).id(song.id)
        } else {
            ZStack {
                LinearGradient(colors: [Color(red: 0.16, green: 0.62, blue: 0.62), Color(red: 0.07, green: 0.20, blue: 0.36)], startPoint: .top, endPoint: .bottom)
                Image(systemName: item?.icon ?? "music.note").font(.system(size: 46)).foregroundColor(.white.opacity(0.85))
            }
        }
    }

    private var playing: some View {
        VStack(spacing: 0) {
            if let song = player.current {
                HStack(alignment: .top, spacing: 14) {
                    VStack(spacing: 2) {
                        Cover(song: song, size: 124)
                        Cover(song: song, size: 124).scaleEffect(y: -1).frame(height: 26, alignment: .top).clipped()
                            .opacity(0.35).mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
                    }
                    .rotation3DEffect(.degrees(16), axis: (0, 1, 0), perspective: 0.5)
                    .id(song.id)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(song.title).font(.system(size: 16, weight: .bold)).lineLimit(3)
                        Text(song.artist).font(.system(size: 14)).foregroundColor(finish.soft).lineLimit(2)
                        if !song.album.isEmpty { Text(song.album).font(.system(size: 12)).foregroundColor(finish.soft).lineLimit(1) }
                        Text("\(player.index + 1) de \(player.queue.count)").font(.system(size: 12)).foregroundColor(finish.soft).padding(.top, 4)
                    }
                    .padding(.top, 8)
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                TimelineView(.periodic(from: .now, by: 0.5)) { _ in progress }
            } else {
                Spacer()
                Text("No suena nada").foregroundColor(finish.soft)
                Spacer()
            }
        }
        .padding(.horizontal, 14).padding(.top, 14).padding(.bottom, 10)
    }

    private var progress: some View {
        let total = max(player.duration, 1), now = min(max(player.time, 0), total)
        return HStack(spacing: 8) {
            Text(clock(now)).frame(width: 40, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(finish.text.opacity(0.16))
                    Capsule().fill(Finish.selection).frame(width: max(8, g.size.width * now / total))
                }
            }
            .frame(height: 8)
            Text("-" + clock(total - now)).frame(width: 44, alignment: .trailing)
        }
        .font(.system(size: 12, weight: .medium).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
        .accessibilityElement(children: .ignore).accessibilityLabel("Posición").accessibilityValue(clock(now))
    }

    /// Entra o sale de un nivel deslizando la pantalla.
    private func go(forward ahead: Bool, _ change: () -> Void) {
        forward = ahead
        withAnimation(.easeOut(duration: 0.22)) { change() }
    }

    // MARK: Rueda

    /// `speed`: 0 despacio, 1 deprisa, 2 muy deprisa.
    private func turn(_ steps: Int, _ speed: Int) {
        if isPlayingPage {
            // En una sesión de una hora, saltos más largos que en una canción.
            player.seek(player.time + Double(steps * (speed + 1)) * max(5, player.duration / 80))
            return
        }
        let count = level.items.count
        guard count > 0 else { return }
        // En listas cortas no se acelera, para no pasarse; en las largas, más cuanto más largas son.
        let jump = count < 15 || speed == 0 ? 1 : speed == 1 ? 2 : max(4, count / 25)
        var from = level.selected
        if view.height > 0 {    // si se ha movido con el dedo, sigue desde lo que se ve
            let first = Int((view.top / rowHeight).rounded(.up)), last = Int(((view.top + view.height) / rowHeight).rounded(.down)) - 1
            if from < first - 1 { from = first - (steps > 0 ? 1 : 0) } else if from > last + 1 { from = last + (steps < 0 ? 1 : 0) }
        }
        let new = max(0, min(count - 1, from + steps * jump))
        guard new != level.selected else { return }
        stack[stack.count - 1].selected = new
        if click { AudioServicesPlaySystemSound(1104) }
        tick.selectionChanged()     // en un iPhone, además, vibra
        if jump > 1, isSorted { show(String(level.items[new].title.prefix(1)).uppercased()) }
    }

    /// Solo las listas por orden alfabético enseñan la letra al correr.
    private var isSorted: Bool {
        switch level.page {
        case .artists: return true
        case .songs(let title, _): return title == "Canciones"
        default: return false
        }
    }

    private func show(_ new: String) {
        letter = new
        letterTask?.cancel()
        letterTask = Task {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !Task.isCancelled { letter = nil }
        }
    }

    /// Mantener pulsado: MENÚ vuelve al principio y las flechas recorren la canción.
    private func hold(_ zone: Wheel.Zone) {
        switch zone {
        case .back: if stack.count > 1 { go(forward: false) { stack.removeLast(stack.count - 1) } }
        case .next: player.seek(min(player.time + 5, player.duration - 1))
        case .previous: player.seek(player.time - 5)
        case .play: break
        }
    }

    private func press() {
        if isPlayingPage { player.toggle(); return }
        guard level.items.indices.contains(level.selected) else { return }
        switch level.items[level.selected].action {
        case .page(let page): go(forward: true) { stack.append(Level(page: page, items: items(page))) }
        case .songs(let songs, let i):
            player.play(songs, at: i)
            go(forward: true) { stack.append(Level(page: .playing, items: [])) }
        case .shuffle:
            guard !library.songs.isEmpty else { return }
            player.play(library.songs.shuffled(), at: 0)
            go(forward: true) { stack.append(Level(page: .playing, items: [])) }
        case .sound, .color:
            if case .sound = level.items[level.selected].action { click.toggle() } else { finish = finish.dark ? .plata : .grafito }
            let selected = level.selected
            stack[stack.count - 1] = Level(page: .root, items: items(.root), selected: selected)
        case .exit: dismiss()
        }
    }

    private func zone(_ zone: Wheel.Zone) {
        switch zone {
        case .back: if stack.count > 1 { go(forward: false) { stack.removeLast() } } else { dismiss() }
        case .next: player.next()
        case .previous: player.previous()
        case .play: player.toggle()
        }
    }

    private func items(_ page: Page) -> [Item] {
        func songItems(_ songs: [Song]) -> [Item] {
            songs.enumerated().map { Item(title: $1.title, detail: $1.artist, action: .songs(songs, $0), song: $1) }
        }
        func list(_ title: String, _ songs: [Song]) -> Item {
            Item(title: title, detail: "\(songs.count)", action: .page(.songs(title, songs)), song: songs.first)
        }
        switch page {
        case .root:
            return [Item(title: "Sonando", detail: "", action: .page(.playing), song: player.current),
                    Item(title: "Mezclar todo", detail: "", action: .shuffle, icon: "shuffle"),
                    Item(title: "Carpetas", detail: "", action: .page(.folders), icon: "folder.fill"),
                    list("Canciones", library.songs),
                    Item(title: "Artistas", detail: "\(library.artists.count)", action: .page(.artists), icon: "music.mic"),
                    Item(title: "Listas", detail: "", action: .page(.lists), icon: "music.note.list"),
                    Item(title: "Clic", detail: click ? "Sí" : "No", action: .sound, icon: "speaker.wave.2.fill"),
                    Item(title: "Color", detail: finish.title, action: .color, icon: "paintpalette.fill"),
                    Item(title: "Salir", detail: "", action: .exit, icon: "rectangle.portrait.and.arrow.right")]
        case .playing: return []
        case .folders: return Folder.allCases.compactMap { f in library.folders[f].map { songs in
            var item = list(f.title, songs)
            item.folder = f
            return item
        } }
        case .artists: return library.artists.map { list($0.name, $0.songs) }
        case .lists:
            return SmartList.allCases.map { list($0.title, library.songs(in: $0)) } + library.playlists.map { list($0.name, library.songs(in: $0)) }
        case .songs(_, let songs): return songItems(songs)
        }
    }
}

/// La portada llenando su hueco, sin esquinas redondas.
private struct FillCover: View {
    let song: Song
    @State private var image: UIImage?

    var body: some View {
        Color.clear.overlay {
            if let image = image { Image(uiImage: image).resizable().scaledToFill() } else {
                ZStack { song.guessed.gradient; Image(systemName: song.guessed.icon).font(.system(size: 46)).foregroundColor(.white.opacity(0.85)) }
            }
        }
        .task { image = await Artwork.load(song) }
    }
}

struct Wheel: View {
    enum Zone { case back, next, previous, play }
    var finish = Finish.plata
    let onStep: (Int, Int) -> Void
    let onCenter: () -> Void
    let onZone: (Zone) -> Void
    let onHold: (Zone) -> Void

    @State private var lastAngle: Double?
    @State private var turned = 0.0      // giro acumulado sin gastar
    @State private var total = 0.0       // para distinguir un toque de un giro
    @State private var lastTime = Date()
    @State private var pressed: Zone?
    @State private var held = false
    @State private var holding: Task<Void, Never>?

    private let step = 15.0

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height), hole = side * 0.40
            ZStack {
                Circle().fill(finish.wheel).shadow(color: .black.opacity(finish.dark ? 0.5 : 0.22), radius: 5, y: 2)
                Circle().strokeBorder(Color.black.opacity(finish.dark ? 0.6 : 0.10), lineWidth: 1)
                Group {
                    Text("MENÚ").font(.system(size: 15, weight: .bold)).opacity(pressed == .back ? 0.35 : 1).offset(y: -side * 0.385)
                    Image(systemName: "forward.end.alt.fill").opacity(pressed == .next ? 0.35 : 1).offset(x: side * 0.375)
                    Image(systemName: "backward.end.alt.fill").opacity(pressed == .previous ? 0.35 : 1).offset(x: -side * 0.375)
                    Image(systemName: "playpause.fill").opacity(pressed == .play ? 0.35 : 1).offset(y: side * 0.385)
                }
                .foregroundColor(finish.glyph).allowsHitTesting(false).accessibilityHidden(true)
            }
            .contentShape(Circle())
            .gesture(drag(center: CGPoint(x: side / 2, y: side / 2), hole: hole / 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rueda")
            .accessibilityHint("Desliza arriba o abajo para moverte")
            .accessibilityAdjustableAction { onStep($0 == .increment ? 1 : -1, 0) }
            .accessibilityAction(named: "Atrás") { onZone(.back) }
            .accessibilityAction(named: "Siguiente canción") { onZone(.next) }
            .accessibilityAction(named: "Canción anterior") { onZone(.previous) }
            .accessibilityAction(named: "Reproducir o pausar") { onZone(.play) }
            .overlay(
                Button(action: onCenter) {
                    Circle().fill(finish.body).overlay(Circle().strokeBorder(Color.black.opacity(finish.dark ? 0.6 : 0.16), lineWidth: 1))
                }
                .buttonStyle(Press())
                    .frame(width: hole, height: hole).accessibilityLabel("Elegir")
            )
        }
    }

    private func zone(_ p: CGPoint, _ center: CGPoint) -> Zone {
        let dx = p.x - center.x, dy = p.y - center.y
        return abs(dx) > abs(dy) ? (dx > 0 ? .next : .previous) : (dy > 0 ? .play : .back)
    }

    private func startHold(_ zone: Zone) {
        holding?.cancel()
        holding = Task {
            try? await Task.sleep(nanoseconds: 550_000_000)
            while !Task.isCancelled {
                held = true
                onHold(zone)
                if zone == .back || zone == .play { return }
                try? await Task.sleep(nanoseconds: 300_000_000)
            }
        }
    }

    private func drag(center: CGPoint, hole: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if pressed == nil, total == 0, !held {
                    pressed = zone(value.startLocation, center)
                    startHold(pressed!)
                }
                let dx = value.location.x - center.x, dy = value.location.y - center.y
                // Cerca del centro el ángulo salta mucho: se ignora.
                guard hypot(dx, dy) > hole * 0.8 else { lastAngle = nil; return }
                let angle = atan2(dy, dx) * 180 / .pi
                defer { lastAngle = angle }
                guard let last = lastAngle else { return }
                var delta = angle - last
                if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
                if held { return }
                total += abs(delta)
                if total >= 10 { pressed = nil; holding?.cancel() }     // ya no es un toque: está girando
                turned += delta
                let steps = Int(turned / step)
                guard steps != 0 else { return }
                turned -= Double(steps) * step
                // Girando deprisa avanza más: así se recorren listas largas.
                let speed = Double(abs(steps)) * step / max(Date().timeIntervalSince(lastTime), 0.01)
                lastTime = Date()
                onStep(steps, speed > 900 ? 2 : speed > 500 ? 1 : 0)
            }
            .onEnded { value in
                holding?.cancel()
                // El pulgar siempre resbala un poco: se admite como toque.
                if !held, total < 10, hypot(value.translation.width, value.translation.height) < 16 { onZone(zone(value.startLocation, center)) }
                pressed = nil
                held = false
                lastAngle = nil
                turned = 0
                total = 0
            }
    }
}
