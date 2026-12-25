"""Habla con la app del iPod por la red de casa: música y Clipazos.

El código nunca viaja: cada petición va firmada con él, caduca y no se puede repetir.

Uso: python servidor.py [carpeta de música] [puerto]
"""
import base64
import hashlib
import hmac
import json
import os
import secrets
import shutil
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from clipazos import Apagado, Clipazos, Rechazado
from musica import Musica

DATOS = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "MiIpod"


def codigo():
    f = DATOS / "codigo.txt"
    if not f.exists():
        DATOS.mkdir(parents=True, exist_ok=True)
        f.write_text(base64.b32encode(secrets.token_bytes(8)).decode()[:12].lower(), encoding="utf-8")
    return f.read_text(encoding="utf-8").strip()


MARGEN = 120  # segundos que vale una firma


def firma(clave, metodo, ruta, hora, cuerpo=b""):
    texto = f"{metodo}\n{ruta}\n{hora}\n{hashlib.sha256(cuerpo).hexdigest()}"
    return hmac.new(clave.encode(), texto.encode(), hashlib.sha256).hexdigest()


def crear(musica, clipazos, clave, host="0.0.0.0", puerto=8020):
    usadas, cerrojo = {}, threading.Lock()

    class Peticion(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"
        timeout = 60

        def permitido(self, cuerpo=b""):
            hora, dada = self.headers.get("X-Hora", ""), self.headers.get("X-Firma", "")
            buena = firma(clave, self.command, self.path, hora, cuerpo)
            fallo = "El código no es correcto"
            if hmac.compare_digest(dada.encode(), buena.encode()):
                ahora = time.time()
                try:
                    desfase = abs(ahora - int(hora.split(".")[0]))
                except ValueError:
                    desfase = MARGEN + 1
                fallo = "La hora del iPod y la del PC no coinciden"
                if desfase <= MARGEN:
                    with cerrojo:
                        for f in [f for f, t in usadas.items() if ahora - t > 2 * MARGEN]:
                            del usadas[f]
                        repetida = buena in usadas
                        usadas[buena] = ahora
                    if not repetida:
                        return True
                    fallo = "Petición repetida"
            self.close_connection = True
            self.json(403, {"detail": fallo})
            return False

        def do_GET(self):
            try:
                if self.path.startswith("/v/"):
                    return self.foto()
                if not self.permitido():
                    return
                if self.path == "/canciones":
                    lista = [{"id": i, "nombre": n, "bytes": r.stat().st_size, "version": v,
                              "letra": musica.letras.get(i, (None, None))[1]} for i, (n, r, v) in list(musica.listas.items()) if r.exists()]
                    return self.json(200, {"canciones": lista, "preparando": musica.pendientes, "errores": list(musica.errores.values())})
                if self.path.startswith("/cancion/"):
                    return self.cancion(self.path.removeprefix("/cancion/"))
                if self.path.startswith("/letra/"):
                    return self.letra(self.path.removeprefix("/letra/"))
                if self.path == "/clipazos/panel":
                    return self.json(200, clipazos.panel())
                self.json(404, {"detail": "No existe"})
            except Apagado as e:
                self.json(503, {"detail": str(e)})

        def do_POST(self):
            """Las únicas órdenes que hay: las de la persona que está viendo un vídeo por aprobar."""
            try:
                largo = int(self.headers.get("Content-Length") or 0)
            except ValueError:
                largo = -1
            if not 0 <= largo <= 4096:
                self.close_connection = True
                return self.json(413, {"detail": "Petición demasiado grande"})
            cuerpo = self.rfile.read(largo)
            if not self.permitido(cuerpo):
                return
            nombre = self.path.removeprefix("/clipazos/")
            if self.path not in ("/clipazos/aprobar", "/clipazos/deshacer", "/clipazos/borrar"):
                return self.json(404, {"detail": "No existe"})
            try:
                datos = json.loads(cuerpo)
                self.json(200, clipazos.orden(nombre, datos if isinstance(datos, dict) else {}))
            except ValueError:
                self.json(400, {"detail": "No se entiende la petición"})
            except Rechazado as e:
                self.json(409, {"detail": str(e)})
            except Apagado as e:
                self.json(503, {"detail": str(e)})

        def cancion(self, clave_cancion):
            encontrada = musica.listas.get(clave_cancion)
            if not encontrada or not encontrada[1].exists():
                return self.json(404, {"detail": "Esa canción ya no está"})
            with encontrada[1].open("rb") as f:
                self.cabeceras(200, "application/octet-stream", os.fstat(f.fileno()).st_size)
                self.enviar(f)

        def letra(self, clave_cancion):
            try:
                datos = musica.letras[clave_cancion][0].read_bytes()
            except (KeyError, OSError):
                return self.json(404, {"detail": "Esa letra ya no está"})
            try:
                texto = datos.decode("utf-8-sig")
            except UnicodeDecodeError:
                texto = datos.decode("cp1252", "replace")
            datos = texto.encode()
            self.cabeceras(200, "text/plain; charset=utf-8", len(datos))
            self.enviar_bytes(datos)

        def foto(self):
            par = clipazos.archivo(self.path, self.headers.get("Range"))  # el vídeo se pide a trozos
            if not par:
                return self.json(403, {"detail": "Enlace no válido"})
            con, r = par
            try:
                self.cabeceras(r.status, r.headers.get("Content-Type", "application/octet-stream"), int(r.headers.get("Content-Length") or 0),
                               {k: r.headers[k] for k in ("Accept-Ranges", "Content-Range") if r.headers.get(k)})
                self.enviar(r)
            finally:
                con.close()

        def enviar(self, origen):
            try:
                shutil.copyfileobj(origen, self.wfile, 256 * 1024)
            except OSError:  # el iPod ha cortado (pasa al saltar de vídeo)
                self.close_connection = True

        def cabeceras(self, estado, tipo, largo, mas=None):
            self.send_response(estado)
            for k, v in {"Content-Type": tipo, "Content-Length": str(largo), **(mas or {})}.items():
                self.send_header(k, v)
            self.end_headers()

        def json(self, estado, datos):
            cuerpo = json.dumps(datos, ensure_ascii=False).encode()
            self.cabeceras(estado, "application/json; charset=utf-8", len(cuerpo))
            self.enviar_bytes(cuerpo)

        def enviar_bytes(self, cuerpo):
            try:
                self.wfile.write(cuerpo)
            except OSError:
                self.close_connection = True

        def log_message(self, *a):
            pass

    return ThreadingHTTPServer((host, puerto), Peticion)


if __name__ == "__main__":
    carpeta = Path(sys.argv[1] if len(sys.argv) > 1 else Path.home() / "Music" / "iPod").resolve()
    puerto = int(sys.argv[2]) if len(sys.argv) > 2 else 8020
    clave = codigo()
    m = Musica(carpeta, DATOS / "preparada")
    m.vigilar()
    print(f"Música: {carpeta}\nPuerto: {puerto}\nCódigo: {clave}", flush=True)
    crear(m, Clipazos(Path.home() / "clipazos-bot", clave), clave, puerto=puerto).serve_forever()
