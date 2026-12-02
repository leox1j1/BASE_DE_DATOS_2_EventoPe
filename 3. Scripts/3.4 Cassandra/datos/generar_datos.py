# generar_datos.py | EventoPe | Apache Cassandra 5.0.9
# Autor: Williams | Propósito: generar los CSV de las 7 tablas de Cassandra con las MISMAS
# fórmulas de "3.1 Postgresql/6. Data.sql" (mismos id_evento, id_cliente, id_entrada,
# id_transaccion), para que todos los motores cuenten la misma historia.
# Solo usa la biblioteca estándar de Python. Se ejecuta DENTRO del contenedor (trae python3):
#   docker exec cass1 python3 /scripts/datos/generar_datos.py
# Es determinista: siempre produce los mismos archivos.
import csv, hashlib, os, uuid
from datetime import datetime, timedelta, timezone

LIMA = timezone(timedelta(hours=-5))
SALIDA = os.path.dirname(os.path.abspath(__file__))
def ts(d):
    # Las horas se calculan en hora de Lima y se escriben en UTC (+0000): cqlsh COPY FROM
    # interpreta mal los desfases negativos como -0500 (los aplica al revés, 10 h de error).
    return d.astimezone(timezone.utc).strftime("%Y-%m-%d %H:%M:%S+0000")

# ---------------- PostgreSQL: eventos, zonas, transacciones, entradas ----------------
CATEG = ["Concierto", "Obra De Teatro", "Festival", "Danza", "Stand-Up", "Feria Cultural"]
LUGAR = ["Estadio Nacional", "Teatro Municipal de Lima", "Gran Teatro Nacional", "Arena Perú",
         "Parque de la Exposición", "Teatro Segura", "Anfiteatro Costa Verde", "Centro de Convenciones"]
ZONA = {1: ("General", 1.0, "PUERTA_GENERAL"), 2: ("Preferencial", 1.8, "PUERTA_PREFERENCIAL"),
        3: ("VIP", 3.0, "PUERTA_VIP")}

def evento(e):
    fh = datetime(2026, 2, 1, 20, 0, tzinfo=LIMA) + timedelta(days=8 * e)
    estado = "CANCELADO" if e % 13 == 0 else ("FINALIZADO" if fh < datetime(2026, 11, 29, tzinfo=LIMA) else "PROGRAMADO")
    return {"nombre": f"{CATEG[(e - 1) % 6]} Edición {e}", "lugar": LUGAR[(e - 1) % 8], "fh": fh, "estado": estado}

def precio(e, k):
    return round((40 + (e % 5) * 10) * ZONA[k][1], 2)

def transaccion(t):
    # compra 1 a 60 días ANTES de su evento (nunca antes del 05/01/2026), de 08:00 a 18:00 (corregido 03/12/2026)
    e = (t - 1) % 40 + 1
    fecha = datetime(2026, 2, 1, 8, 0, tzinfo=LIMA) + timedelta(
        days=8 * e - (1 + (t * 37) % min(60, 27 + 8 * e)), minutes=(t * 13) % 600)
    estado = "ANULADA" if t % 25 == 0 else ("PENDIENTE" if t % 20 == 0 else "PAGADA")
    return {"cliente": (t * 7) % 500 + 1, "evento": (t - 1) % 40 + 1, "fecha": fecha, "estado": estado}

EVENTOS = {e: evento(e) for e in range(1, 41)}
TRANS = {t: transaccion(t) for t in range(1, 601)}
ENTRADAS = {}
for j in range(1, 801):
    t = j if j <= 600 else j - 600
    tr = TRANS[t]
    e, k = tr["evento"], j % 3 + 1
    estado = "ANULADA" if tr["estado"] == "ANULADA" else "VALIDA"
    if estado == "VALIDA" and EVENTOS[e]["estado"] == "FINALIZADO" and j % 5 != 0:
        estado = "USADA"
    ENTRADAS[j] = {"t": t, "evento": e, "cliente": tr["cliente"], "zona_k": k, "id_zona": (e - 1) * 3 + k,
                   "fecha_compra": tr["fecha"], "estado": estado,
                   "codigo": "EVP-%05d-%s" % (j, hashlib.md5(str(j).encode()).hexdigest()[:6].upper())}

# codigo_qr NACE en Cassandra: UUID determinista por entrada (mismo valor en cada ejecución)
def codigo_qr(j):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, f"eventope:entrada:{j}"))

def escribir(nombre, cabecera, filas):
    with open(os.path.join(SALIDA, nombre), "w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(cabecera)
        w.writerows(filas)
    print(f"{nombre:34} {len(filas):5} filas")

# ---------------- Accesos en puerta: 1 ingreso OK por entrada USADA + intentos rechazados ----------------
usadas = [j for j in range(1, 801) if ENTRADAS[j]["estado"] == "USADA"]
accesos = []   # (id_evento, fecha, hora, id_entrada, id_cliente, puerta, resultado, detalle)
for i, j in enumerate(usadas):
    en = ENTRADAS[j]
    ev = EVENTOS[en["evento"]]
    puerta = ZONA[en["zona_k"]][2]
    hora_ok = ev["fh"] - timedelta(hours=2) + timedelta(minutes=(j * 7) % 120)
    accesos.append((en["evento"], hora_ok, j, en["cliente"], puerta, "PERMITIDO", "ingreso valido"))
    if (j * 3) % 7 < 3:        # 240 intentos de reingreso / QR capturado -> rechazados
        tipo = "QR_DUPLICADO" if (j // 3) % 2 == 0 else "QR_EXPIRADO"
        otra = ZONA[(en["zona_k"] % 3) + 1][2] if tipo == "QR_DUPLICADO" else puerta
        accesos.append((en["evento"], hora_ok + timedelta(minutes=5 + i % 30), j, en["cliente"], otra,
                        "RECHAZADO", tipo))

# 1) qr_tokens_activos: último token emitido por entrada (usado = ya ingresó)
escribir("qr_tokens_activos.csv",
         ["codigo_qr", "id_entrada", "id_evento", "id_cliente", "emitido", "usado"],
         [(codigo_qr(j), j, en["evento"], en["cliente"],
           ts(EVENTOS[en["evento"]]["fh"] - timedelta(hours=3)), en["estado"] == "USADA")
          for j, en in ENTRADAS.items()])

# 2) accesos_por_evento_dia: partición (id_evento, fecha) -> ingresos del día ordenados por hora
escribir("accesos_por_evento_dia.csv",
         ["id_evento", "fecha", "hora_ingreso", "id_entrada", "id_cliente", "puerta", "resultado"],
         [(e, h.strftime("%Y-%m-%d"), ts(h), j, c, p, r) for e, h, j, c, p, r, d in accesos])

# 3) accesos_por_entrada: historial de escaneos de UNA entrada (¿ya ingresó?)
escribir("accesos_por_entrada.csv",
         ["id_entrada", "fecha_hora", "id_evento", "puerta", "resultado"],
         [(j, ts(h), e, p, r) for e, h, j, c, p, r, d in accesos])

# 4) alertas_fraude_por_evento: solo los rechazos
escribir("alertas_fraude_por_evento.csv",
         ["id_evento", "fecha_hora", "id_entrada", "tipo_alerta", "puerta", "id_cliente"],
         [(e, ts(h), j, d, p, c) for e, h, j, c, p, r, d in accesos if r == "RECHAZADO"])

# 5) escaneos_por_puerta: carga de cada puerta de un evento
escribir("escaneos_por_puerta.csv",
         ["id_evento", "puerta", "fecha_hora", "id_entrada", "resultado"],
         [(e, p, ts(h), j, r) for e, h, j, c, p, r, d in accesos])

# 6) ventas_por_hora_evento: cada compra en su bloque horario (curva de ventas del evento)
filas = []
for t, tr in TRANS.items():
    js = [j for j in (t, t + 600) if j <= 800]
    monto = sum(precio(tr["evento"], ENTRADAS[j]["zona_k"]) for j in js)
    filas.append((tr["evento"], ts(tr["fecha"].replace(minute=0)), t, ts(tr["fecha"]),
                  len(js), "%.2f" % monto, tr["estado"]))
escribir("ventas_por_hora_evento.csv",
         ["id_evento", "hora_venta", "id_transaccion", "fecha", "cantidad", "monto", "estado"], filas)

# 7) entradas_por_cliente: "mis entradas" con el evento embebido (tipo UDT evento_resumen)
def udt(ev):
    return "{nombre: '%s', lugar: '%s', fecha_hora: '%s'}" % (ev["nombre"], ev["lugar"], ts(ev["fh"]))
escribir("entradas_por_cliente.csv",
         ["id_cliente", "fecha_compra", "id_entrada", "id_evento", "evento", "zona", "precio",
          "codigo_entrada", "estado"],
         [(en["cliente"], ts(en["fecha_compra"]), j, en["evento"], udt(EVENTOS[en["evento"]]),
           ZONA[en["zona_k"]][0], "%.2f" % precio(en["evento"], en["zona_k"]), en["codigo"], en["estado"])
          for j, en in ENTRADAS.items()])

print(f"\nControl: entradas USADAS = {len(usadas)} (PostgreSQL: 560), accesos = {len(accesos)}")
