import AVFoundation
import SwiftUI

struct Channel: Decodable, Identifiable {
    let id: String
    let name: String
    let online: Bool?
    let paused: Bool?
    let running: Bool?
    let step: String?
    let week_views: Int?
    let prev_views: Int?
    let yt_subs: Int?
    let tt_followers: Int?
    let review: Int?
    let queue: Int?
    let borradores: Int?
    let errors: Int?
    let last_error: String?

    var state: String {
        if paused == true { return "En pausa" }
        if online != true { return "Apagado" }
        if running == true { return step.flatMap { $0.isEmpty ? nil : $0 } ?? "Trabajando" }
        return "Encendido"
    }
    var color: Color { online != true ? Theme.soft : (errors ?? 0) > 0 ? .red : running == true ? Theme.video : Theme.music }
}

struct Clip: Decodable, Identifiable, Equatable {
    let cid: String
    let channel: String
    let id: String
    let title: String
    let caption: String?
    let duration: Double?
    let when: String?
    let video: String
    let thumb: String

    var key: String { cid + "/" + id }
    var date: String {
        let iso = ISO8601DateFormatter()
        let plain = (when ?? "").replacingOccurrences(of: "\\.\\d+", with: "", options: .regularExpression)
        guard let d = iso.date(from: plain) ?? iso.date(from: plain + "Z") else { return "" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.setLocalizedDateFormatFromTemplate("EEEdMMMHHmm")
        return f.string(from: d)
    }
}

enum ClipKind: String {
    case review = "revisar", scheduled = "programados", drafts = "borradores"
    var title: String {
        switch self {
        case .review: return "Por revisar"
        case .scheduled: return "Programados"
        case .drafts: return "Borradores de TikTok"
        }
    }
}

@MainActor
final class Studio: ObservableObject {
    @Published private(set) var channels: [Channel] = []
    @Published private(set) var error: String?
    @Published private(set) var updated: Date?

    func load() async {
        do {
            channels = try await PC.get("/clipazos/resumen")
            error = nil
            updated = Date()
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription }
        }
    }

    func sum(_ key: KeyPath<Channel, Int?>) -> Int { channels.reduce(0) { $0 + ($1[keyPath: key] ?? 0) } }
    /// Sin ningún dato no es lo mismo que cero.
    var weekViews: String {
        let known = channels.compactMap(\.week_views)
        return known.isEmpty ? "sin dato" : "\(known.reduce(0, +))"
    }
}

struct ClipsHome: View {
    @StateObject private var studio = Studio()
    @AppStorage("pcAddress") private var address = ""
    @AppStorage("pcCode") private var code = ""
    @State private var desk = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                if address.isEmpty || code.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Conecta con tu PC").font(.headline)
                        PCFields().textFieldStyle(.roundedBorder).foregroundColor(Theme.video)
                    }
                    .card()
                } else {
                    link(.review, studio.sum(\.review), "Mira, aprueba o déjalo para luego", main: true)
                    link(.scheduled, studio.sum(\.queue), "Lo que va a salir", main: false)
                    link(.drafts, studio.sum(\.borradores), "Publícalos en TikTok y táchalos aquí", main: false)
                    if let error = studio.error { Label(error, systemImage: "wifi.exclamationmark").font(.footnote).foregroundColor(Theme.video).card() }
                    ForEach(studio.channels) { ChannelRow(channel: $0) }
                }
            }
            .padding(12)
        }
        .buttonStyle(.plain)
        .inkBackground()
        .navigationTitle("Clipazos").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button { Task { await studio.load() } } label: { Image(systemName: "arrow.clockwise") }.accessibilityLabel("Actualizar")
                Button { desk = true } label: { Image(systemName: "rectangle.on.rectangle") }.accessibilityLabel("Panel de mesa")
            }
        }
        .task(id: address + code) { if PC.ready { await studio.load() } }
        .fullScreenCover(isPresented: $desk) { DeskPanel(studio: studio).preferredColorScheme(.dark).foregroundColor(Theme.text) }
    }

    private func link(_ kind: ClipKind, _ count: Int, _ text: String, main: Bool) -> some View {
        NavigationLink { ClipList(kind: kind) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(kind.title).font(.headline)
                    Text(text).font(.footnote).opacity(0.75)
                }
                Spacer()
                Text(studio.updated == nil ? "–" : "\(count)").font(.title2.weight(.bold).monospacedDigit())
            }
            .foregroundColor(main ? Theme.ink : Theme.text)
            .padding(12).background(main ? Theme.video : Theme.surface).cornerRadius(12)
        }
    }
}

struct ChannelRow: View {
    let channel: Channel
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Circle().fill(channel.color).frame(width: 8, height: 8)
                Text(channel.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                Spacer()
                Text(channel.week_views.map { "\($0) visitas/sem" } ?? "sin dato").font(.footnote.monospacedDigit()).foregroundColor(Theme.soft)
            }
            Text(channel.state).font(.footnote).foregroundColor(Theme.soft).lineLimit(1)
            if let n = channel.errors, n > 0 { Text("\(n) errores hoy: \(channel.last_error ?? "")").font(.footnote).foregroundColor(.red).lineLimit(2) }
        }
        .card()
    }
}

/// Para dejar el iPod cargando en la mesa.
struct DeskPanel: View {
    @ObservedObject var studio: Studio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(context.date, style: .time).font(.system(size: 54, weight: .semibold, design: .rounded).monospacedDigit())
                }
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel("Cerrar")
            }
            HStack(spacing: 10) {
                number(studio.weekViews, "visitas 7 días")
                number("\(studio.sum(\.review))", "por revisar")
                number("\(studio.sum(\.queue))", "programados")
            }
            ScrollView {
                VStack(spacing: 8) { ForEach(studio.channels.filter { $0.paused != true }) { ChannelRow(channel: $0) } }
            }
            if let error = studio.error { Text(error).font(.footnote).foregroundColor(Theme.video) }
            else if let date = studio.updated { Text("Actualizado a las \(date, style: .time)").font(.caption).foregroundColor(Theme.soft) }
        }
        .padding(14).inkBackground()
        .task {
            while !Task.isCancelled {
                await studio.load()
                try? await Task.sleep(nanoseconds: 60_000_000_000)
            }
        }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func number(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.title3.weight(.bold).monospacedDigit()).foregroundColor(Theme.video).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption2).foregroundColor(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
        }
        .card()
    }
}

struct ClipList: View {
    let kind: ClipKind
    @State private var clips: [Clip]?
    @State private var error: String?
    @State private var opened: Int?
    @State private var pending: Clip?

    var body: some View {
        List {
            ForEach(Array((clips ?? []).enumerated()), id: \.element.key) { i, clip in
                Button { opened = i } label: {
                    HStack(spacing: 10) {
                        AsyncImage(url: PC.url(clip.thumb)) { $0.resizable().scaledToFill() } placeholder: { Theme.surface }
                            .frame(width: 48, height: 84).clipped().cornerRadius(6)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(clip.title).font(.callout).lineLimit(2)
                            Text("\(clip.channel) · \(clock(clip.duration ?? 0))").font(.footnote).foregroundColor(Theme.soft).lineLimit(1)
                            if kind == .scheduled { Text(clip.date).font(.footnote).foregroundColor(Theme.video) }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).listRowBackground(Theme.ink)
                .swipeActions(allowsFullSwipe: false) {
                    if kind == .drafts { Button("Ya publicado") { pending = clip }.tint(Theme.video) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if let error = error { Empty(icon: "wifi.exclamationmark", text: error) }
            else if clips == nil { ProgressView() }
            else if clips?.isEmpty == true { Empty(icon: "checkmark.circle", text: "Todo al día.") }
        }
        .inkBackground()
        .navigationTitle(kind.title).navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("¿Ya lo has publicado en TikTok?", isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
                            titleVisibility: .visible, presenting: pending) { clip in
            Button("Sí, táchalo") { Task { await markPublished(clip) } }
        } message: { Text("«\($0.title)». Esto solo lo tacha de la lista: no publica nada.") }
        .fullScreenCover(isPresented: Binding(get: { opened != nil }, set: { if !$0 { opened = nil } }), onDismiss: { Task { await load() } }) {
            Reviewer(kind: kind, clips: clips ?? [], index: opened ?? 0).preferredColorScheme(.dark).foregroundColor(Theme.text)
        }
    }

    private func load() async {
        do {
            clips = try await PC.get("/clipazos/\(kind.rawValue)")
            error = nil
        } catch {
            if !Task.isCancelled, (error as? URLError)?.code != .cancelled { self.error = error.localizedDescription }
        }
    }

    private func markPublished(_ clip: Clip) async {
        do {
            try await PC.post("/clipazos/tiktok", ["cid": clip.cid, "id": clip.id, "publicado": true])
            clips?.removeAll { $0.key == clip.key }
        } catch { self.error = error.localizedDescription }
    }
}

/// Un único reproductor para todos los vídeos: crear uno por vídeo llena la memoria.
@MainActor
final class ClipPlayer: ObservableObject {
    let player = AVPlayer()
    @Published private(set) var paused = false
    @Published private(set) var failed = false
    private var end: NSObjectProtocol?
    private var status: NSKeyValueObservation?

    func show(_ url: URL?) {
        clean()
        failed = url == nil
        guard let url = url else { return }
        let item = AVPlayerItem(url: url)
        status = item.observe(\.status) { [weak self] item, _ in
            let bad = item.status == .failed
            Task { @MainActor in if bad { self?.failed = true } }
        }
        end = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                await self?.player.seek(to: .zero)
                self?.player.play()
            }
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        player.replaceCurrentItem(with: item)
        player.play()
        paused = false
    }

    func toggle() {
        paused.toggle()
        paused ? player.pause() : player.play()
    }

    func clean() {
        player.pause()
        if let end = end { NotificationCenter.default.removeObserver(end) }
        end = nil
        status = nil
        player.replaceCurrentItem(with: nil)
    }
}

struct VideoLayer: UIViewRepresentable {
    let player: AVPlayer

    final class Box: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Box {
        let view = Box()
        (view.layer as? AVPlayerLayer)?.player = player
        (view.layer as? AVPlayerLayer)?.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: Box, context: Context) {}
}

struct Reviewer: View {
    @EnvironmentObject var music: Player
    @Environment(\.dismiss) private var dismiss
    @StateObject private var video = ClipPlayer()
    let kind: ClipKind
    @State var clips: [Clip]
    @State var index: Int
    @State private var asking = false
    @State private var busy = false
    @State private var showText = false
    @State private var message: String?

    private var clip: Clip? { clips.indices.contains(index) ? clips[index] : nil }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoLayer(player: video.player).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { video.toggle() }
                // Deslizar solo cambia de vídeo: nunca aprueba nada.
                .gesture(DragGesture(minimumDistance: 30).onEnded { v in
                    if abs(v.translation.height) > abs(v.translation.width) { move(v.translation.height < 0 ? 1 : -1) }
                })
                .accessibilityLabel("Vídeo").accessibilityAction(named: "Siguiente") { move(1) }.accessibilityAction(named: "Anterior") { move(-1) }
            if video.failed { Empty(icon: "exclamationmark.triangle", text: "No se puede reproducir este vídeo.") }
            else if video.paused { Image(systemName: "play.fill").font(.system(size: 50)).opacity(0.8).allowsHitTesting(false) }
            VStack(spacing: 8) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").frame(width: 44, height: 44) }.accessibilityLabel("Cerrar")
                    Spacer()
                    Text(clips.isEmpty ? "" : "\(index + 1) de \(clips.count)").font(.footnote.monospacedDigit())
                    Spacer()
                    Button { showText.toggle() } label: { Image(systemName: "text.alignleft").frame(width: 44, height: 44) }.accessibilityLabel("Ver descripción")
                }
                Spacer()
                if let clip = clip { info(clip) }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
        }
        .onAppear {
            music.pause()
            show()
        }
        .onDisappear { video.clean() }
        .confirmationDialog(question, isPresented: $asking, titleVisibility: .visible, presenting: clip) { clip in
            Button(kind == .review ? "Aprobar" : kind == .scheduled ? "Retener" : "Sí, táchalo", role: kind == .scheduled ? .destructive : nil) { act(clip) }
        } message: { Text("\($0.channel): «\($0.title)»") }
        .alert("Clipazos", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("Vale", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private var question: String {
        switch kind {
        case .review: return "¿Aprobarlo? Se publicará solo en el próximo hueco del canal."
        case .scheduled: return "¿Retenerlo? Se le quita la fecha y vuelve a Por revisar."
        case .drafts: return "¿Ya lo has publicado en TikTok? Esto solo lo tacha."
        }
    }

    private func info(_ clip: Clip) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(clip.channel + (kind == .scheduled ? " · sale \(clip.date)" : "")).font(.footnote).foregroundColor(Theme.video)
            Text(clip.title).font(.headline).lineLimit(showText ? nil : 2)
            if showText { ScrollView { Text(clip.caption ?? "").font(.footnote).frame(maxWidth: .infinity, alignment: .leading) }.frame(maxHeight: 160) }
            HStack(spacing: 10) {
                Button { move(1) } label: { Text("Luego").frame(maxWidth: .infinity, minHeight: 44).background(Theme.surface).cornerRadius(10) }
                Button { asking = true } label: {
                    Text(busy ? "Enviando…" : kind == .review ? "Aprobar" : kind == .scheduled ? "Retener" : "Ya publicado")
                        .font(.headline).foregroundColor(Theme.ink).frame(maxWidth: .infinity, minHeight: 44).background(Theme.video).cornerRadius(10)
                }
                .disabled(busy)
            }
        }
        .padding(12).background(Theme.ink.opacity(0.85)).cornerRadius(12)
    }

    private func show() { if let clip = clip { video.show(PC.url(clip.video)) } }

    private func move(_ by: Int) {
        guard !busy else { return }
        guard clips.indices.contains(index + by) else { if by > 0 { dismiss() }; return }
        index += by
        show()
    }

    private func act(_ clip: Clip) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let path = kind == .review ? "aprobar" : kind == .scheduled ? "retener" : "tiktok"
                var body: [String: Any] = ["cid": clip.cid, "id": clip.id]
                if kind == .drafts { body["publicado"] = true }
                try await PC.post("/clipazos/\(path)", body)
                clips.removeAll { $0.key == clip.key }
                if clips.isEmpty { dismiss(); return }
                index = min(index, clips.count - 1)
                show()
            } catch { message = error.localizedDescription }
        }
    }
}
