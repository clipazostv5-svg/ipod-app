import AVKit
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
    let player = AVPlayer()

    init(_ videos: [Panel.Pending]) { queue = videos }

    var current: Panel.Pending? { queue.indices.contains(index) ? queue[index] : nil }

    func show() {
        player.replaceCurrentItem(with: current.flatMap { PC.url($0.video) }.map(AVPlayerItem.init(url:)))
        if current != nil { player.play() }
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
        VStack(spacing: 14) {
            header
            if let video = review.current { page(video) } else { finished }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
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

    private var header: some View {
        HStack {
            Text(review.current == nil ? "Por aprobar" : "\(review.index + 1) de \(review.queue.count)").font(.headline.monospacedDigit())
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark").font(.body.weight(.semibold)).frame(width: 44, height: 44).background(Theme.surface).clipShape(Circle()) }
                .accessibilityLabel("Cerrar")
        }
        .padding(.top, 8)
    }

    private func page(_ video: Panel.Pending) -> some View {
        VStack(spacing: 14) {
            VideoPlayer(player: review.player)
                .aspectRatio(9 / 16, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            VStack(spacing: 3) {
                Text(video.titulo).font(.headline).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                Text(video.canal).font(.subheadline).foregroundColor(Theme.soft).lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            banner
            Button { Task { await review.approve() } } label: {
                Group { if review.busy { ProgressView().tint(Theme.ink) } else { Label("Aprobar", systemImage: "checkmark") } }
                    .font(.title3.weight(.bold)).foregroundColor(Theme.ink).frame(maxWidth: .infinity, minHeight: 56)
                    .background(Theme.music).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            HStack(spacing: 10) {
                small("Elegir día", "calendar") { date = Date().addingTimeInterval(86400); picking = true }
                small("Luego", "arrow.right") { review.skip() }
                small("Borrar", "trash") { deleting = true }
            }
        }
        .disabled(review.busy)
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

    private func small(_ text: String, _ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.body.weight(.semibold)).frame(height: 20)
                Text(text).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 54).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel(text)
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

#if DEBUG
struct ReviewPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        Group { if let videos = studio.panel?.pendientes { ReviewView(videos: videos) } else { Theme.ink } }.task { await studio.load() }
    }
}
#endif
