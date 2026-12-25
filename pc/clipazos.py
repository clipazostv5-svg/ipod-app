"""Puente con Clipazos Studio: lo que enseña Base y las tres órdenes que da una persona al ver un vídeo.
Aquí no se decide nada: aprobar, deshacer y borrar los hace el propio Clipazos, con sus comprobaciones."""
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


class Rechazado(Exception):
    """Clipazos no ha querido, y dice por qué."""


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

    def _pedir(self, puerto, ruta, metodo="GET", cuerpo=None, cabeceras=None):
        con = http.client.HTTPConnection("127.0.0.1", puerto, timeout=30 if metodo == "GET" else 125)
        try:
            con.request(metodo, ruta, cuerpo, cabeceras or {})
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
        videos, proximos, cola = [], [], []
        # Aprobados que aún no se han subido: con hora van con los próximos; sin ella, a la cola.
        for v in self._json(puerto, "/api/hub/videos?status=ready"):
            sale = local(v.get("scheduled"))
            ficha = {"cid": v["cid"], "id": v["id"], "titulo": v.get("title") or "", "dia": sale.date().isoformat() if sale else "",
                     "hora": sale.strftime("%H:%M") if sale else "", "yt": None, "tt": None, "visitas": None, "foto": self.firmar(v["thumb"])}
            if not sale:
                cola.append(ficha)
            elif sale > ahora:
                proximos.append(ficha)
        pendientes = [{"cid": v["cid"], "id": v["id"], "titulo": v.get("title") or "", "canal": v.get("channel") or "",
                       "foto": self.firmar(v["thumb"]), "video": self.firmar(v["video"])} for v in self._json(puerto, "/api/hub/videos?status=review")]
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
        return {"hoy": hoy.isoformat(), "canales": canales, "videos": videos, "proximos": sorted(proximos, key=lambda v: (v["dia"], v["hora"]))[:8], "pendientes": pendientes, "cola": cola}

    def orden(self, nombre, datos):
        """Pasa a Clipazos una orden de la persona sobre un solo vídeo."""
        cid, vid, cuando = (datos.get(k) for k in ("cid", "id", "cuando"))
        if not all(isinstance(x, str) and 0 < len(x) < 200 for x in (cid, vid)) or not (cuando is None or isinstance(cuando, str)):
            raise Rechazado("Falta saber qué vídeo es")
        puerto = self._vivo()
        if nombre == "borrar":  # solo lo que espera aprobación, nunca algo ya aprobado o publicado
            if not any(v["id"] == vid for v in self._json(puerto, f"/api/hub/videos?status=review&cid={quote(cid, safe='')}")):
                raise Rechazado("Ese vídeo ya no está por aprobar")
            ruta, envio = f"clips/{quote(vid, safe='')}/delete", {}
        else:
            ruta, envio = {"aprobar": "estudio/aprobar", "deshacer": "estudio/retener"}[nombre], {"id": vid}
            if nombre == "aprobar" and cuando:
                envio["cuando"] = cuando
        con, r = self._pedir(puerto, f"/api/ch/{quote(cid, safe='')}/api/{ruta}", "POST", json.dumps(envio).encode(), {"Content-Type": "application/json"})
        try:
            vuelta = json.loads(r.read())
        except (OSError, ValueError):
            vuelta = {}
        finally:
            con.close()
        if r.status != 200:
            detalle = vuelta.get("detail") if isinstance(vuelta, dict) else None
            raise Rechazado(detalle if isinstance(detalle, str) else "Clipazos ha dado un error")
        return {"ok": True}

    # Las fotos y los vídeos se piden sin código: cada enlace lleva su propia firma.
    def _firma(self, ruta):
        return hmac.new(self.secreto, ruta.encode(), hashlib.sha256).hexdigest()[:32]

    def firmar(self, ruta):
        corta = ruta.removeprefix("/api/hub/file/")
        return f"/v/{quote(corta)}?f={self._firma(corta)}"

    def archivo(self, url, trozo=None):
        partes = urlsplit(url)
        corta = unquote(partes.path.removeprefix("/v/"))
        if not hmac.compare_digest(partes.query.encode(), f"f={self._firma(corta)}".encode()):
            return None
        return self._pedir(self._vivo(), "/api/hub/file/" + quote(corta), cabeceras={"Range": trozo} if trozo else None)
