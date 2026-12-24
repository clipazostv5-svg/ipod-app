import Foundation

struct Failure: LocalizedError {
    let errorDescription: String?
}

/// Habla con pc/servidor.py.
enum PC {
    static var address: String { (UserDefaults.standard.string(forKey: "pcAddress") ?? "").trimmingCharacters(in: .whitespaces) }
    static var code: String { (UserDefaults.standard.string(forKey: "pcCode") ?? "").trimmingCharacters(in: .whitespaces) }
    static var ready: Bool { !address.isEmpty && !code.isEmpty }

    static func url(_ path: String) -> URL? {
        let host = address.contains(":") ? address : address + ":8020"
        return URL(string: "http://\(host)\(path)")
    }

    static func request(_ path: String) throws -> URLRequest {
        guard ready, let url = url(path) else { throw Failure(errorDescription: "Pon la dirección y el código del PC.") }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.setValue(code, forHTTPHeaderField: "X-Codigo")
        return r
    }

    static func get<T: Decodable>(_ path: String) async throws -> T {
        let (data, response) = try await send(try request(path))
        try check(response, data)
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func post(_ path: String, _ body: [String: Any]) async throws {
        var r = try request(path)
        r.httpMethod = "POST"
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await send(r)
        try check(response, data)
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
            throw Failure(errorDescription: "No llego al PC. Comprueba que está encendido y en el mismo Wi-Fi.")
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
        }
        let canciones: [Item]
        let preparando: Int
        let errores: [String]
    }

    func run(library: Library) async {
        guard !running else { return }
        running = true
        progress = 0
        status = "Conectando con el PC…"
        defer { running = false }
        var changed = Set<String>()
        do {
            let remote: Remote = try await PC.get("/canciones")
            let missing = remote.canciones.filter { item in
                let size = (try? FileManager.default.attributesOfItem(atPath: target(item).path))?[.size] as? NSNumber
                return size?.int64Value != item.bytes
            }
            for (i, item) in missing.enumerated() {
                status = "\(i + 1) de \(missing.count): \(item.nombre)"
                progress = Double(i) / Double(missing.count)
                let (temp, response) = try await URLSession.shared.download(for: try PC.request("/cancion/\(item.id)"))
                try PC.check(response)
                let size = (try FileManager.default.attributesOfItem(atPath: temp.path))[.size] as? NSNumber
                guard size?.int64Value == item.bytes else { throw Failure(errorDescription: "«\(item.nombre)» ha llegado incompleta. Vuelve a probar.") }
                let url = target(item)
                if FileManager.default.fileExists(atPath: url.path) {
                    _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
                } else {
                    try FileManager.default.moveItem(at: temp, to: url)
                }
                changed.insert(url.lastPathComponent)
            }
            progress = 1
            status = missing.isEmpty ? "Ya lo tienes todo (\(remote.canciones.count) canciones)." : "Listo: \(missing.count) canciones nuevas."
            if remote.preparando > 0 { status += " El PC aún prepara \(remote.preparando)." }
            if !remote.errores.isEmpty { status += " No se pueden leer: \(remote.errores.prefix(3).joined(separator: ", "))." }
        } catch {
            status = error.localizedDescription
        }
        library.forgetMetadata(changed)
        await library.rescan()
    }

    private func target(_ item: Remote.Item) -> URL {
        // Solo el nombre: el PC no puede escribir fuera de Documentos.
        Library.documents.appendingPathComponent((item.nombre as NSString).lastPathComponent)
    }
}
