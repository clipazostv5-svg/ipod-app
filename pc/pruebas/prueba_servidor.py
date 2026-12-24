"""Prueba música y puente con un Clipazos simulado. Uso: python pc/pruebas/prueba_servidor.py"""
import http.client
import json
import subprocess
import sys
import tempfile
import threading
import time
import uuid
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).parents[1]))
import servidor
from clipazos import Clipazos
from musica import Musica, mirar, por_nombre

recibido = []


class Falso(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/hub":
            d = json.dumps([{"id": "x", "name": "X", "review": 1, "ajustes": "privado"}]).encode()
        elif self.path.startswith("/api/hub/videos"):
            d = json.dumps([{"cid": "x", "id": "ai:1", "title": "T", "video": "/api/hub/file/x/ñ 1.mp4", "thumb": "/api/hub/file/x/1.jpg"}]).encode()
        else:
            d = b"0123456789"
            if self.headers.get("Range") == "bytes=2-4":
                self.send_response(206); self.send_header("Content-Range", "bytes 2-4/10"); d = d[2:5]
                self.send_header("Content-Length", "3"); self.end_headers(); return self.wfile.write(d)
        self.send_response(200); self.send_header("Content-Length", str(len(d))); self.end_headers(); self.wfile.write(d)

    def do_POST(self):
        recibido.append((self.path, json.loads(self.rfile.read(int(self.headers["Content-Length"])))))
        self.send_response(200); self.send_header("Content-Length", "11"); self.end_headers(); self.wfile.write(b'{"ok":true}')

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

    def pide(met, ruta, cuerpo=None, clave=None, hora=None, **cab):
        c = http.client.HTTPConnection("127.0.0.1", s.server_port, timeout=10)
        d = json.dumps(cuerpo).encode() if cuerpo is not None else b""
        if clave:
            hora = hora or f"{int(time.time())}.{uuid.uuid4()}"
            cab |= {"X-Hora": hora, "X-Firma": servidor.firma(clave, met, ruta, hora, d)}
        c.request(met, ruta, d or None, cab); r = c.getresponse(); d = r.read(); c.close()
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
    assert json.loads(pide("GET", "/clipazos/resumen", **ok)[1])[0].get("ajustes") is None
    v = json.loads(pide("GET", "/clipazos/revisar", **ok)[1])[0]
    assert pide("GET", v["video"], Range="bytes=2-4") == (206, b"234")
    assert pide("GET", v["video"][:-1] + "z")[0] == 403 and pide("GET", "/v/x/otro.mp4?f=")[0] == 403
    assert pide("POST", "/clipazos/aprobar", {"cid": "x", "id": "ai:1"})[0] == 403 and not recibido
    assert pide("POST", "/clipazos/aprobar", {"cid": "x", "id": "ai:1"}, **ok)[0] == 200
    assert recibido == [("/api/estudio/aprobar", {"id": "ai:1"})]
    for ruta, cuerpo in (("/clipazos/borrar", {"cid": "x", "id": "1"}), ("/clipazos/aprobar", {"cid": "no", "id": "1"}), ("/clipazos/tiktok", {"cid": "x", "id": "1"})):
        assert pide("POST", ruta, cuerpo, **ok)[0] == 400
    assert len(recibido) == 1
    falso.shutdown(); falso.server_close()
    assert pide("GET", "/clipazos/resumen", **ok)[0] == 503
    s.shutdown(); s.server_close()
print("TODO BIEN")
