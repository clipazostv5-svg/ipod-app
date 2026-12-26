import SwiftUI

struct Panel: Decodable {
    struct Day: Decodable, Identifiable {
        let dia: String
        var visitas: Int?       // nil = sin dato
        var id: String { dia }
    }
    struct Channel: Decodable, Identifiable {
        let id: String
        let name: String
        let online: Bool?
        let paused: Bool?
        let running: Bool?
        var week_views: Int?
        var prev_views: Int?
        let yt_subs: Int?
        let tt_followers: Int?
        let errors: Int?
        var dias: [Day]
        var old: Bool?          // no viene del PC: true = guardado de otra vez

        /// Cómo está, dicho para cualquiera.
        var plainState: String {
            if paused == true { return "En pausa" }
            if old == true { return "Sin conexión con el PC" }
            if online != true { return "Apagado en el PC" }
            return running == true ? "Haciendo un vídeo" : "En marcha"
        }
        var hasData: Bool { dias.contains { $0.visitas != nil } }
    }
    struct Video: Decodable, Identifiable {
        let cid: String
        let id: String
        let titulo: String
        let dia: String
        let hora: String
        var visitas: Int?
        let foto: String
        var key: String { cid + "/" + id }
    }
    let hoy: String
    var canales: [Channel]
    var videos: [Video]
    let proximos: [Video]
    /// Un vídeo terminado que espera el sí de una persona.
    struct Pending: Decodable, Identifiable {
        let cid: String
        let id: String
        let titulo: String
        let canal: String
        let foto: String
        let video: String
    }
    let pendientes: [Pending]?
    let cola: [Video]?          // aprobados que aún no tienen hora

    /// Datos guardados de otra vez, porque ahora no se llega al PC.
    var old: Bool { canales.first?.old == true }
    func aged() -> Panel {
        var copy = self
        for i in copy.canales.indices { copy.canales[i].old = true }
        return copy
    }
    /// Lo próximo que aún no ha salido, aunque los datos sean viejos.
    var next: Video? { proximos.first { "\($0.dia) \($0.hora)" > isoNow("yyyy-MM-dd HH:mm") } }

    /// El mismo panel con solo los últimos 7 días en la gráfica, los mismos que suma el total.
    var lastWeek: Panel {
        var copy = self
        for i in copy.canales.indices { copy.canales[i].dias = Array(copy.canales[i].dias.suffix(7)) }
        return copy
    }
    /// «33 % más». Solo si todos los canales con visitas tienen también la semana anterior.
    var change: String? {
        guard canales.allSatisfy({ $0.week_views == nil || $0.prev_views != nil }),
              let now = total(\.week_views), let before = total(\.prev_views), before > 0 else { return nil }
        let percent = Int((Double(now - before) / Double(before) * 100).rounded())
        return percent == 0 ? "igual que la anterior" : "un \(number(abs(percent))) % \(percent > 0 ? "más" : "menos") que la anterior"
    }
    func pending(_ cid: String) -> [Pending] { (pendientes ?? []).filter { $0.cid == cid } }

    /// Colores en orden fijo: cada canal conserva el suyo. Comprobados para daltonismo sobre el fondo de la app.
    private static let colors = [Color(red: 0.224, green: 0.529, blue: 0.898), Color(red: 0.851, green: 0.349, blue: 0.149),
                                 Color(red: 0.098, green: 0.620, blue: 0.439), Color(red: 0.788, green: 0.522, blue: 0.0),
                                 Color(red: 0.835, green: 0.318, blue: 0.506)]
    func color(_ cid: String) -> Color {
        guard let i = canales.firstIndex(where: { $0.id == cid }), i < Panel.colors.count else { return Theme.soft }
        return Panel.colors[i]
    }
    func name(_ cid: String) -> String { canales.first { $0.id == cid }?.name ?? cid }
    /// Sin ningún dato no es lo mismo que cero.
    func total(_ key: KeyPath<Channel, Int?>) -> Int? {
        let known = canales.compactMap { $0[keyPath: key] }
        return known.isEmpty ? nil : known.reduce(0, +)
    }
}

private let decimal: NumberFormatter = {
    let f = NumberFormatter()
    f.locale = Locale(identifier: "es_ES")
    f.numberStyle = .decimal
    return f
}()
func number(_ n: Int?) -> String { n.flatMap { decimal.string(from: NSNumber(value: $0)) } ?? "–" }

func isoNow(_ format: String, _ date: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = format
    return f.string(from: date)
}

func dayName(_ iso: String, short: Bool = false) -> String {
    let read = DateFormatter()
    read.locale = Locale(identifier: "en_US_POSIX")
    read.dateFormat = "yyyy-MM-dd"
    guard let date = read.date(from: iso) else { return iso }
    let write = DateFormatter()
    write.locale = Locale(identifier: "es_ES")
    write.setLocalizedDateFormatFromTemplate(short ? "dMMM" : "EEEEdMMM")
    return write.string(from: date)
}

@MainActor
final class Studio: ObservableObject {
    @Published private(set) var panel: Panel?
    @Published private(set) var error: String?
    @Published private(set) var updated: Date?

    /// El último panel que llegó. Se guarda aquí para poder verlo con el PC apagado.
    private static let saved = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("clipazos.json")

    init() {
        guard let data = try? Data(contentsOf: Studio.saved), let last = try? JSONDecoder().decode(Panel.self, from: data) else { return }
        panel = last.aged()
        updated = (try? FileManager.default.attributesOfItem(atPath: Studio.saved.path))?[.modificationDate] as? Date
    }

    var status: String? {
        guard let date = updated else { return nil }
        let time = isoNow("HH:mm", date), day = isoNow("yyyy-MM-dd", date)
        guard panel?.old == true else { return "Al día a las \(time)" }
        return day == isoNow("yyyy-MM-dd") ? "Datos de hoy a las \(time)" : "Datos del \(dayName(day, short: true)) a las \(time)"
    }

    func load() async {
        do {
            let data = try await PC.data("/clipazos/panel")
            panel = try JSONDecoder().decode(Panel.self, from: data)
            error = nil
            try? FileManager.default.createDirectory(at: Studio.saved.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: Studio.saved, options: .atomic)
            updated = Date()
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code != .cancelled {
                self.error = error.localizedDescription
                panel = panel?.aged()
            }
        }
    }

    /// Mientras la pantalla está a la vista, se pone al día cada minuto.
    func follow() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(nanoseconds: 60_000_000_000)
        }
    }
}

// MARK: Gráfica

/// Barras por día, apiladas por canal. Al tocar un día se ve su detalle.
struct DayBars: View {
    let panel: Panel
    let channels: [Panel.Channel]
    var height: CGFloat = 120
    @State private var picked: Int?

    private var days: [String] { channels.first?.dias.map(\.dia) ?? [] }
    private func views(_ i: Int) -> Int? {
        let known = channels.compactMap { $0.dias.indices.contains(i) ? $0.dias[i].visitas : nil }
        return known.isEmpty ? nil : known.reduce(0, +)
    }

    var body: some View {
        let top = max(1, days.indices.compactMap(views).max() ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            Text(caption).font(.footnote).foregroundColor(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(days.enumerated()), id: \.element) { i, day in
                    bar(i, top).frame(maxWidth: .infinity).frame(height: height, alignment: .bottom)
                        .opacity(picked == nil || picked == i ? 1 : 0.4)
                        .contentShape(Rectangle())
                        .onTapGesture { picked = picked == i ? nil : i }
                        .accessibilityElement()
                        .accessibilityLabel(dayName(day)).accessibilityValue(views(i).map { "\($0) visitas" } ?? "sin datos")
                }
            }
            .overlay(alignment: .bottom) { Color.white.opacity(0.15).frame(height: 1) }
            HStack {
                Text(days.first.map { dayName($0, short: true) } ?? "")
                Spacer()
                Text(days.last == isoNow("yyyy-MM-dd") ? "Hoy" : days.last.map { dayName($0, short: true) } ?? "")
            }
            .font(.caption2).foregroundColor(Theme.soft)
        }
    }

    private var caption: String {
        guard let i = picked, days.indices.contains(i) else { return "Visitas de los vídeos que salieron cada día" }
        return "\(dayName(days[i])): " + (views(i).map { "\(number($0)) visitas" } ?? "sin datos")
    }

    private func bar(_ i: Int, _ top: Int) -> some View {
        let parts = channels.filter { ($0.dias.indices.contains(i) ? $0.dias[i].visitas ?? 0 : 0) > 0 }
        return VStack(spacing: 1) {
            ForEach(parts) { c in
                panel.color(c.id).frame(height: max(2, (height - 8) * CGFloat(c.dias[i].visitas ?? 0) / CGFloat(top)))
            }
        }
        .frame(maxWidth: 28)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

struct Thumb: View {
    let path: String
    var body: some View {
        Color.clear.overlay {
            AsyncImage(url: PC.url(path)) { $0.resizable().scaledToFill() } placeholder: {
                ZStack { Theme.surface; Image(systemName: "film").foregroundColor(Theme.soft) }
            }
        }
        .clipped()
    }
}

extension View {
    func panelCard() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

private struct Reviewing: ViewModifier {
    @Binding var videos: [Panel.Pending]?
    let done: () -> Void
    func body(content: Content) -> some View {
        content.fullScreenCover(isPresented: Binding(get: { videos != nil }, set: { if !$0 { videos = nil } }), onDismiss: done) { ReviewView(videos: videos ?? []) }
    }
}

extension View {
    /// Abre los vídeos por aprobar cuando hay alguno puesto.
    func reviewing(_ videos: Binding<[Panel.Pending]?>, done: @escaping () -> Void) -> some View { modifier(Reviewing(videos: videos, done: done)) }
}

extension Panel.Video {
    var isAhead: Bool { "\(dia) \(hora)" > isoNow("yyyy-MM-dd HH:mm") }
    /// «Hoy a las 20:00», «Mañana a las 14:00» o «Sábado, 2 ene a las 14:00».
    var moment: String {
        let day = dia == isoNow("yyyy-MM-dd") ? "Hoy" : dia == isoNow("yyyy-MM-dd", Date().addingTimeInterval(86400)) ? "Mañana" : dayName(dia)
        return "\(day.prefix(1).uppercased())\(day.dropFirst()) a las \(hora)"
    }
}

// MARK: Pantallas

func toApprove(_ n: Int) -> String { n == 1 ? "1 vídeo por aprobar" : "\(n) vídeos por aprobar" }

/// Una sola pantalla: tus canales, lo que te toca aprobar, cómo va la semana y lo próximo que sale.
struct ClipsHome: View {
    @StateObject private var studio = Studio()
    @AppStorage("pcAddress") private var address = ""
    @AppStorage("pcCode") private var code = ""
    @State private var review: [Panel.Pending]?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Clipazos").font(.system(size: 30, weight: .bold))
                        if let status = studio.status { Text(status).font(.caption).foregroundColor(Theme.soft) }
                    }
                    Spacer()
                    Button { Task { await studio.load() } } label: { Image(systemName: "arrow.clockwise").frame(width: 44, height: 44).background(Theme.surface).clipShape(Circle()) }
                        .accessibilityLabel("Actualizar")
                }
                .padding(.top, 10)
                if address.isEmpty || code.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Conecta con tu PC").font(.headline)
                        PCFields().textFieldStyle(.roundedBorder).foregroundColor(Theme.video)
                    }
                    .panelCard()
                } else {
                    if let error = studio.error { Label(error, systemImage: "wifi.exclamationmark").font(.footnote).foregroundColor(Theme.video).panelCard() }
                    if let panel = studio.panel { content(panel) }
                    else if studio.error == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, 20)
        }
        .buttonStyle(Press())
        .inkBackground()
        .navigationTitle("Clipazos").navigationBarHidden(true)
        .task(id: address + code) { if PC.ready { await studio.follow() } }
        .reviewing($review) { Task { await studio.load() } }
    }

    @ViewBuilder private func content(_ panel: Panel) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 8) {
                ForEach(panel.canales) { channel in
                    NavigationLink { ChannelView(studio: studio, id: channel.id) } label: { ChannelCircle(panel: panel, channel: channel) }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
        }
        .padding(.horizontal, -16)
        ReviewCard(videos: panel.pendientes ?? [], old: panel.old) { review = $0 }
        VStack(spacing: 14) {
            NavigationLink { StatsView(panel: panel) } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(number(panel.total(\.week_views) ?? 0)) visitas").font(.title2.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Text("esta semana" + (panel.change.map { ", \($0)" } ?? "")).font(.subheadline).foregroundColor(Theme.soft)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundColor(Theme.soft).accessibilityHidden(true)
                }
                .contentShape(Rectangle()).accessibilityElement(children: .combine)
            }
            Color.white.opacity(0.1).frame(height: 1)
            next(panel)
        }
        .panelCard()
    }

    @ViewBuilder private func next(_ panel: Panel) -> some View {
        let waiting = panel.cola?.count ?? 0
        if let video = panel.next {
            HStack(spacing: 12) {
                Thumb(path: video.foto).frame(width: 36, height: 54).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Próximo: \(video.moment)").font(.subheadline.weight(.semibold))
                    Text("\(video.titulo) · \(panel.name(video.cid))").font(.footnote).foregroundColor(Theme.soft).lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        } else {
            Text(waiting == 0 ? "No hay ningún vídeo programado." : waiting == 1 ? "1 vídeo aprobado, sale en cuanto haya hueco." : "\(waiting) vídeos aprobados, salen en cuanto haya hueco.")
                .font(.subheadline).foregroundColor(Theme.soft).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct Avatar: View {
    let name: String
    let color: Color
    let size: CGFloat
    var body: some View {
        Text(name.prefix(1).uppercased()).font(.system(size: size * 0.4, weight: .bold)).foregroundColor(.white)
            .frame(width: size, height: size).background(color).clipShape(Circle()).accessibilityHidden(true)
    }
}

/// Un canal, como las historias: el aro y el número dicen que hay algo por aprobar.
struct ChannelCircle: View {
    let panel: Panel
    let channel: Panel.Channel

    var body: some View {
        let waiting = panel.pending(channel.id).count, failed = (channel.errors ?? 0) > 0
        VStack(spacing: 6) {
            Avatar(name: channel.name, color: panel.color(channel.id), size: 50).padding(6)
                .overlay(Circle().strokeBorder(waiting > 0 ? Theme.video : Color.white.opacity(0.15), lineWidth: 3))
                .overlay(alignment: .bottomTrailing) { if waiting > 0 { badge(Text("\(waiting)")) } }
                .overlay(alignment: .topTrailing) { if failed { badge(Text(Image(systemName: "exclamationmark"))) } }
            Text(channel.name).font(.caption).lineLimit(2).multilineTextAlignment(.center)
        }
        .frame(width: 68)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(channel.name + (waiting > 0 ? ", \(toApprove(waiting))" : "") + (failed ? ", con fallos" : ""))
    }

    private func badge(_ text: Text) -> some View {
        text.font(.caption.weight(.bold)).foregroundColor(Theme.ink).padding(.horizontal, 5).frame(minWidth: 22, minHeight: 22).background(Theme.video).clipShape(Capsule())
    }
}

/// Lo único que tiene que hacer una persona: ver los vídeos nuevos y aprobarlos.
struct ReviewCard: View {
    let videos: [Panel.Pending]
    let old: Bool
    let open: ([Panel.Pending]) -> Void

    var body: some View {
        if let first = videos.first {
            Button { open(videos) } label: {
                Thumb(path: first.foto).frame(height: 280)
                    .overlay(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(toApprove(videos.count)).font(.title3.weight(.bold))
                            if old { Text("Enciende el PC para verlos.").font(.subheadline) } else {
                                Label("Ver y aprobar", systemImage: "play.fill").font(.headline).foregroundColor(Theme.ink).frame(maxWidth: .infinity, minHeight: 50)
                                    .background(Theme.video).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                        }
                        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Theme.ink.opacity(0.85))
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .contentShape(Rectangle())
            }
            .disabled(old)
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel(toApprove(videos.count) + (old ? ". Enciende el PC para verlos." : ". Ver y aprobar"))
        } else {
            VStack(spacing: 4) {
                Text("Todo al día").font(.title3.weight(.bold))
                Text("No tienes nada que aprobar.").font(.subheadline).foregroundColor(Theme.soft)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18).panelCard()
        }
    }
}

/// La semana: el total, cada día y cada canal.
struct StatsView: View {
    let panel: Panel

    var body: some View {
        let week = panel.lastWeek, known = week.canales.filter(\.hasData)
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(number(panel.total(\.week_views) ?? 0)).font(.system(size: 48, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                    Text("visitas esta semana").font(.headline)
                    if let change = panel.change { Text(change.prefix(1).uppercased() + change.dropFirst()).font(.subheadline).foregroundColor(Theme.soft) }
                }
                .accessibilityElement(children: .combine)
                if known.isEmpty { Text("Aún no hay visitas de los últimos 7 días.").font(.subheadline).foregroundColor(Theme.soft) } else {
                    DayBars(panel: week, channels: known, height: 170)
                }
                VStack(spacing: 16) {
                    ForEach(panel.canales) { c in
                        HStack(spacing: 12) {
                            Circle().fill(panel.color(c.id)).frame(width: 14, height: 14)
                            Text(c.name).lineLimit(1)
                            Spacer(minLength: 8)
                            Text(number(c.week_views)).fontWeight(.bold).monospacedDigit()
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .panelCard()
            }
            .padding(16)
        }
        .inkBackground()
        .navigationTitle("La semana").navigationBarTitleDisplayMode(.inline)
    }
}

/// Un canal como un perfil: tres cifras y sus vídeos en cuadrícula.
struct ChannelView: View {
    @ObservedObject var studio: Studio
    let id: String
    @State private var review: [Panel.Pending]?
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        if let panel = studio.panel, let channel = panel.canales.first(where: { $0.id == id }) { page(panel, channel) }
    }

    private func page(_ panel: Panel, _ channel: Panel.Channel) -> some View {
        let videos = panel.videos.filter { $0.cid == id }.sorted { ($0.dia, $0.hora) > ($1.dia, $1.hora) }
        let waiting = panel.pending(id)
        return ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 6) {
                    Avatar(name: channel.name, color: panel.color(id), size: 84)
                    Text(channel.plainState).font(.subheadline).foregroundColor(Theme.soft)
                    if let n = channel.errors, n > 0 { Label(n == 1 ? "1 fallo hoy" : "\(n) fallos hoy", systemImage: "exclamationmark.triangle.fill").font(.subheadline).foregroundColor(Theme.video) }
                }
                HStack(alignment: .top, spacing: 8) {
                    figure(channel.week_views, "visitas (7 días)")
                    figure(channel.yt_subs, "en YouTube")
                    figure(channel.tt_followers, "en TikTok")
                }
                .padding(.horizontal, 16)
                if !waiting.isEmpty && !panel.old {
                    Button { review = waiting } label: {
                        Text(waiting.count == 1 ? "Ver y aprobar 1 vídeo" : "Ver y aprobar \(waiting.count) vídeos").font(.headline).foregroundColor(Theme.ink)
                            .frame(maxWidth: .infinity, minHeight: 50).background(Theme.video).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(Press()).padding(.horizontal, 16)
                }
                if videos.isEmpty { Text("Sin vídeos en los últimos 14 días.").font(.subheadline).foregroundColor(Theme.soft).padding(.top, 20) }
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(videos, id: \.key) { video in
                        Color.clear.aspectRatio(3 / 4, contentMode: .fit).overlay(Thumb(path: video.foto)).clipped()
                            .overlay(alignment: .bottomLeading) {
                                Label(number(video.visitas), systemImage: "play.fill").font(.caption.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Theme.ink.opacity(0.7)).clipShape(Capsule()).padding(6)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(video.titulo), \(video.visitas.map { "\($0) visitas" } ?? "sin visitas aún")")
                    }
                }
            }
            .padding(.vertical, 16)
        }
        .inkBackground()
        .navigationTitle(channel.name).navigationBarTitleDisplayMode(.inline)
        .reviewing($review) { Task { await studio.load() } }
    }

    private func figure(_ value: Int?, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(number(value)).font(.title3.weight(.bold))
            Text(label).font(.caption).foregroundColor(Theme.soft)
        }
        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

#if DEBUG
struct StatsPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        NavigationView { if let panel = studio.panel { StatsView(panel: panel) } }.navigationViewStyle(.stack).task { await studio.load() }
    }
}

struct ChannelPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        NavigationView { if let first = studio.panel?.canales.first { ChannelView(studio: studio, id: first.id) } }.navigationViewStyle(.stack).task { await studio.load() }
    }
}
#endif
