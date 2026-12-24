import AVFoundation
import ImageIO
import UIKit

struct Song: Identifiable, Codable, Hashable {
    let id: String          // ruta relativa dentro de Documentos
    var title: String
    var artist: String
    var album: String
    var duration: Double
    var stamp: String?      // tamaño y fecha: si cambian, el archivo es otro

    var url: URL { Library.documents.appendingPathComponent(id) }
}

struct Stat: Codable {
    var plays = 0
    var last: Date?
    var added = Date()
}

enum SmartList: String, CaseIterable, Identifiable {
    case most, forgotten, recent, never
    var id: String { rawValue }
    var title: String {
        switch self {
        case .most: return "Más escuchadas"
        case .forgotten: return "Olvidadas"
        case .recent: return "Recién añadidas"
        case .never: return "Sin estrenar"
        }
    }
    var icon: String {
        switch self {
        case .most: return "flame"
        case .forgotten: return "clock.arrow.circlepath"
        case .recent: return "sparkles"
        case .never: return "gift"
        }
    }
}

struct Playlist: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    var songs: [String] = []
}

@MainActor
final class Library: ObservableObject {
    nonisolated static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    nonisolated static let formats: Set<String> = ["mp3", "m4a", "aac", "wav", "flac", "aif", "aiff", "caf"]

    @Published private(set) var songs: [Song] = []
    @Published private(set) var playlists: [Playlist] = []
    @Published private(set) var stats: [String: Stat] = [:]

    private var scanning = false
    private var pendingScan = false
    private let folder: URL

    init() {
        folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        songs = load("songs.json") ?? []
        playlists = load("playlists.json") ?? []
        stats = load("stats.json") ?? [:]
    }

    func rescan() async {
        if scanning { pendingScan = true; return }
        scanning = true
        repeat {
            pendingScan = false
            let known = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            let found = await Task.detached(priority: .userInitiated) { Library.scan(known: known) }.value
            if found != songs {
                songs = found
                save(songs, "songs.json")
            }
            let new = found.filter { stats[$0.id] == nil }
            if !new.isEmpty {
                for song in new { stats[song.id] = Stat() }
                save(stats, "stats.json")
            }
        } while pendingScan
        scanning = false
    }

    nonisolated private static func scan(known: [String: Song]) -> [Song] {
        let paths = (try? FileManager.default.subpathsOfDirectory(atPath: documents.path)) ?? []
        return paths
            .filter { formats.contains(($0 as NSString).pathExtension.lowercased()) }
            .map { path in
                let info = try? FileManager.default.attributesOfItem(atPath: documents.appendingPathComponent(path).path)
                let date = (info?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let stamp = "\((info?[.size] as? NSNumber)?.int64Value ?? 0)-\(Int(date))"
                if let song = known[path], song.stamp == stamp { return song }
                return read(path, stamp)
            }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    nonisolated private static func read(_ path: String, _ stamp: String) -> Song {
        let asset = AVURLAsset(url: documents.appendingPathComponent(path))
        func text(_ key: AVMetadataIdentifier) -> String? {
            let value = AVMetadataItem.metadataItems(from: asset.commonMetadata, filteredByIdentifier: key).first?.stringValue
            return (value ?? "").isEmpty ? nil : value
        }
        let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        let seconds = CMTimeGetSeconds(asset.duration)
        return Song(id: path,
                    title: text(.commonIdentifierTitle) ?? name,
                    artist: text(.commonIdentifierArtist) ?? "Artista desconocido",
                    album: text(.commonIdentifierAlbumName) ?? "",
                    duration: seconds.isFinite ? seconds : 0,
                    stamp: stamp)
    }

    // MARK: Listas automáticas

    func listened(_ song: Song) {
        var s = stats[song.id] ?? Stat()
        s.plays += 1
        s.last = Date()
        stats[song.id] = s
        save(stats, "stats.json")
    }

    func songs(in list: SmartList) -> [Song] {
        let monthAgo = Date().addingTimeInterval(-30 * 86400)
        func stat(_ s: Song) -> Stat { stats[s.id] ?? Stat() }
        switch list {
        case .most:
            return Array(songs.filter { stat($0).plays > 0 }.sorted { stat($0).plays > stat($1).plays }.prefix(50))
        case .forgotten:
            return songs.filter { (stat($0).last ?? .distantFuture) < monthAgo }.sorted { stat($0).last! < stat($1).last! }
        case .recent:
            return Array(songs.filter { stat($0).added > monthAgo }.sorted { stat($0).added > stat($1).added }.prefix(100))
        case .never:
            return songs.filter { stat($0).plays == 0 }
        }
    }

    var artists: [(name: String, songs: [Song])] {
        Dictionary(grouping: songs, by: \.artist).map { (name: $0.key, songs: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Canciones

    /// Copia archivos elegidos en la app Archivos. Devuelve cuántos han fallado.
    func importFiles(_ urls: [URL]) async -> Int {
        let failed = await Task.detached { () -> Int in
            var errors = 0
            for url in urls {
                guard Library.formats.contains(url.pathExtension.lowercased()) else { errors += 1; continue }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let target = Library.freeURL(for: url.lastPathComponent)
                do { try FileManager.default.copyItem(at: url, to: target) } catch { errors += 1 }
            }
            return errors
        }.value
        await rescan()
        return failed
    }

    nonisolated static func freeURL(for name: String) -> URL {
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var url = documents.appendingPathComponent(name)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = documents.appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return url
    }

    func delete(_ song: Song) {
        do { try FileManager.default.removeItem(at: song.url) } catch { return }
        songs.removeAll { $0.id == song.id }
        for i in playlists.indices { playlists[i].songs.removeAll { $0 == song.id } }
        stats[song.id] = nil
        save(songs, "songs.json")
        save(playlists, "playlists.json")
        save(stats, "stats.json")
    }

    // MARK: Listas

    func songs(in playlist: Playlist) -> [Song] {
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return playlist.songs.compactMap { byID[$0] }
    }

    func createPlaylist(_ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        playlists.append(Playlist(name: clean))
        save(playlists, "playlists.json")
    }

    func deletePlaylist(_ playlist: Playlist) {
        playlists.removeAll { $0.id == playlist.id }
        save(playlists, "playlists.json")
    }

    func add(_ song: Song, to playlist: Playlist) {
        guard let i = playlists.firstIndex(where: { $0.id == playlist.id }),
              !playlists[i].songs.contains(song.id) else { return }
        playlists[i].songs.append(song.id)
        save(playlists, "playlists.json")
    }

    func remove(_ song: Song, from playlist: Playlist) {
        guard let i = playlists.firstIndex(where: { $0.id == playlist.id }) else { return }
        playlists[i].songs.removeAll { $0 == song.id }
        save(playlists, "playlists.json")
    }

    // MARK: Disco

    private func load<T: Decodable>(_ file: String) -> T? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent(file)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ file: String) {
        try? JSONEncoder().encode(value).write(to: folder.appendingPathComponent(file), options: .atomic)
    }
}

enum Artwork {
    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 40
        return c
    }()

    static func load(_ song: Song) async -> UIImage? {
        let key = "\(song.id)|\(song.stamp ?? "")" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let image = await Task.detached { () -> UIImage? in
            let items = AVURLAsset(url: song.url).commonMetadata
            // ImageIO reduce sin cargar entera la imagen: el iPod tiene poca memoria.
            guard let data = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .commonIdentifierArtwork).first?.dataValue,
                  let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 480] as CFDictionary) else { return nil }
            return UIImage(cgImage: small)
        }.value
        if let image = image { cache.setObject(image, forKey: key) }
        return image
    }
}
