"""Viaje inventado que empieza hoy, con el formato de LongRoam."""
import datetime
import json
import sys


def parada(ciudad, noches, medio, moneda, actividades=(), nocturno=False):
    return {"ciudad": ciudad, "tipo": "fija", "noches": noches, "moneda": moneda,
            "alojamiento": {"precio": None, "reservado": True, "nombre": "Hostal de prueba", "tipo": "Hostal"},
            "llegada": {"precio": None, "reservado": bool(medio), "medio": medio, "nocturno": nocturno},
            "actividades": [{"nombre": n, "dia": d, "hora": h, "duracion": 60, "precio": None, "nota": "", "vista": False} for n, d, h in actividades]}


json.dump({"version": 2, "viaje": {"nombre": "Viaje de prueba", "salida": "Madrid", "inicio": datetime.date.today().isoformat(), "moneda": "EUR",
           "paradas": [parada("Bangkok", 3, "Avión", "THB", [("Paseo por Chinatown", 1, "17:00"), ("Gran Palacio", 1, "09:00"), ("Canales", 2, "")]),
                       parada("Chiang Mai", 2, "Tren", "THB", nocturno=True)],
           "vuelta": {"precio": None, "reservado": False, "medio": "", "nocturno": False}}}, open(sys.argv[1], "w"))
