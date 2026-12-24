"""Puente con Clipazos Studio: solo lo que necesita el iPod. No cambia nada del proyecto."""
import hashlib
import hmac
import http.client
import json
import socket
from pathlib import Path
from urllib.parse import quote, unquote, urlencode, urlsplit

ACCIONES = {"aprobar", "retener", "tiktok"}
RESUMEN = ("id", "name", "online", "paused", "running", "step", "week_views", "prev_views", "week_videos", "yt_subs",
           "tt_followers", "review", "queue", "borradores", "errors", "last_error", "proximo")
VIDEO = ("cid", "channel", "id", "status", "title", "caption", "duration", "when")


class Apagado(Exception):
    pass


class Clipazos:
    def __init__(self, carpeta: Path, secreto: str):
        self.canales_json, self.secreto = carpeta / "canales.json", secreto.encode()

    def puertos(self):
        try:
            return {c["id"]: int(c["port"]) for c in json.loads(self.canales_json.read_text(encoding="utf-8"))}
        except (OSError, ValueError, KeyError):
            return {}

    def _vivo(self):
        for puerto in self.puertos().values():
            try:
                socket.create_connection(("127.0.0.1", puerto), 0.3).close()
                return puerto
            except OSError:
                continue
        raise Apagado("Clipazos está apagado en el PC")

    def _pedir(self, puerto, metodo, ruta, cuerpo=None, cabeceras=None, espera=30):
        con = http.client.HTTPConnection("127.0.0.1", puerto, timeout=espera)
        try:
            con.request(metodo, ruta, cuerpo, cabeceras or {})
            return con, con.getresponse()
        except OSError:
            con.close()
            raise Apagado("Clipazos no responde")

    def _json(self, puerto, metodo, ruta, cuerpo=None):
        con, r = self._pedir(puerto, metodo, ruta, json.dumps(cuerpo) if cuerpo is not None else None, {"Content-Type": "application/json"})
        try:
            datos = json.loads(r.read() or b"{}")
        except ValueError:
            datos = {}
        finally:
            con.close()
        return r.status, datos

    def resumen(self):
        estado, datos = self._json(self._vivo(), "GET", "/api/hub")
        if estado != 200:
            raise Apagado("Clipazos ha dado un error")
        return [{k: c.get(k) for k in RESUMEN} for c in datos]

    def videos(self, que):
        estado = {"revisar": "review", "programados": "ready", "borradores": "tiktok"}[que]
        codigo, datos = self._json(self._vivo(), "GET", "/api/hub/videos?" + urlencode({"status": estado, "limit": 100}))
        if codigo != 200:
            raise Apagado("Clipazos ha dado un error")
        return [{**{k: v.get(k) for k in VIDEO}, "video": self.firmar(v["video"]), "thumb": self.firmar(v["thumb"])} for v in datos]

    def accion(self, que, datos):
        puerto = self.puertos().get(str(datos.get("cid")))
        if que not in ACCIONES or not puerto or not isinstance(datos.get("id"), str):
            return 400, {"detail": "Petición no válida"}
        cuerpo = {"id": datos["id"]}
        if que == "tiktok":
            if not isinstance(datos.get("publicado"), bool):
                return 400, {"detail": "Petición no válida"}
            cuerpo["publicado"] = datos["publicado"]
        try:
            socket.create_connection(("127.0.0.1", puerto), 0.5).close()
        except OSError:
            return 503, {"detail": "Ese canal está apagado"}
        return self._json(puerto, "POST", f"/api/estudio/{que}", cuerpo)

    # El reproductor de vídeo del iPod no manda el código: cada enlace lleva su propia firma.
    def _firma(self, ruta):
        return hmac.new(self.secreto, ruta.encode(), hashlib.sha256).hexdigest()[:32]

    def firmar(self, ruta):
        corta = ruta.removeprefix("/api/hub/file/")
        return f"/v/{quote(corta)}?f={self._firma(corta)}"

    def archivo(self, url, rango):
        partes = urlsplit(url)
        corta = unquote(partes.path.removeprefix("/v/"))
        if not hmac.compare_digest(partes.query.encode(), f"f={self._firma(corta)}".encode()):
            return None
        return self._pedir(self._vivo(), "GET", "/api/hub/file/" + quote(corta), None, {"Range": rango} if rango else {})
