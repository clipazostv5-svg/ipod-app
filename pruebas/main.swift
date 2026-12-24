import Foundation

let cases: [(String, String, String, Folder)] = [
    ("Reptilia", "The Strokes", "", .strokes), ("The Adults Are Talking", "The Strokes", "Alternative", .strokes),
    ("The Strokes - Selfless", "Artista desconocido", "", .strokes),
    ("GODZILLA", "Fantasm", "", .hard), ("One More Night (HardTekk)", "GIRLTEKK", "", .hard), ("Applause", "Vieze Asbak y Toxic Machinery", "", .hard),
    ("Kernkraft 400 (HardTekk)", "TEKKCAT", "", .hard), ("Romantika", "Brutalismus 3000", "", .hard), ("Algo", "Nadie", "Hard Techno", .hard),
    ("Kick That Ass", "Hermanos Kapiya", "", .makina), ("Universo Makina", "Pastis,Buenri,Dj Sisu", "", .makina), ("Pont Aeri - Close my eyes", "x", "", .makina),
    ("La Potra VS Masia (VERSIÓN ORIGINAL)", "Arturo Indigo", "", .makina),
    ("Sé lo que hicisteis - Melendi (TECHNO REMIX REMASTERED)", "Empi", "", .mix), ("Princesa - Fondo Flamenco (Picazo Remix)", "Alejandro Picazo", "", .mix),
    ("Antes de que cuente diez - Fito & Fitipaldis (HARDSTYLE REMIX)", "Empi", "", .mix), ("Oración Ravera", "SargentoDMT", "", .mix),
    ("K DE KETAMINA", "SITOS BROTHERS", "", .mix), ("Por la boca vive el pez (A-Loop Remix)", "Fito", "", .mix),
    ("Por la boca vive el pez", "Fito y Fitipaldis", "", .spanish), ("Vuelvo A Traficar", "Melendi", "", .spanish), ("Bribriblibli", "Extremoduro", "", .spanish),
    ("La ley innata", "Robe", "Rock", .spanish), ("Vacaciones", "Estopa", "", .spanish), ("El aire de la calle", "Los Delinqüentes", "", .spanish),
    ("La Camisa Negra", "Juanes", "", .spanish), ("Haram", "Al Safir", "", .urban), ("Mátalos", "Jarfaiter", "", .urban), ("Tal", "Cual", "Hip-Hop/Rap", .urban),
    ("Freaks", "Surf Curse", "", .indie), ("Take Me Out", "Franz Ferdinand", "", .indie), ("Boys Don't Cry", "The Cure", "", .indie),
    ("Summertime Sadness", "Lana Del Rey", "", .english), ("Let Her Go", "Passenger", "", .english), ("ПОТОЛОК", "Alguien", "", .other),
    ("Robert", "Roberto", "", .other)
]
var bad = 0
for (title, artist, genre, want) in cases {
    let got = Folder.guess(title: title, artist: artist, genre: genre)
    if got != want { bad += 1; print("MAL: \(title) / \(artist): \(got.title), esperaba \(want.title)") }
}

let synced = Lyrics("[ti:x]\n[offset:500]\n[00:02.50]uno\n[00:05.00][01:10.0]dos\n\n")
if synced.lines.map(\.text) != ["uno", "dos", "dos"] || synced.lines.map({ $0.time ?? -1 }) != [2, 4.5, 69.5] { bad += 1; print("MAL: letra con tiempos", synced.lines) }
if synced.active(at: 1) != nil || synced.active(at: 3) != 0 || synced.active(at: 80) != 2 { bad += 1; print("MAL: línea activa") }
let plain = Lyrics("hola\n\nadiós")
if plain.synced || plain.lines.count != 3 { bad += 1; print("MAL: letra sin tiempos") }
print(bad == 0 ? "TODO BIEN" : "\(bad) FALLOS")
exit(bad == 0 ? 0 : 1)
