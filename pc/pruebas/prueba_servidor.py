"""Prueba música y puente con un Clipazos simulado. Uso: python pc/pruebas/prueba_servidor.py"""
import http.client
import json
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parents[1]))
import servidor
from clipazos import Clipazos
from musica import Musica, mirar, por_nombre

AHORA = datetime.now(timezone.utc)


ORDENES = []


class Falso(BaseHTTPRequestHandler):
    def do_POST(self):
        ORDENES.append((self.path, json.loads(self.rfile.read(int(self.headers["Content-Length"])))))
        mal = "malo" in str(ORDENES[-1])
        d = json.dumps({"detail": "YouTube no quiere"} if mal else {"ok": True}).encode()
        self.send_response(502 if mal else 200); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)

    def do_GET(self):
        if self.path == "/api/hub":
            d = json.dumps([{"id": "x", "name": "X", "review": 1, "ajustes": "privado", "best": {"t": "B", "s": 0},
                             "per_day": {datetime.now().date().isoformat(): 7}}]).encode()
        elif "status=review" in self.path or "status=ready" in self.path:
            base = {"cid": "x", "channel": "X", "title": "P", "video": "/api/hub/file/x/ai_1.mp4", "thumb": "/api/hub/file/x/ai_1.jpg", "when": AHORA.isoformat()}
            d = json.dumps([{**base, "id": "ai:1", "scheduled": None}] if "review" in self.path else
                           [{**base, "id": "r1", "scheduled": None}, {**base, "id": "r2", "scheduled": (AHORA + timedelta(hours=30)).isoformat()}]).encode()
        elif self.path.startswith("/api/hub/videos"):
            d = json.dumps([{"cid": "x", "id": str(h), "title": "T", "when": (AHORA + timedelta(hours=h)).isoformat(), "yt_views": yt, "tt_views": None,
                             "video": "/api/hub/file/x/1.mp4", "thumb": "/api/hub/file/x/ñ 1.jpg"} for h, yt in ((48, None), (24, None), (0, 5), (-24, None), (-999, 9))]).encode()
        else:
            d = b"0123456789"
            if self.headers.get("Range") == "bytes=2-4":
                self.send_response(206); self.send_header("Content-Range", "bytes 2-4/10"); self.send_header("Content-Length", "3"); self.end_headers(); return self.wfile.write(d[2:5])
        self.send_response(200); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)

    def log_message(self, *a): pass


assert por_nombre("03 - Mi Grupo - Mi canción (Official Video)") == ("Mi Grupo", "Mi canción")
assert por_nombre("suelta") == ("", "suelta")
assert por_nombre("99 Problemas") == ("", "99 Problemas")

with tempfile.TemporaryDirectory() as t:
    t = Path(t); ent = t / "in"; (ent / "disco").mkdir(parents=True)
    ff = ["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "sine=d=1"]
    subprocess.run(ff + [str(ent / "Ana - Sol.mp3")], check=True)
    subprocess.run(ff + ["-metadata", "title=Ya", "-metadata", "artist=Bien", str(ent / "bien.mp3")], check=True)
    subprocess.run(ff + ["-metadata", "title=Con título", str(ent / "disco" / "Leo - Mar.ogg")], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "color=red:s=900x900", "-frames:v", "1", str(ent / "disco" / "cover.jpg")], check=True)
    (ent / "Makina").mkdir()
    subprocess.run(ff + ["-metadata", "title=M", "-metadata", "artist=N", str(ent / "Makina" / "eme.mp3")], check=True)
    (ent / "bien.lrc").write_bytes("[00:01.00]Año".encode("cp1252"))
    (ent / "rota.mp3").write_bytes(b"nada")
    antes = {p: p.read_bytes() for p in ent.rglob("*") if p.is_file()}
    m = Musica(ent, t / "cache"); m.repasar(espera=0)
    por = {n: f for n, f, _ in m.listas.values()}
    assert set(por) == {"Ana - Sol.mp3", "bien.mp3", "Leo - Mar.m4a", "eme.mp3"}, por
    assert list(m.errores.values()) == ["rota.mp3"]
    e, _ = mirar(por["Ana - Sol.mp3"]); assert (e["title"], e["artist"]) == ("Sol", "Ana")
    assert mirar(por["eme.mp3"])[0]["genre"] == "Makina"
    assert por["bien.mp3"] == ent / "bien.mp3"
    e, foto = mirar(por["Leo - Mar.m4a"]); assert (e["title"], e["artist"], foto) == ("Con título", "Leo", True), (e, foto)
    assert antes == {p: p.read_bytes() for p in ent.rglob("*") if p.is_file()}, "se ha tocado un original"
    (ent / "Ana - Sol.mp3").unlink(); m.repasar(espera=0)
    assert len(m.listas) == 3 and len(list((t / "cache").iterdir())) == 2

    falso = ThreadingHTTPServer(("127.0.0.1", 0), Falso); threading.Thread(target=falso.serve_forever, daemon=True).start()
    (t / "canales.json").write_text(json.dumps([{"id": "x", "port": falso.server_port}]))
    s = servidor.crear(m, Clipazos(t, "abc"), "abc", "127.0.0.1", 0); threading.Thread(target=s.serve_forever, daemon=True).start()

    def pide(met, ruta, clave=None, hora=None, cuerpo=b"", firmado=None):
        c = http.client.HTTPConnection("127.0.0.1", s.server_port, timeout=10)
        cab = {}
        if clave:
            hora = hora or f"{int(time.time())}.{uuid.uuid4()}"
            cab = {"X-Hora": hora, "X-Firma": servidor.firma(clave, met, ruta, hora, cuerpo if firmado is None else firmado)}
        c.request(met, ruta, cuerpo or None, cab); r = c.getresponse(); d = r.read(); c.close()
        return r.status, d
    ok = {"clave": "abc"}
    st, d = pide("GET", "/canciones", **ok); lista = json.loads(d)["canciones"]
    assert st == 200 and all(len(pide("GET", "/cancion/" + x["id"], **ok)[1]) == x["bytes"] for x in lista)
    assert pide("GET", "/canciones", clave="mal")[0] == 403
    con_letra = [x for x in lista if x["letra"]]
    assert [x["nombre"] for x in con_letra] == ["bien.mp3"]
    assert pide("GET", "/letra/" + con_letra[0]["id"], **ok) == (200, "[00:01.00]Año".encode())
    assert pide("GET", "/letra/nada", **ok)[0] == 404 and pide("GET", "/letra/" + con_letra[0]["id"])[0] == 403
    fija = f"{int(time.time())}.x"
    assert [pide("GET", "/canciones", clave="abc", hora=fija)[0] for _ in range(2)] == [200, 403], "se puede repetir"
    assert pide("GET", "/canciones", clave="abc", hora=f"{int(time.time()) - 500}.x")[0] == 403, "no caduca"
    assert pide("GET", "/clipazos/panel")[0] == 403
    p = json.loads(pide("GET", "/clipazos/panel", **ok)[1]); canal = p["canales"][0]
    assert canal["tt_al"] is None
    assert "ajustes" not in canal and canal["mejor"] == {"titulo": "B", "visitas": 0}
    assert len(canal["dias"]) == 14 and canal["dias"][-1] == {"dia": p["hoy"], "visitas": 7, "yt": 5, "tt": None} and canal["dias"][0]["visitas"] is None
    assert [(v["id"], v["visitas"]) for v in p["videos"]] == [("0", 5), ("-24", None)], p["videos"]
    assert [v["id"] for v in p["proximos"]] == ["24", "r2", "48"] and [v["id"] for v in p["cola"]] == ["r1"]
    foto = p["videos"][0]["foto"]
    assert pide("GET", foto) == (200, b"0123456789")
    assert pide("GET", foto[:-1] + ("0" if foto[-1] != "0" else "1"))[0] == 403 and pide("GET", "/v/x/otro.mp4?f=")[0] == 403
    # Ver el vídeo a trozos y dar órdenes: solo las tres que hay, firmadas y sobre un vídeo concreto.
    pen, = p["pendientes"]; assert (pen["id"], pen["canal"]) == ("ai:1", "X") and pide("GET", pen["video"])[0] == 200
    c = http.client.HTTPConnection("127.0.0.1", s.server_port, timeout=10); c.request("GET", pen["video"], headers={"Range": "bytes=2-4"}); r = c.getresponse()
    assert (r.status, r.headers["Content-Range"], r.read()) == (206, "bytes 2-4/10", b"234"); c.close()
    manda = lambda orden, d, **k: pide("POST", "/clipazos/" + orden, cuerpo=json.dumps(d).encode(), **{**ok, **k})  # noqa: E731
    v = {"cid": "x", "id": "ai:1"}
    assert manda("aprobar", v)[0] == manda("aprobar", {**v, "cuando": "2027-01-01T10:00:00Z"})[0] == manda("deshacer", v)[0] == manda("borrar", v)[0] == 200
    assert ORDENES == [("/api/ch/x/api/estudio/aprobar", {"id": "ai:1"}), ("/api/ch/x/api/estudio/aprobar", {"id": "ai:1", "cuando": "2027-01-01T10:00:00Z"}),
                       ("/api/ch/x/api/estudio/retener", {"id": "ai:1"}), ("/api/ch/x/api/clips/ai%3A1/delete", {})], ORDENES
    hechas = len(ORDENES)
    assert manda("aprobar", v, clave=None)[0] == manda("aprobar", v, clave="mal")[0] == 403, "sin código no se aprueba"
    assert manda("aprobar", v, firmado=b"{}")[0] == 403, "se puede cambiar el vídeo por el camino"
    assert manda("borrar", {"cid": "x", "id": "r2"})[0] == 409, "borra algo ya aprobado"
    assert manda("publicar", v)[0] == 404 and manda("aprobar", {"cid": "x"})[0] == 409 and pide("POST", "/clipazos/aprobar", cuerpo=b"x", **ok)[0] == 400
    assert pide("POST", "/clipazos/aprobar", cuerpo=b"x" * 5000, **ok)[0] == 413
    assert len(ORDENES) == hechas, "ha llegado una orden que no debía"
    st, d = manda("aprobar", {"cid": "x", "id": "malo"}); assert (st, json.loads(d)["detail"]) == (409, "YouTube no quiere")
    falso.shutdown(); falso.server_close()
    assert pide("GET", "/clipazos/panel", **ok)[0] == 503
    s.shutdown(); s.server_close()
print("TODO BIEN")
