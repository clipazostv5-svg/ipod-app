"""Busca canciones que suenan igual aunque se llamen distinto. Uso: python iguales.py CARPETA"""
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from itertools import combinations
from pathlib import Path

import array


def huella(f):
    r = subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-i", str(f), "-map", "0:a:0", "-t", "120", "-f", "chromaprint", "-fp_format", "raw", "-"], capture_output=True)
    a = array.array("I")
    a.frombytes(r.stdout[:len(r.stdout) // 4 * 4])
    return a


def parecido(a, b):
    """Parte de bits iguales con el mejor desfase (hasta unos 15 s); el azar da cerca de 0,5."""
    mejor = 0
    for d in range(-120, 121):
        x, y = (a[d:], b) if d >= 0 else (a, b[-d:])
        n = min(len(x), len(y))
        if n > 150:
            mejor = max(mejor, 1 - sum((x[i] ^ y[i]).bit_count() for i in range(0, n, 3)) / (32 * len(range(0, n, 3))))
    return mejor


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    fs = sorted(f for f in Path(sys.argv[1]).rglob("*") if f.suffix.lower() in {".m4a", ".mp3", ".mp4", ".flac", ".wav"})
    with ThreadPoolExecutor(4) as p:
        hs = list(p.map(huella, fs))
    pares = sorted(((parecido(hs[i], hs[j]), fs[i].name, fs[j].name) for i, j in combinations(range(len(fs)), 2)), reverse=True)
    for v, a, b in pares:
        if v > 0.75:
            print(f"IGUALES {v:.2f}  {a}  ==  {b}")
    print("Comparadas", len(fs), "| el resto, como mucho:", next((f"{v:.2f}" for v, *_ in pares if v <= 0.75), "-"))
