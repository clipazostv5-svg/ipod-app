"""PC de mentira para probar la app en el simulador: dos canciones y un canal inventado."""
import io
import json
import sys
import tempfile
import threading
import wave
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1]))
import servidor
from clipazos import Clipazos

CLIP = Path(__file__).with_name("clip.mp4").read_bytes()
CANAL = {"id": "x", "name": "Canal de prueba", "online": True, "paused": False, "running": True, "step": "Montando un vídeo",
         "week_views": 516, "review": 2, "queue": 1, "borradores": 3, "errors": 0}
VIDEOS = [{"cid": "x", "channel": "Canal de prueba", "id": f"ai:{i}", "status": "review", "title": f"Vídeo de prueba {i}", "caption": "Una descripción",
           "duration": 2.0, "when": "2026-12-25T12:00:00+00:00", "video": "/api/hub/file/x/clip.mp4", "thumb": "/api/hub/file/x/clip.jpg"} for i in (1, 2)]


class Falso(BaseHTTPRequestHandler):
    def do_GET(self):
        cab, estado = {}, 200
        if self.path == "/api/hub":
            d = json.dumps([CANAL]).encode()
        elif self.path.startswith("/api/hub/videos"):
            d = json.dumps(VIDEOS).encode()
        else:
            d, cab = CLIP, {"Content-Type": "video/mp4", "Accept-Ranges": "bytes"}
            if r := self.headers.get("Range"):
                a, b = r.removeprefix("bytes=").split("-")
                a, b = int(a), min(int(b or len(CLIP)), len(CLIP) - 1)
                d, estado, cab["Content-Range"] = CLIP[a:b + 1], 206, f"bytes {a}-{b}/{len(CLIP)}"
        self.send_response(estado)
        for k, v in {**cab, "Content-Length": str(len(d))}.items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(d)


class Musica:
    pendientes, errores = 0, {}


t = Path(tempfile.mkdtemp())
b = io.BytesIO()
with wave.open(b, "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(8000); w.writeframes(b"\0\0" * 80000)
(t / "a").write_bytes(b.getvalue())
Musica.listas = {"id1": ("Del PC.wav", t / "a", "v1"), "id2": ("Cancion de prueba 1.m4a", t / "a", "v1")}
falso = ThreadingHTTPServer(("127.0.0.1", 0), Falso)
(t / "letra").write_text("[00:01.00]Primera línea\n[00:03.00]Segunda línea", encoding="utf-8")
Musica.letras = {"id1": (t / "letra", "l1")}
threading.Thread(target=falso.serve_forever, daemon=True).start()
(t / "canales.json").write_text(json.dumps([{"id": "x", "port": falso.server_port}]))
servidor.crear(Musica, Clipazos(t, "clave-de-prueba"), "clave-de-prueba", "127.0.0.1", 8020).serve_forever()
