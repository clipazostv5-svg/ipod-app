import SwiftUI
import UniformTypeIdentifiers

// Copia exportada desde LongRoam («Descargar copia»).
struct Trip: Codable {
    struct Booking: Codable {
        let reservado: Bool?
        let medio: String?
        let nocturno: Bool?
        let nombre: String?
        let tipo: String?
    }
    struct Activity: Codable {
        let nombre: String
        let dia: Int?
        let hora: String?
        let nota: String?
    }
    struct Stop: Codable {
        let ciudad: String?
        let noches: Int
        let moneda: String?
        let alojamiento: Booking?
        let llegada: Booking?
        let actividades: [Activity]?
    }
    let nombre: String
    let salida: String?
    let inicio: String
    let moneda: String?
    let paradas: [Stop]
    let vuelta: Booking?

    struct Leg: Identifiable {
        let id: Int
        let stop: Stop
        let arrive: Date
        let leave: Date
        var city: String { (stop.ciudad ?? "").isEmpty ? "Por decidir" : stop.ciudad! }
    }

    static let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    var start: Date? {
        let p = inicio.split(separator: "-").compactMap { Int($0) }
        let parts = DateComponents(year: p.first, month: p.dropFirst().first, day: p.dropFirst(2).first)
        guard p.count == 3, let date = Trip.calendar.date(from: parts),
              Trip.calendar.dateComponents([.year, .month, .day], from: date) == parts else { return nil }  // 31 de febrero
        return date
    }

    /// Mismas cuentas que LongRoam: un transporte nocturno gasta una noche antes de llegar.
    var legs: [Leg] {
        guard var day = start else { return [] }
        return paradas.enumerated().map { i, stop in
            func plus(_ n: Int) -> Date { Trip.calendar.date(byAdding: .day, value: n, to: day) ?? day }
            if stop.llegada?.nocturno == true { day = plus(1) }
            let arrive = day
            day = plus(stop.noches)
            return Leg(id: i, stop: stop, arrive: arrive, leave: day)
        }
    }
}

@MainActor
final class TripStore: ObservableObject {
    private struct File: Codable {
        let version: Int
        let viaje: Trip
    }
    @Published private(set) var trip: Trip?
    private let saved: URL

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        saved = folder.appendingPathComponent("viaje.json")
        if let data = try? Data(contentsOf: saved) { trip = try? JSONDecoder().decode(File.self, from: data).viaje }
        #if DEBUG
        if trip == nil, let path = UserDefaults.standard.string(forKey: "viajeDemo") { _ = open(Library.documents.appendingPathComponent(path)) }
        #endif
    }

    /// Devuelve el fallo, o nil si ha ido bien.
    func open(_ url: URL) -> String? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        // LongRoam puede meter las fotos dentro: más de 40 MB no caben en la memoria del iPod.
        if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size > 40_000_000 {
            return "La copia pesa demasiado. Expórtala sin fotos."
        }
        guard let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data),
              (1...2).contains(file.version), !file.viaje.legs.isEmpty else { return "Ese archivo no es una copia de LongRoam." }
        do {
            // Solo lo necesario: sin fotos, gastos ni nombres del grupo.
            try JSONEncoder().encode(file).write(to: saved, options: .atomic)
        } catch { return "No se ha podido guardar el viaje." }
        trip = file.viaje
        return nil
    }

    func remove() -> String? {
        do { try FileManager.default.removeItem(at: saved) } catch { return "No se ha podido quitar el viaje." }
        trip = nil
        return nil
    }
}

struct Emergency: Decodable {
    struct Country: Decodable {
        let nombre: String
        let policia: String
        let ambulancia: String
        let bomberos: String
        let dudoso: Bool
    }
    let paises: [String: Country]
    let ciudades: [String: String]
    let repetidas: [String: [String: String]]

    static let shared: Emergency? = Bundle.main.url(forResource: "emergencias", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Emergency.self, from: $0) }

    /// nil si no se sabe el país con seguridad.
    func country(_ stop: Trip.Stop) -> Country? {
        guard let city = stop.ciudad else { return nil }
        let code = repetidas[city].map { $0[stop.moneda ?? ""] } ?? ciudades[city]
        return code.flatMap { paises[$0] }
    }
}

struct TripHome: View {
    @EnvironmentObject var store: TripStore
    @State private var picking = false
    @State private var removing = false
    @State private var error: String?

    var body: some View {
        Group {
            if let trip = store.trip { TripView(trip: trip) } else {
                VStack(spacing: 14) {
                    Empty(icon: "map", text: "Lleva tu viaje de LongRoam sin internet.\n\nEn LongRoam pulsa «Descargar copia» y manda el archivo a este aparato por AirDrop.")
                    Button("Elegir archivo") { picking = true }.font(.headline).foregroundColor(Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 48).background(Theme.trip).cornerRadius(12).padding(12)
                }
            }
        }
        .inkBackground()
        .navigationTitle(store.trip?.nombre ?? "Viaje").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if store.trip != nil {
                Menu {
                    Button("Cambiar por otra copia") { picking = true }
                    Button("Quitar de este aparato", role: .destructive) { removing = true }
                } label: { Image(systemName: "ellipsis.circle") }
                .accessibilityLabel("Opciones")
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { error = store.open(url) }
        }
        .confirmationDialog("¿Quitar el viaje de este aparato?", isPresented: $removing, titleVisibility: .visible) {
            Button("Quitar", role: .destructive) { error = store.remove() }
        } message: { Text("En LongRoam no se borra nada.") }
        .alert("Viaje", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("Vale", role: .cancel) {}
        } message: { Text(error ?? "") }
    }
}

struct TripView: View {
    let trip: Trip

    private static let format: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return f
    }()
    static func day(_ date: Date) -> String { format.string(from: date) }

    var body: some View {
        // Se repinta solo al cambiar de día.
        TimelineView(.everyMinute) { context in
            let today = Trip.calendar.startOfDay(for: context.date)
            let legs = trip.legs
            let current = legs.last { $0.arrive <= today && today < $0.leave }
            let next = legs.first { $0.arrive > today }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    head(today, legs, current, next)
                    if let leg = current { todayPlan(leg, today) }
                    if let leg = next, current != nil { nextCard(leg) }
                    if let leg = current ?? next { EmergencyCard(stop: leg.stop, city: leg.city) }
                    Text("Ruta").font(.headline).padding(.top, 6)
                    ForEach(legs) { leg in
                        NavigationLink { StopView(leg: leg) } label: {
                            HStack {
                                RoundedRectangle(cornerRadius: 2).fill(leg.id == current?.id ? Theme.trip : Theme.soft.opacity(0.4)).frame(width: 4, height: 34)
                                VStack(alignment: .leading) {
                                    Text(leg.city).lineLimit(1)
                                    Text("\(TripView.day(leg.arrive)) – \(TripView.day(leg.leave))").font(.footnote).foregroundColor(Theme.soft)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote).foregroundColor(Theme.soft)
                            }
                            .card()
                        }
                    }
                }
                .padding(12)
            }
            .buttonStyle(.plain)
        }
    }

    private func head(_ today: Date, _ legs: [Trip.Leg], _ current: Trip.Leg?, _ next: Trip.Leg?) -> some View {
        let left = next.map { Trip.calendar.dateComponents([.day], from: today, to: $0.arrive).day ?? 0 } ?? 0
        return VStack(alignment: .leading, spacing: 4) {
            if let leg = current {
                let n = (Trip.calendar.dateComponents([.day], from: leg.arrive, to: today).day ?? 0) + 1
                Text("Hoy").font(.footnote)
                Text(leg.city).font(.title2.weight(.bold))
                Text("Día \(n) de \(leg.stop.noches) · te vas el \(TripView.day(leg.leave))").font(.footnote)
            } else if let leg = next {
                Text(left == 1 ? "Mañana" : "En \(left) días").font(.footnote)
                Text(leg.city).font(.title2.weight(.bold))
                Text("Llegas el \(TripView.day(leg.arrive))\(by(leg))").font(.footnote)
            } else {
                Text("Viaje terminado").font(.title2.weight(.bold))
                Text("\(legs.count) paradas").font(.footnote)
            }
        }
        .foregroundColor(Theme.ink)
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Theme.trip).cornerRadius(12)
    }

    private func by(_ leg: Trip.Leg) -> String {
        let m = leg.stop.llegada?.medio ?? ""
        return m.isEmpty ? "" : " · \(m.lowercased())"
    }

    private func todayPlan(_ leg: Trip.Leg, _ today: Date) -> some View {
        let n = (Trip.calendar.dateComponents([.day], from: leg.arrive, to: today).day ?? 0) + 1
        let plans = (leg.stop.actividades ?? []).filter { $0.dia == n }.sorted { order($0) < order($1) }
        return VStack(alignment: .leading, spacing: 8) {
            Text("Plan de hoy").font(.headline)
            if plans.isEmpty { Text("Nada apuntado.").foregroundColor(Theme.soft) }
            ForEach(Array(plans.enumerated()), id: \.offset) { _, a in ActivityRow(activity: a) }
        }
        .card()
    }

    private func order(_ a: Trip.Activity) -> String { (a.hora ?? "").isEmpty ? "99" : a.hora! }

    private func nextCard(_ leg: Trip.Leg) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Próxima parada").font(.footnote).foregroundColor(Theme.soft)
            Text(leg.city).font(.headline)
            Text(TripView.day(leg.arrive) + by(leg)).font(.footnote)
            BookingLine(name: "Transporte", booking: leg.stop.llegada)
            BookingLine(name: "Alojamiento", booking: leg.stop.alojamiento)
        }
        .card()
    }
}

struct ActivityRow: View {
    let activity: Trip.Activity
    var body: some View {
        HStack(alignment: .top) {
            Text((activity.hora ?? "").isEmpty ? "—" : activity.hora!).font(.callout.monospacedDigit()).foregroundColor(Theme.trip).frame(width: 50, alignment: .leading)
            VStack(alignment: .leading) {
                Text(activity.nombre).font(.callout)
                if let note = activity.nota, !note.isEmpty { Text(note).font(.footnote).foregroundColor(Theme.soft) }
            }
        }
    }
}

struct BookingLine: View {
    let name: String
    let booking: Trip.Booking?
    var body: some View {
        let done = booking?.reservado == true
        let detail = [booking?.medio, booking?.nombre, booking?.tipo].compactMap { $0 }.first { !$0.isEmpty }
        Label("\(name)\(detail.map { " (\($0))" } ?? ""): \(done ? "reservado" : "sin reservar")", systemImage: done ? "checkmark.circle.fill" : "circle")
            .font(.footnote).foregroundColor(done ? Theme.music : Theme.soft)
    }
}

struct EmergencyCard: View {
    let stop: Trip.Stop
    let city: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let c = Emergency.shared?.country(stop) {
                Label("Emergencias en \(c.nombre)", systemImage: "cross.case.fill").font(.headline).foregroundColor(.red)
                line("Policía", c.policia)
                line("Ambulancia", c.ambulancia)
                line("Bomberos", c.bomberos)
                if c.dudoso { Text("Las fuentes no coinciden: compruébalos al llegar.").font(.footnote).foregroundColor(Theme.video) }
                if UIDevice.current.model != "iPhone" { Text("El iPod no puede llamar: usa un teléfono.").font(.caption).foregroundColor(Theme.soft) }
            } else {
                Label("Emergencias", systemImage: "cross.case.fill").font(.headline).foregroundColor(.red)
                Text("No sé en qué país está \(city). Apunta los teléfonos antes de salir.").font(.footnote)
            }
        }
        .card()
    }

    private func line(_ name: String, _ number: String) -> some View {
        HStack { Text(name); Spacer(); Text(number.isEmpty ? "sin dato" : number).font(.body.weight(.semibold).monospacedDigit()) }
    }
}

struct StopView: View {
    let leg: Trip.Leg
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(TripView.day(leg.arrive)) – \(TripView.day(leg.leave))").font(.headline)
                    BookingLine(name: "Transporte", booking: leg.stop.llegada)
                    BookingLine(name: "Alojamiento", booking: leg.stop.alojamiento)
                }
                .card()
                ForEach(1..<max(leg.stop.noches, 1) + 1, id: \.self) { day in section("Día \(day)", plans(day)) }
                section("Sin día", plans(nil))
                EmergencyCard(stop: leg.stop, city: leg.city)
            }
            .padding(12)
        }
        .inkBackground()
        .navigationTitle(leg.city).navigationBarTitleDisplayMode(.inline)
    }

    private func plans(_ day: Int?) -> [Trip.Activity] { (leg.stop.actividades ?? []).filter { $0.dia == day } }

    @ViewBuilder private func section(_ title: String, _ list: [Trip.Activity]) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundColor(Theme.trip)
                ForEach(Array(list.enumerated()), id: \.offset) { _, a in ActivityRow(activity: a) }
            }
            .card()
        }
    }
}
