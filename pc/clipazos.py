"""Puente con Clipazos Studio: solo lee lo que enseña el panel del iPod. No cambia nada del proyecto."""
import hashlib
import hmac
import http.client
import json
import socket
import sqlite3
from contextlib import closing
from datetime import date, datetime, timedelta
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit

CANAL = ("id", "name", "online", "paused", "running", "step", "week_views", "prev_views", "week_videos", "yt_subs",
         "yt_views", "tt_followers", "tt_likes", "review", "programados", "errors", "proximo")
DIAS = 14


class Apagado(Exception):
    pass


def local(cuando):
    """Fecha de Clipazos (UTC) en la hora de este PC, o None si no se entiende."""
    try:
        return datetime.fromisoformat((cuando or "").replace("Z", "+00:00")).astimezone()
    except ValueError:
        return None


class Clipazos:
    def __init__(self, carpeta: Path, secreto: str):
        self.canales_json, self.secreto = carpeta / "canales.json", secreto.encode()

    def _vivo(self):
        try:
            puertos = [int(c["port"]) for c in json.loads(self.canales_json.read_text(encoding="utf-8"))]
        except (OSError, ValueError, KeyError):
            puertos = []
        for puerto in puertos:
            try:
                socket.create_connection(("127.0.0.1", puerto), 0.3).close()
                return puerto
            except OSError:
                continue
        raise Apagado("Clipazos está apagado en el PC")

    def _pedir(self, puerto, ruta):
        con = http.client.HTTPConnection("127.0.0.1", puerto, timeout=30)
        try:
            con.request("GET", ruta)
            return con, con.getresponse()
        except OSError:
            con.close()
            raise Apagado("Clipazos no responde")

    def _json(self, puerto, ruta):
        con, r = self._pedir(puerto, ruta)
        try:
            datos = json.loads(r.read())
        except (OSError, ValueError):
            datos = None
        finally:
            con.close()
        if r.status != 200 or not isinstance(datos, list):
            raise Apagado("Clipazos ha dado un error")
        return datos

    def _fecha_tiktok(self, cid):
        """Cuándo leyó Clipazos los datos de TikTok de ese canal. Abre su base en solo lectura y mira únicamente esa fecha."""
        base = self.canales_json.parent / ("data" if cid == "es" else f"data_{cid}") / "clipbot.db"
        if not base.is_file():
            return None
        try:
            with closing(sqlite3.connect(f"{base.resolve().as_uri()}?mode=ro", uri=True, timeout=2)) as c:
                fila = c.execute("SELECT json_extract(value, '$.updated') FROM settings WHERE key='channel_stats'").fetchone()
        except sqlite3.Error:
            return None
        cuando = local(fila[0]) if fila and isinstance(fila[0], str) else None
        return cuando.isoformat(timespec="seconds") if cuando else None

    def panel(self):
        puerto, hoy = self._vivo(), date.today()
        ahora = datetime.now().astimezone()
        dias = [(hoy - timedelta(days=n)).isoformat() for n in range(DIAS - 1, -1, -1)]
        canales = []
        for c in self._json(puerto, "/api/hub"):
            por_dia, mejor = c.get("per_day") or {}, c.get("best") or {}
            canales.append({**{k: c.get(k) for k in CANAL}, "tt_al": self._fecha_tiktok(c["id"]),
                            # None = ningún vídeo con dato ese día, que no es lo mismo que cero visitas
                            "dias": [{"dia": d, "visitas": por_dia.get(d)} for d in dias],
                            "mejor": {"titulo": mejor.get("t") or "", "visitas": mejor["s"]} if mejor.get("s") is not None else None})
        videos, proximos = [], []
        for v in self._json(puerto, "/api/hub/videos?status=published&limit=150"):
            sale = local(v.get("when"))
            if not sale:
                continue
            yt, tt = v.get("yt_views"), v.get("tt_views")
            ficha = {"cid": v["cid"], "id": v["id"], "titulo": v.get("title") or "", "dia": sale.date().isoformat(), "hora": sale.strftime("%H:%M"),
                     "yt": yt, "tt": tt, "visitas": None if yt is None and tt is None else (yt or 0) + (tt or 0), "foto": self.firmar(v["thumb"])}
            if sale > ahora:
                proximos.append(ficha)
            elif ficha["dia"] >= dias[0]:
                videos.append(ficha)
        # Cada red por separado, sumando los vídeos que salieron cada día. None = ningún dato.
        redes = {}
        for v in videos:
            for red in ("yt", "tt"):
                if v[red] is not None:
                    redes[v["cid"], v["dia"], red] = redes.get((v["cid"], v["dia"], red), 0) + v[red]
        for c in canales:
            for d in c["dias"]:
                d.update({red: redes.get((c["id"], d["dia"], red)) for red in ("yt", "tt")})
        return {"hoy": hoy.isoformat(), "puerto": puerto, "canales": canales, "videos": videos, "proximos": proximos[::-1][:6]}

    # Las fotos se piden sin código: cada enlace lleva su propia firma.
    def _firma(self, ruta):
        return hmac.new(self.secreto, ruta.encode(), hashlib.sha256).hexdigest()[:32]

    def firmar(self, ruta):
        corta = ruta.removeprefix("/api/hub/file/")
        return f"/v/{quote(corta)}?f={self._firma(corta)}"

    def archivo(self, url):
        partes = urlsplit(url)
        corta = unquote(partes.path.removeprefix("/v/"))
        if not hmac.compare_digest(partes.query.encode(), f"f={self._firma(corta)}".encode()):
            return None
        return self._pedir(self._vivo(), "/api/hub/file/" + quote(corta))
