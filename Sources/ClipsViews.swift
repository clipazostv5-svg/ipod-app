import SwiftUI

enum Net: String, CaseIterable, Identifiable {
    case all, yt, tt
    var id: String { rawValue }
    var title: String { self == .all ? "Todo" : self == .yt ? "YouTube" : "TikTok" }
    var icon: String { self == .tt ? "music.note" : "play.rectangle.fill" }
}

struct NetPicker: View {
    @Binding var net: Net
    var body: some View {
        Picker("Red", selection: $net) { ForEach(Net.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
    }
}

/// YouTube y TikTok, uno al lado del otro. Al tocar uno se ve solo esa red.
struct NetTiles: View {
    let panel: Panel
    @Binding var net: Net

    var body: some View {
        HStack(spacing: 10) {
            tile(.yt, panel.total(\.yt_subs), "suscriptores")
            tile(.tt, panel.total(\.tt_followers), "seguidores")
        }
    }

    private func tile(_ which: Net, _ fans: Int?, _ word: String) -> some View {
        let views = panel.only(which).total(\.week_views)
        return Button { net = which } label: {
            VStack(alignment: .leading, spacing: 3) {
                Label(which.title, systemImage: which.icon).font(.footnote.weight(.semibold))
                Text(number(views)).font(.system(size: 26, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
                Text(views == nil ? "sin visitas aún" : "visitas esta semana").font(.caption2).foregroundColor(Theme.soft)
                Text("\(number(fans)) \(word)").font(.caption2).foregroundColor(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
            }
            .panelCard()
        }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

struct Panel: Decodable {
    struct Day: Decodable, Identifiable {
        let dia: String
        var visitas: Int?       // nil = sin dato
        var yt: Int? = nil
        var tt: Int? = nil
        var id: String { dia }
    }
    struct Best: Decodable { let titulo: String; let visitas: Int }
    struct Channel: Decodable, Identifiable {
        let id: String
        let name: String
        let online: Bool?
        let paused: Bool?
        let running: Bool?
        let step: String?
        var week_views: Int?
        var prev_views: Int?
        let week_videos: Int?
        let yt_subs: Int?
        let yt_views: Int?
        let tt_followers: Int?
        let tt_likes: Int?
        let tt_al: String?      // cuándo leyó Clipazos los datos de TikTok
        let review: Int?
        let programados: Int?
        let errors: Int?
        var dias: [Day]
        var mejor: Best?
        var old: Bool?          // no viene del PC: true = guardado de otra vez

        var state: String {
            if old == true { return "Último dato" }
            if paused == true { return "En pausa" }
            if online != true { return "Apagado" }
            if running == true { return step.flatMap { $0.isEmpty ? nil : $0 } ?? "Trabajando" }
            return "Encendido"
        }
        /// Aviso cuando los totales no son de ahora. nil = al día.
        func oldNote(_ net: Net) -> String? {
            if net == .tt, let al = tt_al, let date = ISO8601DateFormatter().date(from: al) {
                if old == true { return "Dato del \(dayName(String(al.prefix(10)), short: true)) a las \(al.dropFirst(11).prefix(5))" }
                if online == true, Date().timeIntervalSince(date) < 3600 { return nil }
                return "\(online == true ? "Dato" : "Canal apagado, dato") del \(dayName(String(al.prefix(10)), short: true)) a las \(al.dropFirst(11).prefix(5))"
            }
            return online == true || old == true ? nil : "Canal apagado: último dato guardado"
        }
        var hasData: Bool { dias.contains { $0.visitas != nil } }
    }
    struct Video: Decodable, Identifiable {
        let cid: String
        let id: String
        let titulo: String
        let dia: String
        let hora: String
        let yt: Int?
        let tt: Int?
        var visitas: Int?
        let foto: String
        var key: String { cid + "/" + id }
    }
    let hoy: String
    var canales: [Channel]
    var videos: [Video]
    let proximos: [Video]

    /// Datos guardados de otra vez, porque ahora no se llega al PC.
    var old: Bool { canales.first?.old == true }
    func aged() -> Panel {
        var copy = self
        for i in copy.canales.indices { copy.canales[i].old = true }
        return copy
    }
    /// El día de los datos: «Hoy» solo si de verdad es hoy.
    var dayTitle: String { hoy == isoNow("yyyy-MM-dd") ? "Hoy" : dayName(hoy, short: true) }
    var isToday: Bool { hoy == isoNow("yyyy-MM-dd") }
    /// Lo próximo que aún no ha salido, aunque los datos sean viejos.
    var next: Video? { proximos.first { "\($0.dia) \($0.hora)" > isoNow("yyyy-MM-dd HH:mm") } }

    /// El mismo panel contando solo una red. La semana son los últimos 7 días, como en Clipazos.
    func only(_ net: Net) -> Panel {
        guard net != .all else { return self }
        var copy = self
        for i in copy.videos.indices { copy.videos[i].visitas = net == .yt ? videos[i].yt : videos[i].tt }
        for i in copy.canales.indices {
            for d in copy.canales[i].dias.indices { copy.canales[i].dias[d].visitas = net == .yt ? canales[i].dias[d].yt : canales[i].dias[d].tt }
            let week = copy.canales[i].dias.suffix(7).compactMap(\.visitas)
            copy.canales[i].week_views = week.isEmpty ? nil : week.reduce(0, +)
            copy.canales[i].prev_views = nil
            copy.canales[i].mejor = nil
        }
        return copy
    }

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
private func number(_ n: Int?) -> String { n.flatMap { decimal.string(from: NSNumber(value: $0)) } ?? "–" }

private func isoNow(_ format: String, _ date: Date = Date()) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = format
    return f.string(from: date)
}

private func dayName(_ iso: String, short: Bool = false) -> String {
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

// MARK: Gráficas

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
        .frame(maxWidth: 16)
        .clipShape(RoundedRectangle(cornerRadius: 3))
    }
}

/// Vídeos ordenados por visitas, con su barra.
struct Ranking: View {
    let panel: Panel
    let videos: [Panel.Video]

    var body: some View {
        let list = Array(videos.filter { $0.visitas != nil }.sorted { $0.visitas! > $1.visitas! }.prefix(6))
        let top = CGFloat(max(1, list.first?.visitas ?? 1))
        VStack(spacing: 12) {
            if list.isEmpty { Text("Todavía no hay visitas que comparar.").font(.footnote).foregroundColor(Theme.soft).frame(maxWidth: .infinity, alignment: .leading) }
            ForEach(list, id: \.key) { video in
                HStack(spacing: 10) {
                    Thumb(path: video.foto).frame(width: 34, height: 60).clipShape(RoundedRectangle(cornerRadius: 6))
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(video.titulo).font(.footnote).lineLimit(1)
                            Spacer(minLength: 6)
                            Text(number(video.visitas)).font(.footnote.weight(.bold).monospacedDigit())
                        }
                        GeometryReader { g in
                            RoundedRectangle(cornerRadius: 3).fill(panel.color(video.cid))
                                .frame(width: max(3, g.size.width * CGFloat(video.visitas ?? 0) / top))
                        }
                        .frame(height: 8)
                        Text("\(panel.name(video.cid)) · \(dayName(video.dia, short: true))").font(.caption2).foregroundColor(Theme.soft).lineLimit(1)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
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

struct Trend: View {
    let now: Int?
    let before: Int?
    var body: some View {
        if let now = now, let before = before, before > 0 {
            let change = Int((Double(now - before) / Double(before) * 100).rounded())
            Label("\(abs(change)) %", systemImage: change >= 0 ? "arrow.up.right" : "arrow.down.right")
                .font(.footnote.weight(.bold)).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 4)
                .background(Color.white.opacity(0.1)).clipShape(Capsule())
                .accessibilityLabel(change >= 0 ? "Sube un \(change) por ciento" : "Baja un \(-change) por ciento")
        }
    }
}

// MARK: Pantallas

struct ClipsHome: View {
    @StateObject private var studio = Studio()
    @AppStorage("pcAddress") private var address = ""
    @AppStorage("pcCode") private var code = ""
    @AppStorage("clipsNet") private var net = Net.all
    @State private var desk = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Clipazos").font(.system(size: 30, weight: .bold))
                        if let status = studio.status { Text(status).font(.caption).foregroundColor(Theme.soft) }
                    }
                    Spacer()
                    round("arrow.clockwise", "Actualizar") { Task { await studio.load() } }
                    round("clock", "Reloj de mesa") { desk = true }.disabled(studio.panel == nil)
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
            .padding(.horizontal, 14).padding(.bottom, 20)
        }
        .buttonStyle(Press())
        .background(LinearGradient(colors: [Theme.video.opacity(0.14), Theme.ink], startPoint: .top, endPoint: .center).background(Theme.ink).ignoresSafeArea())
        .navigationTitle("Clipazos").navigationBarHidden(true)
        .task(id: address + code) { if PC.ready { await studio.follow() } }
        .fullScreenCover(isPresented: $desk) { DeskPanel(studio: studio).preferredColorScheme(.dark).foregroundColor(Theme.text) }
    }

    @ViewBuilder private func content(_ whole: Panel) -> some View {
        let panel = whole.only(net)
        NetPicker(net: $net)
        WeekCard(panel: panel, net: net).panelCard()
        if net == .all {
            VStack(alignment: .leading, spacing: 8) {
                NetTiles(panel: whole, net: $net)
                Text("Suma de todos los canales. Toca una red para verla canal por canal.").font(.caption).foregroundColor(Theme.soft)
            }
        }
        else {
            Totals(panel: whole, net: net).panelCard()
        }
        VStack(alignment: .leading, spacing: 10) {
            title(panel.dayTitle)
            TodayStrip(panel: panel)
        }
        VStack(alignment: .leading, spacing: 10) {
            title("Canales")
            ForEach(panel.canales) { channel in
                NavigationLink { ChannelView(whole: whole, id: channel.id) } label: { ChannelCard(panel: panel, channel: channel) }
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            title("Lo más visto en 14 días")
            Ranking(panel: panel, videos: panel.videos).panelCard()
        }
        if let n = panel.total(\.review), n > 0 {
            Label(n == 1 ? "1 vídeo espera tu revisión" : "\(n) vídeos esperan tu revisión", systemImage: "eye").font(.footnote).foregroundColor(Theme.soft)
        }
    }

    private func title(_ text: String) -> some View { Text(text).font(.title3.weight(.bold)).accessibilityAddTraits(.isHeader) }

    private func round(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 44, height: 44).background(Theme.surface).clipShape(Circle()) }.accessibilityLabel(label)
    }
}

private extension View {
    func panelCard() -> some View {
        padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.surface).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Lo acumulado desde que existe cada canal, canal por canal y con la suma debajo.
struct Totals: View {
    let panel: Panel
    let net: Net

    private var big: KeyPath<Panel.Channel, Int?> { net == .yt ? \.yt_views : \.tt_likes }
    private var fans: KeyPath<Panel.Channel, Int?> { net == .yt ? \.yt_subs : \.tt_followers }

    var body: some View {
        let known = panel.canales.filter { $0[keyPath: big] != nil || $0[keyPath: fans] != nil }.sorted { ($0[keyPath: big] ?? 0) > ($1[keyPath: big] ?? 0) }
        let top = CGFloat(max(1, known.compactMap { $0[keyPath: big] }.max() ?? 1))
        VStack(alignment: .leading, spacing: 12) {
            Text("\(net.title) desde el principio").font(.headline)
            if known.isEmpty { Text("Clipazos aún no tiene datos de \(net.title).").font(.footnote).foregroundColor(Theme.soft) } else {
                line(Text("Canal"), net == .yt ? "Visitas" : "Me gusta", net == .yt ? "Suscript." : "Seguid.").font(.caption).foregroundColor(Theme.soft)
                ForEach(known) { c in
                    VStack(alignment: .leading, spacing: 5) {
                        line(Text(c.name), number(c[keyPath: big]), number(c[keyPath: fans])).font(.footnote.weight(.semibold))
                        GeometryReader { g in
                            RoundedRectangle(cornerRadius: 3).fill(panel.color(c.id)).frame(width: max(3, g.size.width * CGFloat(c[keyPath: big] ?? 0) / top))
                        }
                        .frame(height: 6).accessibilityHidden(true)
                        if let note = c.oldNote(net) { Label(note, systemImage: "clock.arrow.circlepath").font(.caption2).foregroundColor(Theme.soft) }
                    }
                    .accessibilityElement(children: .combine)
                }
                Color.white.opacity(0.15).frame(height: 1)
                line(Text("Total"), number(panel.total(big)), number(panel.total(fans))).font(.footnote.weight(.bold))
                Text("Clipazos lo consulta en \(net.title) cada 10 minutos, con el PC y el canal encendidos.").font(.caption2).foregroundColor(Theme.soft)
            }
        }
    }

    private func line(_ name: Text, _ a: String, _ b: String) -> some View {
        HStack(spacing: 8) {
            name.lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            Text(a).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(width: 62, alignment: .trailing)
            Text(b).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).frame(width: 58, alignment: .trailing)
        }
    }
}

/// Total de la semana y gráfica de todos los canales.
struct WeekCard: View {
    let panel: Panel
    var height: CGFloat = 120
    var net = Net.all

    var body: some View {
        let known = panel.canales.filter(\.hasData)
        // Solo se compara si todos los canales con visitas esta semana tienen también la anterior.
        let comparable = panel.canales.allSatisfy { $0.week_views == nil || $0.prev_views != nil }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(number(panel.total(\.week_views))).font(.system(size: 40, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                Text("visitas\nde esta semana").font(.caption).foregroundColor(Theme.soft).fixedSize()
                Spacer(minLength: 0)
                if comparable { Trend(now: panel.total(\.week_views), before: panel.total(\.prev_views)) }
            }
            if known.isEmpty { Text(net == .tt ? "Clipazos aún no tiene visitas de TikTok de los últimos 14 días." : "Aún no hay visitas de los últimos 14 días.").font(.footnote).foregroundColor(Theme.soft) } else {
                DayBars(panel: panel, channels: known, height: height)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(known) { c in
                        HStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 2).fill(panel.color(c.id)).frame(width: 10, height: 10)
                            Text(c.name).lineLimit(1)
                            Spacer()
                            Text(number(c.week_views)).monospacedDigit().foregroundColor(Theme.soft)
                        }
                        .font(.footnote).accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }
}

/// Los vídeos de hoy; si aún no hay, los próximos.
struct TodayStrip: View {
    let panel: Panel

    var body: some View {
        let today = panel.videos.filter { $0.dia == panel.hoy }
        let next = panel.proximos.filter { $0.dia == panel.hoy }
        if today.isEmpty && next.isEmpty {
            HStack {
                Text(panel.isToday ? "Hoy no ha salido ninguno." : "Ese día no salió ninguno.")
                if let video = panel.next { Text("El próximo: \(dayName(video.dia, short: true)) a las \(video.hora).") }
            }
            .font(.footnote).foregroundColor(Theme.soft).panelCard()
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(today, id: \.key) { VideoCard(panel: panel, video: $0, out: true) }
                    ForEach(next, id: \.key) { VideoCard(panel: panel, video: $0, out: false) }
                }
            }
        }
    }
}

struct VideoCard: View {
    let panel: Panel
    let video: Panel.Video
    let out: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Thumb(path: video.foto).frame(width: 116, height: 190).opacity(out ? 1 : 0.5)
                .overlay(LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 1) {
                        if out {
                            Text(number(video.visitas)).font(.title3.weight(.bold).monospacedDigit())
                            Text(video.visitas == nil ? "sin dato aún" : "visitas").font(.caption2)
                        } else { Label("\(panel.old ? "Previsto a las" : "Sale a las") \(video.hora)", systemImage: "clock").font(.caption2.weight(.semibold)) }
                    }
                    .foregroundColor(.white).padding(8)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(video.titulo).font(.caption.weight(.semibold)).lineLimit(2)
            HStack(spacing: 5) {
                Circle().fill(panel.color(video.cid)).frame(width: 7, height: 7)
                Text(out ? "\(video.hora) · \(panel.name(video.cid))" : panel.name(video.cid)).lineLimit(1)
            }
            .font(.caption2).foregroundColor(Theme.soft)
        }
        .frame(width: 116, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct ChannelCard: View {
    let panel: Panel
    let channel: Panel.Channel

    var body: some View {
        let top = CGFloat(max(1, channel.dias.compactMap(\.visitas).max() ?? 1))
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(panel.color(channel.id)).frame(width: 10, height: 10)
                    Text(channel.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                }
                Text(channel.state).font(.caption).foregroundColor(Theme.soft).lineLimit(1)
                if let n = channel.errors, n > 0 {
                    Label(n == 1 ? "1 error hoy" : "\(n) errores hoy", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundColor(Theme.video)
                }
            }
            Spacer(minLength: 0)
            if channel.hasData {
                HStack(alignment: .bottom, spacing: 1.5) {
                    ForEach(channel.dias) { d in
                        RoundedRectangle(cornerRadius: 1).fill(panel.color(channel.id)).frame(width: 3.5, height: d.visitas == nil ? 0 : max(2, 30 * CGFloat(d.visitas!) / top))
                    }
                }
                .frame(height: 30, alignment: .bottom).accessibilityHidden(true)
            }
            VStack(alignment: .trailing, spacing: 0) {
                Text(number(channel.week_views)).font(.headline.monospacedDigit())
                Text("semana").font(.caption2).foregroundColor(Theme.soft)
            }
            .frame(minWidth: 46, alignment: .trailing)
        }
        .panelCard()
        .opacity(channel.paused == true ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }
}

struct ChannelView: View {
    let whole: Panel
    let id: String
    @AppStorage("clipsNet") private var net = Net.all
    private var panel: Panel { whole.only(net) }
    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        if let channel = panel.canales.first(where: { $0.id == id }) { page(channel) }
    }

    private func page(_ channel: Panel.Channel) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                NetPicker(net: $net)
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(number(channel.week_views)).font(.system(size: 40, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6).layoutPriority(1)
                        Text("visitas\nde esta semana").font(.caption).foregroundColor(Theme.soft).fixedSize()
                        Spacer(minLength: 0)
                        Trend(now: channel.week_views, before: channel.prev_views)
                    }
                    if channel.hasData { DayBars(panel: panel, channels: [channel], height: 110) }
                    else { Text(net == .tt ? "Clipazos aún no tiene visitas de TikTok de este canal." : "Sin visitas en los últimos 14 días.").font(.footnote).foregroundColor(Theme.soft) }
                }
                .panelCard()
                LazyVGrid(columns: columns, spacing: 10) {
                    if net != .tt { tile(number(channel.yt_subs), "suscriptores YouTube") }
                    if net != .yt { tile(number(channel.tt_followers), "seguidores TikTok") }
                    if net == .yt { tile(number(channel.yt_views), "visitas en total") }
                    if net == .tt { tile(number(channel.tt_likes), "me gusta en total") }
                    tile(number(channel.week_videos), "vídeos esta semana")
                    tile(number(channel.programados), "programados")
                }
                if let best = channel.mejor {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("El mejor del mes", systemImage: "trophy.fill").font(.caption.weight(.semibold)).foregroundColor(Theme.video)
                        Text(best.titulo).font(.subheadline.weight(.semibold))
                        Text("\(number(best.visitas)) visitas").font(.footnote).foregroundColor(Theme.soft)
                    }
                    .panelCard()
                }
                Text("Sus vídeos de 14 días").font(.title3.weight(.bold))
                Ranking(panel: panel, videos: panel.videos.filter { $0.cid == channel.id }).panelCard()
            }
            .padding(14)
        }
        .inkBackground()
        .navigationTitle(channel.name).navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title2.weight(.bold))
            Text(label).font(.caption).foregroundColor(Theme.soft).lineLimit(1).minimumScaleFactor(0.8)
        }
        .panelCard().accessibilityElement(children: .combine)
    }
}

/// Reloj para dejar el aparato cargando en la mesa: la hora, cada red y lo próximo que sale.
struct DeskPanel: View {
    @ObservedObject var studio: Studio
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 44, height: 44) }.accessibilityLabel("Cerrar")
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 0) {
                    Text(context.date, style: .time).font(.system(size: 84, weight: .thin, design: .rounded).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.5)
                    Text(dayName(DeskPanel.iso.string(from: context.date))).font(.title3).foregroundColor(Theme.soft)
                }
            }
            Spacer(minLength: 16)
            if let panel = studio.panel {
                row(.yt, panel.only(.yt).total(\.week_views), "visitas esta semana", panel.total(\.yt_subs), "suscriptores")
                Divider().padding(.vertical, 14)
                row(.tt, panel.only(.tt).total(\.week_views), "visitas esta semana", panel.total(\.tt_followers), "seguidores")
                Spacer(minLength: 16)
                if let next = panel.next {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(next.dia == isoNow("yyyy-MM-dd") ? "Hoy a las \(next.hora)" : "\(dayName(next.dia, short: true)) a las \(next.hora)").font(.subheadline.weight(.semibold))
                            Text(next.titulo).font(.footnote).foregroundColor(Theme.soft).lineLimit(1)
                        }
                    } icon: { Image(systemName: "calendar.badge.clock").foregroundColor(Theme.video) }
                }
            }
            if studio.error != nil { Text(studio.status ?? studio.error ?? "").font(.footnote).foregroundColor(Theme.video).padding(.top, 8) }
        }
        .padding(.horizontal, 20).padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading).background(Color.black.ignoresSafeArea())
        .task { await studio.follow() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private static let iso: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private func row(_ net: Net, _ views: Int?, _ word: String, _ fans: Int?, _ fansWord: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(net.title, systemImage: net.icon).font(.footnote.weight(.semibold)).foregroundColor(Theme.soft)
            HStack(alignment: .firstTextBaseline) {
                big(views, word)
                Spacer()
                big(fans, fansWord)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func big(_ value: Int?, _ word: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(number(value)).font(.system(size: 34, weight: .semibold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(word).font(.caption).foregroundColor(Theme.soft)
        }
        .frame(minWidth: 110, alignment: .leading)
    }
}

#if DEBUG
struct TodayPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        VStack(alignment: .leading) {
            if let panel = studio.panel { TodayStrip(panel: panel); Ranking(panel: panel, videos: panel.videos).card() }
            Spacer()
        }
        .padding(14).inkBackground().task { await studio.load() }
    }
}

struct TotalsPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if let panel = studio.panel { Totals(panel: panel, net: .tt).panelCard(); Totals(panel: panel, net: .yt).panelCard(); NetTiles(panel: panel, net: .constant(.all)) }
            }
            .padding(14)
        }
        .inkBackground().task { await studio.load() }
    }
}

struct DeskPreview: View {
    @StateObject private var studio = Studio()
    var body: some View { DeskPanel(studio: studio) }
}

struct ChannelPreview: View {
    @StateObject private var studio = Studio()
    var body: some View {
        NavigationView { if let panel = studio.panel { ChannelView(whole: panel, id: panel.canales[0].id) } }.navigationViewStyle(.stack).task { await studio.load() }
    }
}
#endif
