"""Prepara la música: rellena títulos que faltan, pone carátula y convierte lo que el iPod no lee.

Nunca toca los originales: lo que haya que cambiar se guarda en una copia aparte.
"""
import hashlib
import json
import re
import subprocess
import threading
import time
from pathlib import Path

DIRECTOS = {".mp3", ".m4a", ".flac", ".wav", ".aif", ".aiff", ".aac", ".caf"}
CON_ETIQUETAS = {".mp3", ".m4a", ".flac"}
CONVERTIR = {".ogg", ".opus", ".wma", ".webm", ".mka", ".ape", ".wv"}
CARPETAS = {"the strokes", "hard techno", "makina", "español + techno", "música española", "rap y urbano", "indie", "música inglesa"}  # las de la app
PORTADAS = ("cover.jpg", "folder.jpg", "portada.jpg", "cover.png", "folder.png", "portada.png")
SIN_VENTANA = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def por_nombre(nombre):
    """«03 - Artista - Título (Official Video)» -> (artista, título)."""
    n = re.sub(r"[_\s]+", " ", nombre).strip()
    n = re.sub(r"\s*[\(\[](official|lyrics?|audio|video|videoclip|hd|hq|4k|visualizer)\b[^\)\]]*[\)\]]", "", n, flags=re.I)
    n = re.sub(r"^\d{1,3}\s*[-.]\s+", "", n).strip()
    artista, sep, titulo = n.partition(" - ")
    return (artista.strip(), titulo.strip()) if sep and artista.strip() and titulo.strip() else ("", n or nombre)


def mirar(ruta):
    r = subprocess.run(["ffprobe", "-v", "error", "-show_format", "-show_streams", "-of", "json", str(ruta)],
                       capture_output=True, timeout=60, creationflags=SIN_VENTANA)
    d = json.loads(r.stdout or b"{}")
    pistas = d.get("streams", [])
    if not any(s.get("codec_type") == "audio" for s in pistas):
        raise ValueError("no tiene audio")
    etiquetas = {}
    for bloque in (*pistas, d.get("format", {})):
        etiquetas.update({k.lower(): v for k, v in bloque.get("tags", {}).items()})
    return etiquetas, any(s.get("codec_type") == "video" for s in pistas)


class Musica:
    def __init__(self, entrada: Path, cache: Path):
        self.entrada, self.cache = entrada, cache
        self.listas, self.letras, self.errores, self.pendientes = {}, {}, {}, 0
        self._hechas = {}  # clave de versión -> archivo que se sirve
        entrada.mkdir(parents=True, exist_ok=True)
        cache.mkdir(parents=True, exist_ok=True)

    def vigilar(self):
        def bucle():
            while True:
                try:
                    self.repasar()
                except OSError as e:
                    print("Música:", e, flush=True)
                time.sleep(4)
        threading.Thread(target=bucle, daemon=True).start()

    def repasar(self, espera=3):
        rutas = sorted(p for p in self.entrada.rglob("*") if p.is_file() and p.suffix.lower() in DIRECTOS | CONVERTIR)
        nuevas, letras, errores, usados, versiones = {}, {}, {}, set(), set()
        self.pendientes = len(rutas)
        for ruta in rutas:
            self.pendientes -= 1
            datos = ruta.stat()
            if time.time() - datos.st_mtime < espera:  # aún se está copiando
                self.pendientes += 1
                continue
            rel = ruta.relative_to(self.entrada).as_posix()
            clave = hashlib.sha256(rel.encode()).hexdigest()[:16]
            portada = next((ruta.parent / n for n in PORTADAS if (ruta.parent / n).is_file()), None) if ruta.parent != self.entrada else None
            marca = f"{rel}|{datos.st_size}|{datos.st_mtime_ns}|{portada.stat().st_mtime_ns if portada else 0}"
            version = hashlib.sha256(marca.encode()).hexdigest()[:20]
            versiones.add(version)
            try:
                if version not in self._hechas:
                    self._hechas[version] = self._preparar(ruta, portada, version)
            except (OSError, ValueError, subprocess.SubprocessError) as e:
                self._hechas[version] = None
                print(f"No se puede preparar {ruta.name}: {e}", flush=True)
            final = self._hechas[version]
            if final is None:
                errores[clave] = ruta.name
                continue
            nombre = ruta.stem + final.suffix.lower()
            if nombre.lower() in usados:
                nombre = f"{ruta.stem} ({clave[:6]}){final.suffix.lower()}"
            usados.add(nombre.lower())
            nuevas[clave] = (nombre, final, version)
            letra = next((ruta.with_suffix(s) for s in (".lrc", ".txt") if ruta.with_suffix(s).is_file()), None)
            if letra and 0 < (info := letra.stat()).st_size <= 200_000:
                letras[clave] = (letra, f"{info.st_size}-{info.st_mtime_ns}")
        self.listas, self.letras, self.errores = nuevas, letras, errores
        self._hechas = {v: f for v, f in self._hechas.items() if v in versiones}
        for f in self.cache.glob("*"):  # copias de canciones que ya no están (la carpeta es solo nuestra)
            if f.is_file() and f.stem.split(".")[0] not in versiones:
                f.unlink(missing_ok=True)

    def _preparar(self, ruta, portada, version):
        ext = ruta.suffix.lower()
        for f in self.cache.glob(version + ".*"):
            if ".tmp" not in f.name:
                return f
        etiquetas, tiene_foto = mirar(ruta)
        artista, titulo = por_nombre(ruta.stem)
        poner = {}
        if not etiquetas.get("title"):
            poner["title"] = titulo
        if not etiquetas.get("artist") and artista:
            poner["artist"] = artista
        grupo = ruta.relative_to(self.entrada).parts[0]
        if not etiquetas.get("genre") and grupo.lower() in CARPETAS:
            poner["genre"] = grupo
        convertir = ext in CONVERTIR
        foto = portada if portada and not tiene_foto and (convertir or ext in CON_ETIQUETAS) else None
        if not convertir and (ext not in CON_ETIQUETAS or not (poner or foto)):
            return ruta
        salida = ".m4a" if convertir else ext
        temporal, final = self.cache / f"{version}.tmp{salida}", self.cache / f"{version}{salida}"
        orden = ["ffmpeg", "-v", "error", "-nostdin", "-y", "-i", str(ruta)]
        if foto:
            orden += ["-i", str(foto)]
        orden += ["-map", "0:a:0"]
        if foto:
            orden += ["-map", "1:v:0", "-c:v", "mjpeg", "-vf", "scale='min(600,iw)':-2", "-disposition:v:0", "attached_pic"]
        elif tiene_foto and not convertir:
            orden += ["-map", "0:v:0", "-c:v", "copy", "-disposition:v:0", "attached_pic"]
        orden += ["-c:a", "aac", "-b:a", "256k"] if convertir else ["-c:a", "copy"]
        orden += ["-map_metadata", "0"]
        if convertir:  # ogg y opus guardan las etiquetas en la pista
            for k in ("title", "artist", "album", "genre"):
                if etiquetas.get(k):
                    poner[k] = etiquetas[k]
        for k, v in poner.items():
            orden += ["-metadata", f"{k}={v}"]
        if salida == ".mp3":
            orden += ["-id3v2_version", "3"]
        try:
            subprocess.run(orden + [str(temporal)], check=True, capture_output=True, timeout=600, creationflags=SIN_VENTANA)
            temporal.replace(final)
        finally:
            temporal.unlink(missing_ok=True)
        return final
