"""Saca el audio de los vídeos de una carpeta y lo deja listo en Music/iPod, con título, disco y portada.

Uso: python ordenar.py ORIGEN DESTINO [arreglos.json]
arreglos.json: {"nombre del archivo sin extensión": ["Artista", "Título"], con el número del disco en Apple si hace falta, o null para saltarlo}
Los originales no se tocan.
"""
import json
import re
import subprocess
import sys
import tempfile
import time
import unicodedata
import urllib.parse
import urllib.request
from pathlib import Path

from musica import SIN_VENTANA, por_nombre

AUDIO = {".mp4", ".m4a", ".mp3", ".webm", ".mov", ".opus", ".ogg", ".flac", ".wav", ".aac"}


def llano(t):
    t = unicodedata.normalize("NFD", t.lower())
    return " ".join(re.findall(r"[a-z0-9]+", "".join(c for c in t if not unicodedata.combining(c)).replace("'", "")))


def limpio(nombre):
    n = re.sub(r"\s*\(\d{1,2}\)$", "", nombre)  # copia repetida
    n = re.sub(r"\s*[\(\[][^\)\]]*\b(official|oficial|audio|videoclip|lyrics?|letra|visualizer|hd|4k)\b[^\)\]]*[\)\]]", "", n, flags=re.I)
    return por_nombre(n)


def del_disco(numero, titulo):
    """La canción dentro de un disco concreto; si no aparece, al menos el disco."""
    try:
        with urllib.request.urlopen(f"https://itunes.apple.com/lookup?id={int(numero)}&country=es&entity=song", timeout=20) as r:
            lista = json.load(r)["results"]
    except (OSError, ValueError):
        return None
    return next((x for x in lista if llano(x.get("trackName", "")) == llano(titulo)), lista[0] if lista else None)


def ficha(artista, titulo):
    return _ficha(artista, titulo, "es") or _ficha(artista, titulo, "us")


def _ficha(artista, titulo, pais):
    """Disco y portada de la tienda de Apple, solo si coinciden artista y título."""
    base = re.sub(r"\s*[\(\[].*?[\)\]]|\s+(ft|feat)\.? .*$", "", titulo, flags=re.I).strip()
    q = urllib.parse.urlencode({"term": f"{artista} {base}", "country": pais, "entity": "song", "limit": 100})
    try:
        with urllib.request.urlopen("https://itunes.apple.com/search?" + q, timeout=20) as r:
            lista = json.load(r)["results"]
    except (OSError, ValueError) as e:
        print("  sin respuesta de la tienda:", e)
        return None
    primero = llano(re.split(r",|&| x | y ", artista)[0])
    buenos = [x for x in lista if primero and primero in llano(x["artistName"])
              and llano(re.sub(r"\s*[\(\[].*", "", x["trackName"])) == llano(base)]
    # mejor el disco original que un recopilatorio o un directo
    buenos.sort(key=lambda x: (bool(re.search(r"live|directo|collection|singles|hits|exitos", llano(x["collectionName"]))),
                               x.get("trackCount", 0) < 5, x["releaseDate"]))
    return buenos[0] if buenos else None


def main(origen, destino, arreglos):
    destino.mkdir(parents=True, exist_ok=True)
    vistos, sin_foto = set(), []
    for f in sorted(p for p in origen.rglob("*") if p.suffix.lower() in AUDIO):
        clave = " ".join(re.sub(r"\s*\(\d{1,2}\)$", "", unicodedata.normalize("NFKC", f.stem)).split())
        if clave in arreglos and arreglos[clave] is None:
            print("SALTADA ", f.name)
            continue
        artista, titulo, *disco = arreglos.get(clave) or limpio(clave)
        if llano(artista + titulo) in vistos:
            print("REPETIDA", f.name)
            continue
        vistos.add(llano(artista + titulo))
        nombre = re.sub(r'[<>:"/\\|?*]', "", f"{artista} - {titulo}" if artista else titulo).strip(" .")
        final = destino / f"{nombre}.m4a"
        if final.exists():
            print("YA ESTÁ ", nombre)
            continue
        x = del_disco(disco[0], titulo) if disco else ficha(artista, titulo) if artista else None
        time.sleep(3)  # la tienda admite unas 20 consultas por minuto
        with tempfile.TemporaryDirectory() as tmp:
            foto, sale = Path(tmp) / "f.jpg", Path(tmp) / "s.m4a"
            if x:
                try:
                    with urllib.request.urlopen(x["artworkUrl100"].replace("100x100", "600x600"), timeout=20) as r:
                        foto.write_bytes(r.read())
                except OSError:
                    pass
            if not foto.exists():  # un fotograma del propio vídeo
                sin_foto.append(nombre)
                subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-y", "-ss", "20", "-i", str(f), "-frames:v", "1",
                                "-vf", "crop='min(iw,ih)':'min(iw,ih)',scale=600:600", str(foto)], capture_output=True, creationflags=SIN_VENTANA)
            codec = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "stream=codec_name", "-of", "csv=p=0", str(f)],
                                   capture_output=True, text=True, creationflags=SIN_VENTANA).stdout.strip()
            if not codec:
                print("SIN AUDIO", f.name)
                continue
            orden = ["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", str(f)]
            hay = foto.exists() and foto.stat().st_size > 0
            orden += ["-i", str(foto)] if hay else []
            orden += ["-map", "0:a:0"] + (["-map", "1:v:0", "-c:v", "copy", "-disposition:v:0", "attached_pic"] if hay else [])
            orden += ["-c:a", "copy"] if codec == "aac" else ["-c:a", "aac", "-b:a", "256k"]
            datos = {"title": titulo, "artist": artista, "album": x["collectionName"] if x else "", "genre": x["primaryGenreName"] if x else ""}
            for k, v in datos.items():
                orden += ["-metadata", f"{k}={v}"] if v else []
            r = subprocess.run(orden + [str(sale)], capture_output=True, text=True, creationflags=SIN_VENTANA)
            if r.returncode:
                print("FALLO   ", f.name, r.stderr[:200])
                continue
            final.write_bytes(sale.read_bytes())
        print("LISTA   ", nombre, "|", datos["album"] or "sin disco", "|", datos["genre"])
    print("Portada sacada del vídeo:", sin_foto or "ninguna")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    main(Path(sys.argv[1]), Path(sys.argv[2]), json.loads(Path(sys.argv[3]).read_text(encoding="utf-8")) if len(sys.argv) > 3 else {})
