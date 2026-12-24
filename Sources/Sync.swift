import Foundation

struct RemoteSong: Codable, Identifiable {
    let id: String
    let nombre: String
    let bytes: Int64
}

/// Trae del PC las canciones que faltan (pc/servidor.py).
@MainActor
final class Sync: ObservableObject {
    @Published private(set) var running = false
    @Published private(set) var status = ""
    @Published private(set) var progress = 0.0

    private struct Failure: LocalizedError {
        let errorDescription: String?
    }

    func run(address: String, code: String, library: Library) async {
        guard !running else { return }
        running = true
        progress = 0
        status = "Conectando con el PC…"
        defer { running = false }
        do {
            let list = try JSONDecoder().decode([RemoteSong].self, from: try await fetch("canciones", address, code))
            let missing = list.filter { song in
                let path = target(song).path
                let size = (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? NSNumber
                return size?.int64Value != song.bytes
            }
            for (i, song) in missing.enumerated() {
                status = "\(i + 1) de \(missing.count): \(song.nombre)"
                progress = Double(i) / Double(missing.count)
                let (temp, response) = try await URLSession.shared.download(for: request("cancion/\(song.id)", address, code))
                try check(response)
                let url = target(song)
                try? FileManager.default.removeItem(at: url)
                try FileManager.default.moveItem(at: temp, to: url)
            }
            progress = 1
            status = missing.isEmpty ? "Ya lo tienes todo (\(list.count) canciones)." : "Listo: \(missing.count) canciones nuevas."
        } catch {
            status = "Error: \(error.localizedDescription)"
        }
        await library.rescan()
    }

    private func target(_ song: RemoteSong) -> URL {
        // Solo el nombre: el servidor no puede escribir fuera de Documentos.
        Library.documents.appendingPathComponent((song.nombre as NSString).lastPathComponent)
    }

    private func request(_ path: String, _ address: String, _ code: String) throws -> URLRequest {
        let host = address.trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, let url = URL(string: "http://\(host)/\(path)") else {
            throw Failure(errorDescription: "La dirección del PC no es válida.")
        }
        var r = URLRequest(url: url, timeoutInterval: 30)
        r.setValue(code.trimmingCharacters(in: .whitespaces), forHTTPHeaderField: "X-Codigo")
        return r
    }

    private func fetch(_ path: String, _ address: String, _ code: String) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request(path, address, code))
        try check(response)
        return data
    }

    private func check(_ response: URLResponse) throws {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 403 { throw Failure(errorDescription: "El código no es correcto.") }
        if code != 200 { throw Failure(errorDescription: "El PC ha respondido \(code).") }
    }
}
