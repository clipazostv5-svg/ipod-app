import AVFoundation
import Combine
import SwiftUI

/// Ver los vídeos nuevos uno a uno y decidir. Las órdenes las cumple Clipazos en el PC.
@MainActor
final class Review: ObservableObject {
    @Published private(set) var queue: [Panel.Pending]
    @Published private(set) var index = 0
    @Published private(set) var busy = false
    @Published private(set) var approved: Panel.Pending?    // el último, por si hay que deshacer
    @Published private(set) var message: String?
    @Published var error: String?
    @Published private(set) var broken = false
    @Published private(set) var loading = false
    @Published var paused = false { didSet { paused ? player.pause() : player.play() } }
    let player = AVPlayer()
    private var watching: Set<AnyCancellable> = []

    init(_ videos: [Panel.Pending]) { queue = videos }

    var current: Panel.Pending? { queue.indices.contains(index) ? queue[index] : nil }

    func show() {
        watching = []
        broken = false; loading = false
        let item = current.flatMap { PC.url($0.video) }.map(AVPlayerItem.init(url:))
        player.replaceCurrentItem(with: item)
        guard let item = item else { return }
        item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self] in self?.broken = $0 == .failed }.store(in: &watching)
        player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.loading = $0 == .waitingToPlayAtSpecifiedRate }.store(in: &watching)
        NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item).receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.player.seek(to: .zero); self?.player.play() }.store(in: &watching)   // en bucle, como en TikTok
        paused = false
    }

    func skip() {
        approved = nil; message = nil
        index += 1
        show()
    }

    func again() { index = 0; approved = nil; message = nil; show() }

    func approve(at date: Date? = nil) async {
        guard let video = current else { return }
        guard await order("aprobar", video, date) else { return }
        approved = video
        message = date.map { "Aprobado. Sale \(Review.words($0))." } ?? "Aprobado. Sale en el próximo hueco libre."
        queue.remove(at: index)
        show()
    }

    func undo() async {
        guard let video = approved, await order("deshacer", video) else { return }
        approved = nil; message = nil
        queue.insert(video, at: min(index, queue.count))
        show()
    }

    func delete() async {
        guard let video = current, await order("borrar", video) else { return }
        approved = nil; message = "Vídeo borrado."
        queue.remove(at: index)
        show()
    }

    private func order(_ name: String, _ video: Panel.Pending, _ date: Date? = nil) async -> Bool {
        guard !busy else { return false }
        busy = true
        defer { busy = false }
        var body = ["cid": video.cid, "id": video.id]
        if let date = date { body["cuando"] = ISO8601DateFormatter().string(from: date) }
        do {
            try await PC.order("/clipazos/\(name)", body)
            return true
        } catch {
            self.error = error.localizedDescription
            return false
        }
    }

    private static func words(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEE d 'de' MMMM 'a las' HH:mm"
        return "el " + f.string(from: date)
    }
}

struct ReviewView: View {
    @StateObject private var review: Review
    @EnvironmentObject private var music: Player
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var deleting = false
    @State private var date = Date()

    init(videos: [Panel.Pending]) { _review = StateObject(wrappedValue: Review(videos)) }

    var body: some View {
        Group { if let video = review.current { page(video) } else { finished.padding(.horizontal, 16).padding(.bottom, 12) } }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ink.ignoresSafeArea())
        .foregroundColor(Theme.text)
        .preferredColorScheme(.dark)
        .buttonStyle(Press())
        .onAppear {
            if music.isPlaying { music.pause() }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            review.show()
        }
        .onDisappear { review.player.replaceCurrentItem(with: nil) }
        .sheet(isPresented: $picking) { picker }
        .confirmationDialog("¿Borrar este vídeo?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Borrar para siempre", role: .destructive) { Task { await review.delete() } }
            Button("Cancelar", role: .cancel) {}
        } message: { Text("Se borra también del PC y no se puede recuperar.") }
        .alert("No se ha podido", isPresented: Binding(get: { review.error != nil }, set: { if !$0 { review.error = nil } })) {
            Button("Vale", role: .cancel) {}
        } message: { Text(review.error ?? "") }
    }

    /// El vídeo entero, sin recortar ni tapar, y debajo la decisión.
    private func page(_ video: Panel.Pending) -> some View {
        VStack(spacing: 0) {
            screen
                .overlay(alignment: .top) { header.padding(.horizontal, 16).padding(.top, 8) }
                .overlay(alignment: .bottom) {
                    VStack(alignment: .trailing, spacing: 12) {
                        side("Luego", "Luego", "arrow.right") { review.skip() }
                        side("Día", "Elegir día", "calendar") { date = Date().addingTimeInterval(86400); picking = true }
                        side("Borrar", "Borrar", "trash") { deleting = true }
                        banner
                    }
                    .frame(maxWidth: .infinity, alignment: .trailing).padding(10)
                }
            VStack(alignment: .leading, spacing: 10) {
                VideoBar(player: review.player)
                VStack(alignment: .leading, spacing: 2) {
                    Text(video.titulo).font(.headline).lineLimit(2).minimumScaleFactor(0.8)
                    Text(video.canal).font(.subheadline).foregroundColor(Theme.soft).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
                Button { Task { await review.approve() } } label: {
                    Group { if review.busy { ProgressView().tint(Theme.ink) } else { Label("Aprobar", systemImage: "checkmark") } }
                        .font(.title3.weight(.bold)).foregroundColor(Theme.ink).frame(maxWidth: .infinity, minHeight: 54)
                        .background(Theme.music).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .disabled(review.busy)
    }

    private var header: some View {
        HStack {
            Text("\(review.index + 1) de \(review.queue.count)").font(.subheadline.weight(.bold).monospacedDigit())
                .padding(.horizontal, 14).frame(minHeight: 36).background(Theme.surface.opacity(0.92)).clipShape(Capsule())
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44).background(Theme.surface.opacity(0.92)).clipShape(Circle()).overlay(Circle().strokeBorder(Color.white.opacity(0.18))) }
                .accessibilityLabel("Cerrar")
        }
    }

    /// Al tocar el vídeo, se para o sigue.
    private var screen: some View {
        Button { review.paused.toggle() } label: {
            ZStack {
                VideoSurface(player: review.player)
                if review.broken { Label("No se puede cargar este vídeo", systemImage: "wifi.exclamationmark").font(.subheadline).padding(20) }
                else if review.paused { Image(systemName: "play.fill").font(.system(size: 34)).frame(width: 80, height: 80).background(Theme.ink.opacity(0.6)).clipShape(Circle()) }
                else if review.loading { ProgressView().tint(.white) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(review.paused ? "Seguir el vídeo" : "Parar el vídeo")
    }

    /// Lo que acaba de pasar, con marcha atrás.
    @ViewBuilder private var banner: some View {
        if let message = review.message {
            HStack(spacing: 10) {
                Text(message).font(.footnote).lineLimit(2)
                Spacer(minLength: 0)
                if review.approved != nil { Button("Deshacer") { Task { await review.undo() } }.font(.footnote.weight(.bold)).foregroundColor(Theme.music).frame(minHeight: 44) }
            }
            .padding(.horizontal, 14).frame(minHeight: 44).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func side(_ text: String, _ label: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.body.weight(.semibold)).frame(width: 48, height: 48).background(Theme.surface.opacity(0.92)).clipShape(Circle()).overlay(Circle().strokeBorder(Color.white.opacity(0.18)))
                Text(text).font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 1).background(Theme.surface.opacity(0.92)).clipShape(Capsule())
            }
            .frame(width: 56)
        }
        .accessibilityLabel(label)
    }

    private var finished: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 64)).foregroundColor(Theme.music).accessibilityHidden(true)
            Text(review.queue.isEmpty ? "Todo al día" : "Has llegado al final").font(.title2.weight(.bold))
            if !review.queue.isEmpty { Text(review.queue.count == 1 ? "Has dejado 1 vídeo para luego." : "Has dejado \(review.queue.count) vídeos para luego.").foregroundColor(Theme.soft) }
            banner
            Spacer()
            if !review.queue.isEmpty { wide("Verlos otra vez", Theme.surface, Theme.text) { review.again() } }
            wide("Terminar", Theme.music, Theme.ink) { dismiss() }
        }
        .disabled(review.busy)
    }

    private func wide(_ text: String, _ color: Color, _ ink: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.headline).foregroundColor(ink).frame(maxWidth: .infinity, minHeight: 52).background(color).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var picker: some View {
        NavigationView {
            VStack(spacing: 20) {
                DatePicker("Cuándo sale", selection: $date, in: Date().addingTimeInterval(20 * 60)...Date().addingTimeInterval(59 * 86400))
                    .datePickerStyle(.wheel).labelsHidden()
                wide("Aprobar para ese día", Theme.music, Theme.ink) { picking = false; Task { await review.approve(at: date) } }
                Spacer()
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.ink.ignoresSafeArea())
            .navigationTitle("¿Cuándo sale?").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { picking = false } } }
        }
        .navigationViewStyle(.stack)
        .environment(\.locale, Locale(identifier: "es_ES"))
        .preferredColorScheme(.dark)
    }
}

/// El vídeo sin los mandos del sistema, que taparían los botones.
struct VideoSurface: UIViewRepresentable {
    let player: AVPlayer

    final class Surface: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.isUserInteractionEnabled = false
        (view.layer as? AVPlayerLayer)?.player = player
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
}

/// Por dónde va el vídeo. Se arrastra para ir a otro punto.
struct VideoBar: View {
    let player: AVPlayer
    @GestureState private var finger: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            GeometryReader { g in
                let width = max(g.size.width, 1)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.2)).frame(height: finger == nil ? 3 : 7)
                    Capsule().fill(Color.white).frame(width: width * CGFloat(finger ?? done), height: finger == nil ? 3 : 7)
                }
                .frame(width: width, height: g.size.height)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($finger) { value, state, _ in state = part(value.location.x, width) }
                    .onEnded { player.seek(to: CMTime(seconds: part($0.location.x, width) * total, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) })
            }
        }
        .frame(height: 28)
        .accessibilityHidden(true)
    }

    private var total: Double {
        let seconds = player.currentItem?.duration.seconds ?? 0
        return seconds.isFinite ? seconds : 0
    }
    private var done: Double { total > 0 ? min(max(player.currentTime().seconds / total, 0), 1) : 0 }
    private func part(_ x: CGFloat, _ width: CGFloat) -> Double { Double(min(max(x / width, 0), 1)) }
}

#if DEBUG
struct ReviewPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        Group { if let videos = studio.panel?.pendientes { ReviewView(videos: videos) } else { Theme.ink } }.task { await studio.load() }
    }
}
#endif
