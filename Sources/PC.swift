import CryptoKit
import Foundation

struct Failure: LocalizedError {
    let errorDescription: String?
}

/// Habla con pc/servidor.py.
enum PC {
    static var address: String { (UserDefaults.standard.string(forKey: "pcAddress") ?? "").trimmingCharacters(in: .whitespaces) }
    static var code: String { (UserDefaults.standard.string(forKey: "pcCode") ?? "").trimmingCharacters(in: .whitespaces).lowercased() }
    static var ready: Bool { !address.isEmpty && !code.isEmpty }

    static func url(_ path: String) -> URL? {
        let host = address.contains(":") ? address : address + ":8020"
        return URL(string: "http://\(host)\(path)")
    }

    /// El código nunca viaja: solo una firma hecha con él, que vale para una petición y dos minutos.
    static func request(_ path: String, method: String = "GET", body: Data = Data()) throws -> URLRequest {
        guard ready, let url = url(path) else { throw Failure(errorDescription: "Pon la dirección y el código del PC.") }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        let stamp = "\(Int(Date().timeIntervalSince1970)).\(UUID().uuidString)"
        let hash = SHA256.hash(data: body).map { String(format: "%02x", $0) }.joined()
        let mac = HMAC<SHA256>.authenticationCode(for: Data("\(method)\n\(path)\n\(stamp)\n\(hash)".utf8), using: SymmetricKey(data: Data(code.utf8)))
        r.httpMethod = method
        if !body.isEmpty { r.httpBody = body }
        r.setValue(stamp, forHTTPHeaderField: "X-Hora")
        r.setValue(mac.map { String(format: "%02x", $0) }.joined(), forHTTPHeaderField: "X-Firma")
        return r
    }

    static func data(_ path: String) async throws -> Data {
        let (data, response) = try await send(try request(path))
        try check(response, data)
        return data
    }

    /// Manda una orden. Puede tardar: a veces Clipazos tiene que hablar antes con YouTube.
    static func order(_ path: String, _ body: [String: String]) async throws {
        var r = try request(path, method: "POST", body: try JSONSerialization.data(withJSONObject: body))
        r.timeoutInterval = 130
        let (data, response) = try await send(r)
        try check(response, data)
    }

    static func get<T: Decodable>(_ path: String) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await data(path))
    }

    static func check(_ response: URLResponse, _ data: Data = Data()) throws {
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 200 { return }
        struct Detail: Decodable { let detail: String }
        let text = (try? JSONDecoder().decode(Detail.self, from: data))?.detail
        throw Failure(errorDescription: text ?? "El PC ha dado un error (\(status)).")
    }

    private static func send(_ r: URLRequest) async throws -> (Data, URLResponse) {
        do { return try await URLSession.shared.data(for: r) } catch let error as URLError where error.code != .cancelled {
            throw Failure(errorDescription: "No llego al PC. Comprueba que está encendido y que Tailscale está conectado.")
        }
    }
}

/// Trae del PC las canciones que faltan o han cambiado.
@MainActor
final class Sync: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var status = ""
    @Published private(set) var progress = 0.0

    private struct Remote: Decodable {
        struct Item: Decodable {
            let id: String
            let nombre: String
            let bytes: Int64
            let version: String
            let letra: String?      // versión de la letra, si el PC la tiene
        }
        let canciones: [Item]
        let preparando: Int
        let errores: [String]
    }

    /// Qué archivo del iPod es cada canción del PC: así nunca se pisa otra con el mismo nombre.
    private struct Local: Codable {
        let file: String
        let version: String
        var letra: String?
    }
    private var known: [String: Local] {
        get { UserDefaults.standard.data(forKey: "synced").flatMap { try? JSONDecoder().decode([String: Local].self, from: $0) } ?? [:] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "synced") }
    }

    func run(library: Library) async {
        guard !running else { return }
        running = true
        progress = 0
        status = "Conectando con el PC…"
        defer { running = false }
        do {
            let remote: Remote = try await PC.get("/canciones")
            let missing = remote.canciones.filter { item in
                guard let local = known[item.id], local.version == item.version else { return true }
                return !FileManager.default.fileExists(atPath: Library.documents.appendingPathComponent(local.file).path)
            }
            for (i, item) in missing.enumerated() {
                status = "\(i + 1) de \(missing.count): \(item.nombre)"
                progress = Double(i) / Double(missing.count)
                let (temp, response) = try await URLSession.shared.download(for: try PC.request("/cancion/\(item.id)"))
                try PC.check(response)
                let size = (try FileManager.default.attributesOfItem(atPath: temp.path))[.size] as? NSNumber
                guard size?.int64Value == item.bytes else { throw Failure(errorDescription: "«\(item.nombre)» ha llegado incompleta. Vuelve a probar.") }
                // Solo el nombre: el PC no puede escribir fuera de Documentos.
                let name = (item.nombre as NSString).lastPathComponent
                let old = known[item.id].map { Library.documents.appendingPathComponent($0.file) }
                let url: URL
                if let old = old, FileManager.default.fileExists(atPath: old.path), old.pathExtension == (name as NSString).pathExtension {
                    url = old
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
                } else {
                    url = Library.freeURL(for: name)
                    try FileManager.default.moveItem(at: temp, to: url)
                }
                known[item.id] = Local(file: url.lastPathComponent, version: item.version)
            }
            for item in remote.canciones {
                guard let letra = item.letra, var local = known[item.id], local.letra != letra else { continue }
                let (data, response) = try await URLSession.shared.data(for: try PC.request("/letra/\(item.id)"))
                try PC.check(response, data)
                let song = Library.documents.appendingPathComponent(local.file)
                try data.write(to: song.deletingPathExtension().appendingPathExtension("lrc"), options: .atomic)
                local.letra = letra
                known[item.id] = local
            }
            progress = 1
            status = missing.isEmpty ? "Ya lo tienes todo (\(remote.canciones.count) canciones)." : "Listo: \(missing.count) canciones nuevas."
            if remote.preparando > 0 { status += " El PC aún prepara \(remote.preparando)." }
            if !remote.errores.isEmpty { status += " No se pueden leer: \(remote.errores.prefix(3).joined(separator: ", "))." }
        } catch {
            status = error.localizedDescription
        }
        await library.rescan()
    }
}
