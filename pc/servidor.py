"""Sirve la carpeta de música al iPod por la red local. Solo lectura y con código.

Uso: python servidor.py [carpeta] [puerto]
"""
import hashlib
import hmac
import json
import secrets
import shutil
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

FORMATOS = {".mp3", ".m4a", ".aac", ".wav", ".flac", ".aif", ".aiff", ".caf"}
CODIGO_TXT = Path(__file__).with_name("codigo.txt")


def codigo():
    if not CODIGO_TXT.exists():
        CODIGO_TXT.write_text(secrets.token_hex(4), encoding="utf-8")
    return CODIGO_TXT.read_text(encoding="utf-8").strip()


def canciones(carpeta):
    """id -> (nombre en el iPod, ruta). Los nombres repetidos llevan un sufijo estable."""
    salida, usados = {}, set()
    for ruta in sorted(p for p in carpeta.rglob("*") if p.is_file() and p.suffix.lower() in FORMATOS):
        clave = hashlib.sha256(ruta.relative_to(carpeta).as_posix().encode()).hexdigest()[:16]
        nombre = ruta.name
        if nombre.lower() in usados:
            nombre = f"{ruta.stem} ({clave[:6]}){ruta.suffix}"
        usados.add(nombre.lower())
        salida[clave] = (nombre, ruta)
    return salida


def crear(carpeta, puerto, clave, host="0.0.0.0"):
    class Peticion(BaseHTTPRequestHandler):
        timeout = 60

        def do_GET(self):
            if not hmac.compare_digest(self.headers.get("X-Codigo", "").encode(), clave.encode()):
                return self.send_error(403)
            lista = canciones(carpeta)
            if self.path == "/canciones":
                datos = json.dumps([{"id": i, "nombre": n, "bytes": r.stat().st_size} for i, (n, r) in lista.items()]).encode()
                self.cabecera("application/json", len(datos))
                return self.wfile.write(datos)
            encontrada = lista.get(self.path.removeprefix("/cancion/"))
            if not encontrada:
                return self.send_error(404)
            with encontrada[1].open("rb") as f:
                self.cabecera("application/octet-stream", encontrada[1].stat().st_size)
                shutil.copyfileobj(f, self.wfile, 256 * 1024)

        def cabecera(self, tipo, largo):
            self.send_response(200)
            self.send_header("Content-Type", tipo)
            self.send_header("Content-Length", str(largo))
            self.end_headers()

    return ThreadingHTTPServer((host, puerto), Peticion)


if __name__ == "__main__":
    carpeta = Path(sys.argv[1] if len(sys.argv) > 1 else Path.home() / "Music" / "iPod").resolve()
    puerto = int(sys.argv[2]) if len(sys.argv) > 2 else 8020
    carpeta.mkdir(parents=True, exist_ok=True)
    print(f"Carpeta: {carpeta}\nPuerto: {puerto}\nCodigo: {codigo()}", flush=True)
    crear(carpeta, puerto, codigo()).serve_forever()
