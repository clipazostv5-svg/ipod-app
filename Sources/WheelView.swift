import AudioToolbox
import SwiftUI

/// Modo rueda: se maneja todo con el pulgar, girando.
struct WheelView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.dismiss) private var dismiss
    @AppStorage("wheelClick") private var click = true

    private enum Action { case page(Page), songs([Song], Int), sound, exit }
    private struct Item { let title: String; let detail: String; let action: Action }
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

    private var level: Level { stack.last ?? Level(page: .root, items: []) }
    private var isPlayingPage: Bool { if case .playing = level.page { return true } else { return false } }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Text(level.page.title).font(.headline).lineLimit(1)
                Spacer()
                if player.current != nil { Image(systemName: player.isPlaying ? "play.fill" : "pause.fill").font(.caption).foregroundColor(Theme.music) }
            }
            .padding(.horizontal, 14).padding(.top, 8)
            Group { if isPlayingPage { playing } else { menu } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Wheel(onStep: turn, onCenter: press, onZone: zone)
                .frame(width: 232, height: 232).padding(.bottom, 10)
        }
        .inkBackground()
        .onAppear { if stack.isEmpty { stack = [Level(page: .root, items: items(.root))] } }
    }

    // MARK: Pantalla

    private var menu: some View {
        let rows = 5, count = level.items.count
        let first = max(0, min(level.selected - rows / 2, count - rows))
        return VStack(spacing: 2) {
            ForEach(first..<min(first + rows, max(count, first)), id: \.self) { i in
                let item = level.items[i], on = i == level.selected
                HStack {
                    Text(item.title).lineLimit(1)
                    Spacer()
                    Text(item.detail).font(.footnote).lineLimit(1).opacity(0.75)
                }
                .foregroundColor(on ? Theme.ink : Theme.text)
                .padding(.horizontal, 12).frame(height: 44)
                .background(on ? Theme.music : Color.clear).cornerRadius(8)
                .contentShape(Rectangle())
                .onTapGesture { stack[stack.count - 1].selected = i; press() }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
            }
            if count == 0 { Text("Vacío").foregroundColor(Theme.soft) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 8)
    }

    private var playing: some View {
        VStack(spacing: 8) {
            if let song = player.current {
                HStack(spacing: 12) {
                    Cover(song: song, size: 110)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(song.title).font(.headline).lineLimit(3)
                        Text(song.artist).font(.subheadline).foregroundColor(Theme.soft).lineLimit(2)
                        Text("\(player.index + 1) de \(player.queue.count)").font(.caption).foregroundColor(Theme.soft)
                    }
                    Spacer(minLength: 0)
                }
                Scrubber()
                Text("Gira para avanzar o retroceder").font(.caption).foregroundColor(Theme.soft)
            } else { Text("No suena nada").foregroundColor(Theme.soft) }
        }
        .padding(.horizontal, 14)
    }

    // MARK: Rueda

    private func turn(_ steps: Int) {
        if isPlayingPage { player.seek(player.time + Double(steps) * 5); return }
        guard !stack.isEmpty, !level.items.isEmpty else { return }
        let new = max(0, min(level.items.count - 1, level.selected + steps))
        guard new != level.selected else { return }
        stack[stack.count - 1].selected = new
        if click { AudioServicesPlaySystemSound(1104) }
    }

    private func press() {
        if isPlayingPage { player.toggle(); return }
        guard level.items.indices.contains(level.selected) else { return }
        switch level.items[level.selected].action {
        case .page(let page): stack.append(Level(page: page, items: items(page)))
        case .songs(let songs, let i):
            player.play(songs, at: i)
            stack.append(Level(page: .playing, items: []))
        case .sound:
            click.toggle()
            let selected = level.selected
            stack[stack.count - 1] = Level(page: .root, items: items(.root), selected: selected)
        case .exit: dismiss()
        }
    }

    private func zone(_ zone: Wheel.Zone) {
        switch zone {
        case .back: if stack.count > 1 { stack.removeLast() } else { dismiss() }
        case .next: player.next()
        case .previous: player.previous()
        case .play: player.toggle()
        }
    }

    private func items(_ page: Page) -> [Item] {
        func songItems(_ songs: [Song]) -> [Item] {
            songs.enumerated().map { Item(title: $1.title, detail: $1.artist, action: .songs(songs, $0)) }
        }
        func list(_ title: String, _ songs: [Song]) -> Item {
            Item(title: title, detail: "\(songs.count)", action: .page(.songs(title, songs)))
        }
        switch page {
        case .root:
            return [Item(title: "Sonando", detail: "", action: .page(.playing)),
                    Item(title: "Mezclar todo", detail: "", action: .songs(library.songs.shuffled(), 0)),
                    Item(title: "Carpetas", detail: "", action: .page(.folders)),
                    list("Canciones", library.songs),
                    Item(title: "Artistas", detail: "\(library.artists.count)", action: .page(.artists)),
                    Item(title: "Listas", detail: "", action: .page(.lists)),
                    Item(title: "Clic de la rueda", detail: click ? "Sí" : "No", action: .sound),
                    Item(title: "Salir del modo rueda", detail: "", action: .exit)]
        case .playing: return []
        case .folders: return Folder.allCases.compactMap { f in library.folders[f].map { list(f.title, $0) } }
        case .artists: return library.artists.map { list($0.name, $0.songs) }
        case .lists:
            return SmartList.allCases.map { list($0.title, library.songs(in: $0)) } + library.playlists.map { list($0.name, library.songs(in: $0)) }
        case .songs(_, let songs): return songItems(songs)
        }
    }
}

struct Wheel: View {
    enum Zone { case back, next, previous, play }
    let onStep: (Int) -> Void
    let onCenter: () -> Void
    let onZone: (Zone) -> Void

    @State private var lastAngle: Double?
    @State private var turned = 0.0      // giro acumulado sin gastar
    @State private var total = 0.0       // para distinguir un toque de un giro
    @State private var lastTime = Date()

    private let step = 15.0

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height), hole = side * 0.40
            ZStack {
                Circle().fill(Theme.surface)
                Circle().strokeBorder(Theme.music.opacity(0.35), lineWidth: 2)
                Group {
                    Text("ATRÁS").font(.caption.weight(.semibold)).offset(y: -side * 0.38)
                    Image(systemName: "forward.end.fill").offset(x: side * 0.37)
                    Image(systemName: "backward.end.fill").offset(x: -side * 0.37)
                    Image(systemName: "playpause.fill").offset(y: side * 0.37)
                }
                .foregroundColor(Theme.soft).allowsHitTesting(false).accessibilityHidden(true)
            }
            .contentShape(Circle())
            .gesture(drag(center: CGPoint(x: side / 2, y: side / 2), hole: hole / 2))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Rueda")
            .accessibilityHint("Desliza arriba o abajo para moverte")
            .accessibilityAdjustableAction { onStep($0 == .increment ? 1 : -1) }
            .accessibilityAction(named: "Atrás") { onZone(.back) }
            .accessibilityAction(named: "Siguiente canción") { onZone(.next) }
            .accessibilityAction(named: "Canción anterior") { onZone(.previous) }
            .accessibilityAction(named: "Reproducir o pausar") { onZone(.play) }
            .overlay(
                Button(action: onCenter) { Circle().fill(Theme.ink).overlay(Text("OK").font(.headline).foregroundColor(Theme.music)) }
                    .frame(width: hole, height: hole).accessibilityLabel("Elegir")
            )
        }
    }

    private func drag(center: CGPoint, hole: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let dx = value.location.x - center.x, dy = value.location.y - center.y
                // Cerca del centro el ángulo salta mucho: se ignora.
                guard hypot(dx, dy) > hole * 0.8 else { lastAngle = nil; return }
                let angle = atan2(dy, dx) * 180 / .pi
                defer { lastAngle = angle }
                guard let last = lastAngle else { return }
                var delta = angle - last
                if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
                total += abs(delta)
                turned += delta
                let steps = Int(turned / step)
                guard steps != 0 else { return }
                turned -= Double(steps) * step
                // Girando deprisa avanza más: así se recorren listas largas.
                let speed = Double(abs(steps)) * step / max(Date().timeIntervalSince(lastTime), 0.01)
                lastTime = Date()
                onStep(steps * (speed > 900 ? 5 : speed > 500 ? 2 : 1))
            }
            .onEnded { value in
                if total < 8, hypot(value.translation.width, value.translation.height) < 10 {
                    let dx = value.location.x - center.x, dy = value.location.y - center.y
                    onZone(abs(dx) > abs(dy) ? (dx > 0 ? .next : .previous) : (dy > 0 ? .play : .back))
                }
                lastAngle = nil
                turned = 0
                total = 0
            }
    }
}
