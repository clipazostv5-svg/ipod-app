"""PC de mentira para probar la app en el simulador: dos canciones y tres canales inventados."""
import io
import json
import struct
import sys
import tempfile
import threading
import wave
import zlib
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parents[1]))
import servidor
from clipazos import Clipazos

HOY = datetime.now(timezone.utc)
VISITAS = {"a": [171, 206, None, 40, 131, 300, 80, 0, 95, 410, 220, 60, 150, 131], "b": [500, 222, 849, None, None, 120, 340, 90, 60, 700, None, 231, 180, 74],
           "c": [None] * 14}


def canal(i, nombre, **mas):
    dias = [(HOY.astimezone().date() - timedelta(days=13 - n)).isoformat() for n in range(14)]
    visitas = {d: v for d, v in zip(dias, VISITAS[i]) if v is not None}
    semana = sum(v or 0 for v in VISITAS[i][-7:]) if visitas else None
    return {"id": i, "name": nombre, "online": True, "paused": False, "running": False, "step": "", "week_views": semana, "prev_views": 900 if visitas else None,
            "week_videos": 9, "yt_subs": 19, "yt_views": 7382, "tt_followers": 4, "tt_likes": 84, "review": 2, "programados": 3, "errors": 0, "per_day": visitas,
            "best": {"t": "El vídeo inventado que más ha gustado", "s": 1481} if visitas else None, **mas}


CANALES = [canal("a", "Canal de prueba", running=True, step="Montando un vídeo"), canal("b", "Otro canal inventado", yt_subs=1250, yt_views=11804, tt_followers=59, tt_likes=5069), canal("c", "Los Garabatos de Prueba", online=False, paused=True, yt_views=1234567, tt_likes=128400, yt_subs=10250)]
VIDEOS = [{"cid": "ab"[n % 2], "id": str(n), "title": f"Vídeo de prueba con un título algo largo número {n}", "when": (HOY + timedelta(hours=h)).isoformat(),
           "yt_views": yt, "tt_views": tt, "thumb": f"/api/hub/file/a/{n}.png"} for n, (h, yt, tt) in enumerate(((20, None, None), (0, 111, 20), (0, 74, None), (0, None, None), (-24, 231, None), (-48, 40, 3)))]


ESTADO = {str(n): "review" for n in range(100, 105)}   # los que esperan aprobación
VIDEO = Path(__file__).with_name("video.mp4").read_bytes()


def nuevos(estado):
    return [{"cid": "ab"[int(i) % 2], "channel": ["Canal de prueba", "Otro canal inventado"][int(i) % 2], "id": i, "title": f"Vídeo nuevo número {int(i) - 99}", "when": HOY.isoformat(),
             "scheduled": None, "thumb": f"/api/hub/file/a/{int(i) - 99}.png", "video": f"/api/hub/file/a/{i}.mp4"} for i, e in ESTADO.items() if e == estado]


def png(n):
    fila = bytes([0]) + bytes((60 + 30 * n, 60, 200 - 25 * n)) * 9
    trozo = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    return b"\x89PNG\r\n\x1a\n" + trozo(b"IHDR", struct.pack(">IIBBBBB", 9, 16, 8, 2, 0, 0, 0)) + trozo(b"IDAT", zlib.compress(fila * 16)) + trozo(b"IEND", b"")


class Falso(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/hub":
            d = json.dumps(CANALES).encode()
        elif "status=review" in self.path or "status=ready" in self.path:
            d = json.dumps(nuevos("review" if "review" in self.path else "ready")).encode()
        elif self.path.endswith(".mp4"):
            return self.trozo()
        elif self.path.startswith("/api/hub/videos"):
            d = json.dumps(VIDEOS).encode()
        else:
            d = png(int(Path(self.path).stem))
        self.send_response(200)
        self.send_header("Content-Length", str(len(d)))
        self.end_headers()
        self.wfile.write(d)


    def trozo(self):
        a, _, b = self.headers.get("Range", "bytes=0-").removeprefix("bytes=").partition("-")
        a, b = int(a), min(int(b or len(VIDEO)), len(VIDEO) - 1)
        self.send_response(206)
        for k, v in {"Content-Type": "video/mp4", "Accept-Ranges": "bytes", "Content-Range": f"bytes {a}-{b}/{len(VIDEO)}", "Content-Length": str(b - a + 1)}.items():
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(VIDEO[a:b + 1])

    def do_POST(self):
        d = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        if self.path.endswith("/delete"):
            ESTADO.pop(self.path.split("/")[-2])
        else:
            ESTADO[d["id"]] = "ready" if self.path.endswith("aprobar") else "review"
        self.send_response(200)
        self.send_header("Content-Length", "2")
        self.end_headers()
        self.wfile.write(b"{}")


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
