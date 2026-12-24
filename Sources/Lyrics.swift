import Foundation

/// Letra de una canción: texto normal o LRC, que lleva el segundo de cada línea.
struct Lyrics: Equatable {
    struct Line: Equatable { let time: Double?; let text: String }
    let lines: [Line]
    var synced: Bool { lines.first?.time != nil }

    init(_ raw: String) {
        let rows = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "\n")
        var timed: [Line] = [], offset = 0.0
        for row in rows {
            var rest = Substring(row.trimmingCharacters(in: .whitespaces)), times: [Double] = []
            while rest.hasPrefix("["), let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                let parts = tag.split(separator: ":", maxSplits: 1)
                guard parts.count == 2 else { break }
                if let m = Double(parts[0]), let s = Double(parts[1]) {
                    times.append(m * 60 + s)
                } else if parts[0].lowercased() == "offset" { offset = (Double(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0) / 1000 }
                rest = rest[rest.index(after: end)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            timed += times.map { Line(time: $0, text: text) }
        }
        lines = timed.isEmpty ? rows.map { Line(time: nil, text: $0) }
            : timed.map { Line(time: max(0, $0.time! - offset), text: $0.text) }.sorted { $0.time! < $1.time! }
    }

    func active(at time: Double) -> Int? { lines.lastIndex { ($0.time ?? .infinity) <= time } }
}
