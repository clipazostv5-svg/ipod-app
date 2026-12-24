import Foundation

/// Carpetas que se rellenan solas. Solo depende de Foundation para poder probarlo aparte.
enum Folder: String, CaseIterable, Codable, Identifiable {
    case strokes, hard, makina, mix, spanish, urban, indie, english, other

    var id: String { rawValue }
    var title: String {
        switch self {
        case .strokes: return "The Strokes"
        case .hard: return "Hard techno"
        case .makina: return "Makina"
        case .mix: return "Español + techno"
        case .spanish: return "Música española"
        case .urban: return "Rap y urbano"
        case .indie: return "Indie"
        case .english: return "Música inglesa"
        case .other: return "Otras"
        }
    }

    static func guess(title: String, artist: String, album: String = "", genre: String = "") -> Folder {
        let who = words(artist), name = words(title), kind = words(genre)
        let all = who + name + words(album)
        func any(_ list: [String], in text: String) -> Bool { list.contains { text.contains(" \($0) ") } }

        if any(["the strokes"], in: who + name) { return .strokes }

        let spanishArtist = any(spanishArtists, in: who + name)
        let urban = any(urbanArtists, in: who + name) || any(urbanGenres, in: kind)
        let makina = any(makinaWords, in: all + kind)
        let hard = any(hardWords, in: all + kind) || any(hardArtists, in: who + name)
        let remix = any(["remix", "rmx", "edit remix", "bootleg", "mashup"], in: name)
        let spanish = spanishArtist || isSpanish(title, name) || any(["flamenco", "rumba", "spanish", "espanol"], in: kind)

        if any(mixArtists, in: who + name) { return .mix }
        if spanishArtist && (makina || hard || remix) { return .mix }
        if makina { return .makina }
        if hard { return spanish && !any(hardArtists, in: who) ? .mix : .hard }
        if urban { return .urban }
        if spanishArtist { return .spanish }
        if any(indieArtists, in: who + name) || any(["indie", "alternative", "alternativa", "post punk", "shoegaze", "garage rock"], in: kind) {
            return spanish ? .spanish : .indie
        }
        if spanish { return .spanish }
        if any(["electronic", "dance", "electronica"], in: kind) { return .hard }
        return isEnglish(name) || any(englishArtists, in: who) ? .english : .other
    }

    /// Minúsculas, sin tildes ni signos y con un espacio a cada lado, para buscar palabras enteras.
    private static func words(_ text: String) -> String {
        let plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "es"))
        let parts = plain.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        return parts.isEmpty ? "" : " " + parts.joined(separator: " ") + " "
    }

    private static func count(_ list: Set<String>, _ text: String) -> Int {
        text.split(separator: " ").filter { list.contains(String($0)) }.count
    }

    private static func isSpanish(_ raw: String, _ text: String) -> Bool {
        if raw.lowercased().contains(where: { "ñ¿¡".contains($0) }) { return true }
        let es = count(["el", "los", "las", "un", "una", "mi", "tu", "que", "por", "para", "como", "sin", "del", "yo", "quiero", "cuando", "vida",
                        "amor", "noche", "corazon", "calle", "mas", "donde", "siempre", "nunca", "la", "de", "en", "y", "se"], text)
        return es > count(englishWords, text)
    }

    private static func isEnglish(_ text: String) -> Bool { count(englishWords, text) > 0 }

    private static let englishWords: Set<String> = ["the", "you", "your", "my", "of", "and", "to", "in", "it", "i", "love", "is", "on", "for", "with",
                                               "this", "that", "dont", "don", "are", "all", "like", "go", "out", "up", "down", "girl", "night", "we"]
    private static let mixArtists = ["sargentodmt", "sitos brothers", "hoxy", "los ruinas", "el bobe", "monykillaa", "dj ogalla"]
    private static let spanishArtists = [
        "fito", "fitipaldis", "melendi", "extremoduro", "robe", "estopa", "los delinquentes", "el canto del loco", "pereza", "fondo flamenco",
        "platero y tu", "marea", "leiva", "la fuga", "el arrebato", "cafe quijano", "maldita nerea", "efecto pasillo", "antonio orozco", "nena daconte",
        "camela", "la hungara", "javi guzman", "juanes", "chayanne", "heroes del silencio", "los rodriguez", "joaquin sabina", "la oreja de van gogh",
        "hombres g", "mecano", "vetusta morla", "love of lesbian", "izal", "barricada", "rosendo", "los suaves", "albertucho", "poncho k",
        "sinkope", "los chichos", "los chunguitos", "camaron", "muchachito", "arde bogota", "viva suecia", "carolina durante"]
    private static let makinaWords = ["makina", "makineros", "makinero", "makinando", "masia", "pont aeri", "bakalao", "cantaditas", "newstyle", "newstyleras",
                                      "newstyler", "xque", "chasis", "scorpia", "hermanos kapiya", "hnos kapiya", "dj konik", "pastis", "buenri", "dj sisu",
                                      "ruboy", "marian dacal", "skudero", "xavi metralla", "metralla", "wakan dj", "poxistyle", "toni massama", "jumpstyle",
                                      "dj ruboy", "sistema 3", "vulkan", "tekstyle"]
    private static let hardWords = ["techno", "tekno", "tekkno", "tekk", "hardtekk", "hardtechno", "hardstyle", "hardcore", "frenchcore", "gabber", "gabba",
                                    "rawstyle", "uptempo", "rave", "schranz", "acid", "industrial techno", "speedcore", "hard dance", "hard house", "ravetok"]
    private static let hardArtists = ["toxic machinery", "vieze asbak", "zentryc", "fantasm", "angerfist", "dr peacock", "brutalismus 3000", "nico moreno",
                                      "creeds", "gonzi", "basswell", "onlynumbers", "neika", "dikke baap", "knurft", "zapravka", "neophyte", "dj paul",
                                      "tha playah", "deadly guns", "n vitral", "gravedgr", "tnmn", "area one", "thiso", "kirk", "ragetrain", "dnns", "blk",
                                      "rotterdam terror corps", "lil texas", "pat b", "tnt", "technoboy", "tuneboy", "zatox", "warface", "holy priest",
                                      "klofama", "amygdala", "parkineos", "i hate models", "sara landry", "charlie sparks", "dyen", "jayron", "beauz",
                                      "faithless", "jerome molnar", "the purge", "girltekk", "mad dog", "dj isaac", "panic", "showtek", "dj bax",
                                      "restricted", "marlon hoffstadt", "luciid", "karah", "juul exler", "a b p", "indecent noise"]
    private static let urbanArtists = ["al safir", "jarfaiter", "el jincho", "blessed013", "petit ribery", "mayo 214", "dirty porko", "morad", "l gante",
                                       "bizarrap", "milo j", "bad bunny", "myke towers", "natos", "waor", "natos y waor", "fernandocosta", "denom", "kaydy cain",
                                       "cecilio g", "camin", "eladio carrion", "rauw alejandro", "tego calderon", "karol g", "quevedo", "matasvandals",
                                       "omerta", "lopes", "otein", "taaseer", "nadal 015", "young class", "kream", "ghettoboy", "chucky73", "black marfil",
                                       "dani flakko", "daniflakko", "cota 061", "ivancano", "arce", "neutro shorty", "hamza zaidi", "anuel aa", "duki", "yenda"]
    private static let urbanGenres = ["rap", "hip hop", "trap", "reggaeton", "urbano", "urban", "latin urban", "drill", "urbano latino"]
    private static let indieArtists = ["arctic monkeys", "surf curse", "franz ferdinand", "the cure", "interpol", "the voidz", "julian casablancas", "the killers",
                                       "tame impala", "the libertines", "kings of leon", "yeah yeah yeahs", "phoenix", "mgmt", "foals", "the kooks",
                                       "two door cinema club", "albert hammond jr", "the hives", "bloc party", "the growlers", "mac demarco", "joy division",
                                       "the smiths", "radiohead", "fontaines d c", "cage the elephant", "the black keys", "wallows", "suki waterhouse", "bloc party"]
    private static let englishArtists = ["daft punk", "lana del rey", "olivia rodrigo", "passenger", "nicki minaj", "alexandra stan", "bee gees", "sia", "p nk", "apparat"]
}
