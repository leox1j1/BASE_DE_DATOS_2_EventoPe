# Genera los diagramas de EventoPe como SVG (luego Chrome los pasa a PNG).
import os, html
OUT = os.path.dirname(os.path.abspath(__file__))
F = "Arial, Helvetica, sans-serif"
esc = html.escape

class SVG:
    def __init__(s, w, h, titulo, sub):
        s.w, s.h, s.p = w, h, []
        s.p.append(f'<rect width="{w}" height="{h}" fill="#ffffff"/>')
        s.text(30, 42, titulo, 24, "#1f2933", "bold")
        s.text(30, 66, sub, 13, "#52606d")
        s.anchors = {}
    def text(s, x, y, t, size=12, color="#1f2933", weight="normal", anchor="start", italic=False):
        st = ' font-style="italic"' if italic else ""
        s.p.append(f'<text x="{x}" y="{y}" font-family="{F}" font-size="{size}" fill="{color}" '
                   f'font-weight="{weight}" text-anchor="{anchor}"{st}>{esc(t)}</text>')
    def rect(s, x, y, w, h, fill="#fff", stroke="#9aa5b1", rx=6, dash=False, sw=1.2):
        d = ' stroke-dasharray="6 4"' if dash else ""
        s.p.append(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{rx}" fill="{fill}" '
                   f'stroke="{stroke}" stroke-width="{sw}"{d}/>')
    def line(s, pts, color="#3e4c59", dash=False, arrow=True, sw=1.6, label=None, lpos=None, both=False):
        d = ' stroke-dasharray="7 5"' if dash else ""
        me = ' marker-end="url(#fl)"' if arrow else ""
        ms = ' marker-start="url(#fli)"' if both else ""
        pts_s = " ".join(f"{x},{y}" for x, y in pts)
        s.p.append(f'<polyline points="{pts_s}" fill="none" stroke="{color}" stroke-width="{sw}"{d}{me}{ms}/>')
        if label:
            lx, ly = lpos if lpos else ((pts[0][0] + pts[-1][0]) / 2, (pts[0][1] + pts[-1][1]) / 2 - 6)
            wl = 6.3 * len(label) + 10
            s.p.append(f'<rect x="{lx - wl/2}" y="{ly - 12}" width="{wl}" height="17" rx="3" fill="#ffffff" fill-opacity="0.92"/>')
            s.text(lx, ly + 1, label, 11, color, "bold", "middle")
    def tabla(s, key, x, y, w, titulo, filas, color, nota=None, ancho_tipo=None):
        """filas: (marca, nombre, tipo) ; marca en {'PK','K','C↓','UQ','FK','REF','',...}"""
        hh, rh = 28, 19
        h = hh + rh * len(filas) + 8 + (18 if nota else 0)
        s.rect(x, y, w, h, "#ffffff", color, 6, sw=1.6)
        s.p.append(f'<path d="M{x},{y+6} a6,6 0 0 1 6,-6 h{w-12} a6,6 0 0 1 6,6 v{hh-6} h{-w} z" fill="{color}"/>')
        s.text(x + w / 2, y + 19, titulo, 13, "#ffffff", "bold", "middle")
        cx_tipo = x + (ancho_tipo or int(w * 0.58))
        for i, (m, n, t) in enumerate(filas):
            yy = y + hh + rh * i + 15
            if i % 2 == 1:
                s.p.append(f'<rect x="{x+1}" y="{yy-14}" width="{w-2}" height="{rh}" fill="#f5f7fa"/>')
            colm = {"PK": "#c62828", "K": "#c62828", "C↓": "#1565c0", "C↑": "#1565c0", "UQ": "#6a1b9a",
                    "FK": "#2e7d32", "REF": "#2e7d32", "P": "#e65100", "IDX": "#6a1b9a"}.get(m, "#52606d")
            if m:
                s.text(x + 8, yy, m, 10, colm, "bold")
            s.text(x + 40, yy, n, 12, "#1f2933", "bold" if m in ("PK", "K", "C↓", "C↑") else "normal")
            s.text(cx_tipo, yy, t, 11, "#52606d")
        if nota:
            s.text(x + 8, y + h - 9, nota, 10.5, "#52606d", italic=True)
        s.anchors[key] = (x, y, w, h)
        return h
    def nodo(s, x, y, w, h, titulo, lineas, color, fill="#ffffff", dash=False):
        s.rect(x, y, w, h, fill, color, 8, dash=dash, sw=1.6)
        s.text(x + w / 2, y + 22, titulo, 13, color, "bold", "middle")
        for i, l in enumerate(lineas):
            s.text(x + w / 2, y + 41 + 16 * i, l, 11, "#3e4c59", "normal", "middle")
    def guardar(s, nombre):
        defs = ('<defs><marker id="fl" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" '
                'orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#3e4c59"/></marker>'
                '<marker id="fli" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="8" markerHeight="8" '
                'orient="auto-start-reverse"><path d="M0,0 L10,5 L0,10 z" fill="#3e4c59"/></marker></defs>')
        svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{s.w}" height="{s.h}" '
               f'viewBox="0 0 {s.w} {s.h}">{defs}' + "".join(s.p) + "</svg>")
        open(os.path.join(OUT, nombre + ".svg"), "w", encoding="utf-8").write(svg)
        return s.w, s.h

def leyenda(s, x, y, items, titulo="Leyenda"):
    h = 26 + 17 * len(items)
    w = 330
    s.rect(x, y, w, h, "#fbfcfd", "#cbd2d9", 6)
    s.text(x + 10, y + 18, titulo, 12, "#1f2933", "bold")
    for i, (m, col, t) in enumerate(items):
        s.text(x + 12, y + 36 + 17 * i, m, 10.5, col, "bold")
        s.text(x + 56, y + 36 + 17 * i, t, 11, "#3e4c59")

PGC, ORC, MGC, CSC, HDC, SPC = "#336791", "#c74634", "#3f8f2f", "#1287b1", "#b7791f", "#d9480f"

# =============================================================================
# 1) MONGODB - diagrama lógico
# =============================================================================
s = SVG(1700, 950, "EventoPe — Diagrama lógico MongoDB (base eventope_nosql)",
        "7 colecciones con validación $jsonSchema · ↳ = subdocumento o arreglo embebido · flechas punteadas = referencia por ID (sin llaves foráneas)")
W = 360
s.tabla("ev", 40, 100, W, "eventos_detalle  (40)", [
 ("PK", "_id", "ObjectId"), ("UQ", "id_evento", "int → PG evento_cultural"), ("", "nombre", "string"),
 ("", "categoria", "enum (6 valores)"), ("IDX", "descripcion", "string · índice texto"), ("", "fecha_hora", "date"),
 ("", "estado", "enum"), ("", "imagenes", "[string]"), ("IDX", "tags", "[string] · idx con distrito"),
 ("", "ubicacion", "{ }"), ("", "  ↳ lugar", "string"), ("", "  ↳ distrito", "string"),
 ("IDX", "  ↳ coordenadas", "[double] · 2dsphere"), ("", "politicas", "{edad_minima, reingreso, …}"),
 ("", "faqs", "[{pregunta, respuesta}]"), ("REF", "artistas", "[int] → artistas_lineup")], MGC, ancho_tipo=175)
s.tabla("ar", 40, 480, W, "artistas_lineup  (50)", [
 ("PK", "_id", "ObjectId"), ("UQ", "id_artista", "int"), ("", "nombre", "string"), ("", "tipo", "enum (6 valores)"),
 ("", "genero", "string"), ("", "origen", "string"), ("", "redes", "{ } claves libres"),
 ("", "presentaciones", "[ ] (mínimo 1)"), ("IDX", "  ↳ id_evento", "int → eventos_detalle"),
 ("", "  ↳ orden", "int ≥ 1"), ("", "  ↳ duracion_min", "int ≥ 10")], MGC, ancho_tipo=175)
s.tabla("co", 470, 100, W, "comentarios_asistentes  (560)", [
 ("PK", "_id", "ObjectId"), ("IDX", "id_evento", "int · idx (id_evento, fecha)"), ("REF", "id_cliente", "int → PG cliente"),
 ("UQ", "id_entrada", "int → PG entrada USADA"), ("", "calificacion", "int 1–5"), ("", "comentario", "string ≤ 500"),
 ("", "aspectos", "{ }"), ("", "  ↳ sonido", "int 1–5"), ("", "  ↳ organizacion", "int 1–5"),
 ("", "  ↳ ingreso_qr", "int 1–5"), ("", "votos_util", "int ≥ 0"), ("", "fecha", "date")], MGC,
 nota="Shard key: { id_evento: hashed, id_cliente: 1 }", ancho_tipo=175)
s.tabla("hi", 470, 450, W, "historial_navegacion  (1000)", [
 ("PK", "_id", "ObjectId"), ("UQ", "id_sesion", "string"), ("IDX", "id_cliente", "int | null → PG cliente"),
 ("", "dispositivo", "enum Mobile/Desktop/Tablet"), ("IDX", "inicio", "date"), ("", "duracion_seg", "int"),
 ("", "eventos_vistos", "[ ]"), ("REF", "  ↳ id_evento", "int → eventos_detalle"), ("", "  ↳ segundos", "int"),
 ("", "busquedas", "[string]"), ("", "convirtio", "bool (terminó en compra)")], MGC, ancho_tipo=175)
s.tabla("no", 900, 100, W, "notificaciones  (800)", [
 ("PK", "_id", "ObjectId"), ("IDX", "id_cliente", "int → PG cliente"), ("REF", "id_evento", "int → eventos_detalle"),
 ("REF", "id_entrada", "int → PG entrada"), ("", "tipo", "enum QR_LISTO/…/PROMOCION"), ("", "canal", "enum EMAIL/PUSH/SMS"),
 ("", "mensaje", "string"), ("IDX", "fecha_envio", "date"), ("IDX", "leida", "bool")], MGC,
 nota="Shard key: { id_cliente: 1 } con zonas 1–250 / 251–500", ancho_tipo=175)
s.tabla("fa", 900, 430, W, "favoritos  (500)", [
 ("PK", "_id", "ObjectId"), ("UQ", "id_cliente", "int → PG cliente"), ("", "eventos", "[ ] (máx. 50)"),
 ("REF", "  ↳ id_evento", "int → eventos_detalle"), ("", "  ↳ agregado", "date"), ("", "actualizado", "date")], MGC,
 nota="sp_agregar_favorito(): $addToSet atómico", ancho_tipo=175)
s.tabla("ti", 900, 640, W, "tickets_soporte  (150)", [
 ("PK", "_id", "ObjectId"), ("UQ", "id_ticket", "int"), ("REF", "id_cliente", "int → PG cliente"),
 ("REF", "id_transaccion", "int → PG transacción"), ("IDX", "estado", "enum · idx compuesto"),
 ("IDX", "prioridad", "enum BAJA/MEDIA/ALTA"), ("", "categoria", "enum PAGO/QR/…"), ("IDX", "creado", "date"),
 ("", "mensajes", "[ ] (mínimo 1)"), ("", "  ↳ autor", "CLIENTE / SOPORTE"), ("", "  ↳ texto", "string"),
 ("", "  ↳ fecha", "date")], MGC, ancho_tipo=175)
# PostgreSQL (origen de los IDs)
s.nodo(1330, 100, 330, 170, "PostgreSQL 18 (origen de los IDs)",
       ["evento_cultural.id_evento", "cliente.id_cliente", "entrada_digital.id_entrada",
        "transaccion_compra.id_transaccion", "(referencias lógicas, no FK)"], PGC, "#f0f5fa", dash=True)
# vista
s.nodo(1330, 300, 330, 110, "Vista v_calificacion_evento",
       ["$group sobre comentarios_asistentes", "+ $lookup a eventos_detalle", "→ promedio y n.º de reseñas por evento"], MGC, "#f2f9f0")
# relaciones internas
ev, ar, co, hi, no, fa = (s.anchors[k] for k in ("ev", "ar", "co", "hi", "no", "fa"))
s.line([(ar[0] + 160, ar[1]), (ar[0] + 160, ev[1] + ev[3])], MGC, dash=True,
       label="presentaciones.id_evento → id_evento", lpos=(ar[0] + 200, ar[1] - 22))
s.line([(ev[0] + W, ev[1] + 30 + 19 * 15 + 5), (ev[0] + W + 25, ev[1] + 30 + 19 * 15 + 5), (ev[0] + W + 25, ar[1] + 60), (ar[0] + W, ar[1] + 60)],
       MGC, dash=True, label="artistas → id_artista", lpos=(ev[0] + W + 25, ar[1] - 50))
s.line([(co[0], co[1] + 52), (ev[0] + W, ev[1] + 52)], MGC, dash=True, label="id_evento", lpos=(co[0] - 34, co[1] + 44))
s.text(1345, 450, "Todas las colecciones guardan los mismos", 11.5, "#3e4c59")
s.text(1345, 466, "IDs de PostgreSQL; la unión entre motores", 11.5, "#3e4c59")
s.text(1345, 482, "se hace en Spark (Hadoop) por esos IDs.", 11.5, "#3e4c59")
leyenda(s, 1330, 520, [("PK", "#c62828", "_id del documento"), ("UQ", "#6a1b9a", "índice único"),
                       ("IDX", "#6a1b9a", "campo con índice (3. Indices.js)"),
                       ("REF", "#2e7d32", "referencia por ID a otra colección/motor"),
                       ("↳", "#52606d", "subdocumento / elemento de arreglo")])
s.text(1330, 680, "Embeber vs. referenciar", 12.5, "#1f2933", "bold")
for i, l in enumerate(["Embebido (se lee junto, crece poco): ubicacion,",
                       "politicas, faqs, presentaciones, eventos de",
                       "favoritos, mensajes del ticket.",
                       "Referenciado (crece mucho o se consulta solo):",
                       "reseñas y notificaciones en su propia colección."]):
    s.text(1330, 700 + 16 * i, l, 11.5, "#3e4c59")
s.text(1330, 800, "Distribución", 12.5, "#1f2933", "bold")
for i, l in enumerate(["Replica set rs_eventope: 3 nodos (1 oculto,",
                       "30 s de retraso) · Sharding: 2 shards + config",
                       "server + mongos (hash y rango con zonas)."]):
    s.text(1330, 820 + 16 * i, l, 11.5, "#3e4c59")
mongo = s.guardar("diagrama_logico_mongodb")

# =============================================================================
# 2) CASSANDRA - diagrama lógico (query-driven)
# =============================================================================
s = SVG(1700, 920, "EventoPe — Diagrama lógico Cassandra (keyspace eventope_qr, RF = 2)",
        "Modelado orientado a consultas: 1 tabla por pregunta de la aplicación · K = clave de partición (decide el nodo) · C↓ = clustering descendente")
W = 370
tablas_c = [
 ("q1", 40, 100, "Q1 · qr_tokens_activos", [("K", "codigo_qr", "uuid (nace aquí)"), ("", "id_entrada", "int"), ("", "id_evento", "int"),
   ("", "id_cliente", "int"), ("", "emitido", "timestamp"), ("", "usado", "boolean (LWT)")],
   "TTL por defecto 30 días · QR rotativo con USING TTL 30"),
 ("q2", 40, 330, "Q2 · accesos_por_evento_dia", [("K", "id_evento", "int"), ("K", "fecha", "date"), ("C↓", "hora_ingreso", "timestamp"),
   ("C↑", "id_entrada", "int"), ("", "id_cliente", "int"), ("", "puerta", "text"), ("", "resultado", "text")],
   "partición compuesta: un concierto masivo se reparte por día"),
 ("q3", 450, 100, "Q3 · accesos_por_entrada", [("K", "id_entrada", "int"), ("C↓", "fecha_hora", "timestamp"), ("", "id_evento", "int"),
   ("", "puerta", "text"), ("", "resultado", "text")], "¿esta entrada ya ingresó?"),
 ("q4", 450, 330, "Q4 · alertas_fraude_por_evento", [("K", "id_evento", "int"), ("C↓", "fecha_hora", "timestamp"), ("C↑", "id_entrada", "int"),
   ("IDX", "tipo_alerta", "text · índice SAI"), ("", "puerta", "text"), ("", "id_cliente", "int")], "QR_DUPLICADO / QR_EXPIRADO"),
 ("q5", 860, 100, "Q5 · escaneos_por_puerta", [("K", "id_evento", "int"), ("K", "puerta", "text"), ("C↓", "fecha_hora", "timestamp"),
   ("C↑", "id_entrada", "int"), ("", "resultado", "text")], "agg_resumen_puerta(resultado) = % rechazo"),
 ("q6", 860, 330, "Q6 · ventas_por_hora_evento", [("K", "id_evento", "int"), ("C↓", "hora_venta", "timestamp"), ("C↑", "id_transaccion", "int"),
   ("", "fecha", "timestamp"), ("", "cantidad", "int"), ("", "monto", "decimal"), ("", "estado", "text")], "curva de ventas del evento"),
 ("q7", 1270, 100, "Q7 · entradas_por_cliente", [("K", "id_cliente", "int"), ("C↓", "fecha_compra", "timestamp"), ("C↑", "id_entrada", "int"),
   ("", "id_evento", "int"), ("", "evento", "frozen<evento_resumen>"), ("", "zona", "text"), ("", "precio", "decimal"),
   ("", "codigo_entrada", "text"), ("IDX", "estado", "text · índice SAI")], "\"mis entradas\" en la app"),
]
for k, x, y, t, f, n in tablas_c:
    s.tabla(k, x, y, W, t, f, CSC, nota=n, ancho_tipo=185)
s.tabla("udt", 1270, 380, W, "TYPE evento_resumen (UDT)", [("", "nombre", "text"), ("", "lugar", "text"), ("", "fecha_hora", "timestamp")], "#6b7f8e", ancho_tipo=185)
q7 = s.anchors["q7"]; udt = s.anchors["udt"]
s.line([(q7[0] + W, q7[1] + 28 + 19 * 4 + 10), (q7[0] + W + 18, q7[1] + 28 + 19 * 4 + 10), (q7[0] + W + 18, udt[1] + 14), (udt[0] + W, udt[1] + 14)],
       "#6b7f8e", dash=True, label="evento", lpos=(q7[0] + W + 18, udt[1] - 20))
# flujo de la puerta
y0 = 590
s.text(40, y0, "Flujo de validación en puerta (4. Procedure_Functions.cql) — el mismo escaneo se escribe en varias tablas (desnormalización)", 14, "#1f2933", "bold")
pasos = [("1. App del asistente", ["INSERT qr_tokens_activos", "USING TTL 30 (QR nuevo", "cada 30 s)"]),
         ("2. Puerta escanea", ["SELECT por codigo_qr (Q1)", "UPDATE … SET usado = true", "IF usado = false  (LWT/Paxos)"]),
         ("3a. [applied] = True", ["BEGIN BATCH: INSERT en", "Q2 + Q3 + Q5 (PERMITIDO)", "APPLY BATCH (todo o nada)"]),
         ("3b. [applied] = False", ["captura de pantalla / reingreso", "INSERT Q4 alerta + Q3/Q5", "(RECHAZADO)"]),
         ("4. Analítica", ["COPY accesos_por_evento_dia TO csv", "→ hdfs dfs -put", "→ Spark (fact_accesos)"])]
for i, (t, ls_) in enumerate(pasos):
    x = 40 + i * 330
    s.nodo(x, y0 + 20, 290, 100, t, ls_, CSC, "#f0f8fb")
    if i < len(pasos) - 1:
        s.line([(x + 290, y0 + 70), (x + 330, y0 + 70)], CSC)
leyenda(s, 40, 760, [("K", "#c62828", "clave de partición (hash Murmur3 → nodo)"), ("C↓/C↑", "#1565c0", "clustering (orden dentro de la partición)"),
                     ("IDX", "#6a1b9a", "índice secundario SAI (filtro ocasional)")])
s.nodo(420, 760, 400, 120, "Distribución del keyspace", ["NetworkTopologyStrategy {'dc_lima': 2}",
       "cass1 (seed, 9042) + cass2 (9043) · 16 vnodes c/u", "cada partición vive en los 2 nodos (RF=2)",
       "escritura ONE = asíncrona; hints si un nodo cae", "auth: PasswordAuthenticator + CassandraAuthorizer"], CSC)
s.nodo(860, 760, 400, 120, "Objetos de servidor", ["UDF fn_contar_resultado, fn_texto_rechazo",
       "UDA agg_resumen_puerta(text)", "LWT IF usado = false (sin doble ingreso)",
       "SAI: sai_alerta_tipo, sai_entrada_estado", "roles: rol_app_puerta, rol_app_ventas, rol_analista"], CSC)
cass = s.guardar("diagrama_logico_cassandra")

# =============================================================================
# 3) HADOOP - modelo estrella
# =============================================================================
s = SVG(1700, 990, "EventoPe — Diagrama lógico Hadoop/Hive (base eventope_dw, Parquet en HDFS /eventope/dw)",
        "Modelo estrella construido con Spark SQL a partir de los 4 motores · P = columna de partición Hive (carpeta en HDFS) · flechas = unión por ID")
W = 330
s.tabla("de", 685, 330, W, "dim_evento  (40)  ← PostgreSQL", [("PK", "id_evento", "int"), ("", "nombre", "string"), ("", "categoria", "string"),
  ("FK", "id_organizador", "int"), ("", "organizador", "string"), ("", "lugar", "string"), ("", "fecha_hora", "timestamp"),
  ("", "aforo", "int"), ("", "estado", "string")], HDC, ancho_tipo=175)
s.tabla("dc", 685, 640, W, "dim_cliente  (500)  ← PostgreSQL", [("PK", "id_cliente", "int"), ("", "cliente", "string"),
  ("", "fecha_registro", "timestamp")], HDC, nota="sin DNI ni correo (minimización)", ancho_tipo=175)
s.tabla("fv", 40, 120, W, "fact_ventas  (804)  ← PostgreSQL", [("PK", "id_entrada", "int"), ("", "id_transaccion", "int"),
  ("FK", "id_evento", "int"), ("FK", "id_cliente", "int"), ("", "zona", "string"), ("", "precio", "decimal(10,2)"),
  ("", "estado_entrada", "string"), ("", "estado_transaccion", "string"), ("", "metodo_pago", "string"),
  ("", "fecha", "timestamp"), ("P", "mes_compra", "string (yyyy-MM)")], HDC, ancho_tipo=175)
s.tabla("fa", 40, 560, W, "fact_accesos  (800)  ← Cassandra", [("FK", "id_evento", "int"), ("", "hora_ingreso", "timestamp"),
  ("", "id_entrada", "int"), ("FK", "id_cliente", "int"), ("", "puerta", "string"), ("", "resultado", "string"),
  ("P", "fecha", "date")], HDC, ancho_tipo=175)
s.tabla("fc", 1330, 120, W, "fact_comentarios  (560)  ← MongoDB", [("FK", "id_evento", "int"), ("FK", "id_cliente", "int"),
  ("PK", "id_entrada", "int"), ("", "calificacion", "int"), ("", "nota_ingreso_qr", "int"), ("", "fecha", "timestamp")], HDC, ancho_tipo=175)
s.tabla("fl", 1330, 450, W, "fact_liquidaciones  (40)  ← Oracle", [("PK", "id_evento", "int"), ("", "comprobantes_emitidos", "bigint"),
  ("", "monto_cobrado", "decimal(12,2)"), ("", "comision_cobrada", "decimal(12,2)"), ("", "neto_liquidado", "decimal(12,2)"),
  ("", "estado_liquidacion", "string")], HDC, ancho_tipo=190)
s.tabla("re", 600, 90, 500, "resumen_evento  (40)  = consulta cruzada de los 4 motores", [
  ("PK", "id_evento · nombre · estado · organizador", ""), ("", "entradas_vendidas · ingresos_venta", "← fact_ventas (PG)"),
  ("", "asistentes · pct_asistencia · rechazos_puerta", "← fact_accesos (Cassandra)"),
  ("", "resenas · calificacion_prom", "← fact_comentarios (MongoDB)"),
  ("", "comision_cobrada · neto_liquidado · estado_liq.", "← fact_liquidaciones (Oracle)")], SPC, ancho_tipo=330)
A = s.anchors
de, dc = A["de"], A["dc"]
def izq(k, fila): x, y, w, h = A[k]; return (x, y + 28 + 19 * fila + 10)
def der(k, fila): x, y, w, h = A[k]; return (x + A[k][2], y + 28 + 19 * fila + 10)
ye, yc = de[1] + 38, dc[1] + 38          # fila de la clave en cada dimensión
# izquierda: bus id_evento (x=600) y bus id_cliente (x=560)
s.line([der("fv", 2), (530, izq("fv", 2)[1]), (530, ye), (de[0], ye)], HDC)
s.line([der("fa", 0), (530, izq("fa", 0)[1]), (530, ye)], HDC, arrow=False)
s.line([der("fv", 3), (490, izq("fv", 3)[1]), (490, yc), (dc[0], yc)], HDC)
s.line([der("fa", 3), (490, izq("fa", 3)[1])], HDC, arrow=False)
s.text(560, ye - 8, "id_evento", 11, HDC, "bold")
s.text(560, yc - 8, "id_cliente", 11, HDC, "bold")
# derecha: bus id_evento (x=1220) y bus id_cliente (x=1260)
s.line([izq("fc", 0), (1220, izq("fc", 0)[1]), (1220, ye), (de[0] + W, ye)], HDC)
s.line([izq("fl", 0), (1220, izq("fl", 0)[1]), (1220, ye)], HDC, arrow=False)
s.line([izq("fc", 1), (1260, izq("fc", 1)[1]), (1260, yc), (dc[0] + W, yc)], HDC)
s.text(1140, ye - 8, "id_evento", 11, HDC, "bold")
s.text(1180, yc - 8, "id_cliente", 11, HDC, "bold")
s.line([(de[0] + W / 2, de[1]), (de[0] + W / 2, A["re"][1] + A["re"][3])], SPC, label="LEFT JOIN por id_evento", lpos=(de[0] + W / 2, de[1] - 14))
s.nodo(40, 800, 520, 160, "Ingesta (cómo llega cada motor a Spark)", [
  "PostgreSQL → JDBC (u_auditor, solo lectura)",
  "MongoDB → conector Spark 10.7 (u_analista_mongo, solo find)",
  "Oracle → JDBC ojdbc11 (u_auditor_fin, solo lectura)",
  "Cassandra → cqlsh COPY TO → hdfs dfs -put /eventope/raw",
  "Escritura: Parquet + tablas Hive (saveAsTable)",
  "Verificación: relectura, hdfs fsck, MapReduce grep en YARN",
  "Conciliación PG ↔ Oracle: 552 comisiones idénticas"], SPC, "#fff6f0")
s.nodo(600, 800, 440, 160, "Almacenamiento en HDFS", [
  "/eventope/raw/cassandra/*.csv (zona cruda)",
  "/eventope/dw/<tabla>/part-*.parquet",
  "/eventope/dw/fact_ventas/mes_compra=2026-09/…",
  "/eventope/dw/fact_accesos/fecha=2026-02-09/…",
  "Bloques en 2 DataNodes (dfs.replication = 2)",
  "Poda de particiones: WHERE mes_compra BETWEEN …",
  "lee solo esas carpetas (PartitionFilters)"], HDC, "#fffaf0")
leyenda(s, 1090, 800, [("PK", "#c62828", "clave / grano del dataset"), ("FK", "#2e7d32", "unión con la dimensión"),
                       ("P", "#e65100", "partición Hive (carpeta en HDFS)")], "Leyenda")
had = s.guardar("diagrama_logico_hadoop")

# =============================================================================
# 4) ARQUITECTURA DE DATOS (todos los nodos)
# =============================================================================
s = SVG(1900, 1200, "EventoPe — Arquitectura de datos distribuida (todos los nodos)",
        "PC de laboratorio (Windows 10, 16 GB): PostgreSQL, Oracle y MongoDB nativos · Cassandra y Hadoop en Docker Desktop (WSL2) · los motores se unen por IDs compartidos y en Spark")
# zona Windows nativa
s.rect(25, 90, 1120, 640, "#f8fafc", "#9aa5b1", 10, dash=True)
s.text(40, 112, "Windows (servicios nativos)", 14, "#3e4c59", "bold")
# PostgreSQL
s.rect(45, 125, 520, 250, "#ffffff", PGC, 8, sw=1.6)
s.text(60, 148, "PostgreSQL 18 — núcleo transaccional (ACID)", 14, PGC, "bold")
s.nodo(65, 165, 220, 120, "Primario :5432", ["base eventope, 7 tablas", "transaccion_compra particionada", "por trimestre (RANGE fecha)", "sp_comprar_entrada (FOR UPDATE)"], PGC)
s.nodo(325, 165, 220, 120, "Réplica Hot Standby :5433", ["C:\\pgreplica\\data", "solo lectura", "pg_is_in_recovery() = true", "usuario replicador"], PGC)
s.line([(285, 225), (325, 225)], PGC)
s.text(305, 302, "→ WAL streaming asíncrono (slot replica_slot, sync_state = async)", 11, PGC, "bold", "middle")
s.text(60, 322, "Respaldo: pg_dump -Fc diario + pg_dumpall --globals-only", 11, "#3e4c59")
s.text(60, 339, "+ pg_basebackup semanal → C:\\backups\\pg (restore verificado)", 11, "#3e4c59")
s.text(60, 356, "Usuarios: u_admin, u_organiza, u_puerta, u_auditor (roles NOLOGIN)", 11, "#3e4c59")
# Oracle
s.rect(45, 395, 520, 320, "#ffffff", ORC, 8, sw=1.6)
s.text(60, 418, "Oracle AI Database 26ai Free — finanzas (ACID)", 14, ORC, "bold")
s.nodo(65, 435, 480, 125, "Instancia FREE · PDB FREEPDB1 :1521", ["esquema EVENTOPE (tablespace ts_eventope), 7 tablas",
       "auditoria_operacion particionada por trimestre (+ SPLIT)", "sp_liquidar_evento (bruto − comisión = neto)",
       "perfil prf_eventope_fin (5 intentos, bloqueo 1 h)"], ORC)
s.text(60, 585, "Respaldo: Data Pump expdp → C:\\backups\\oracle", 11, "#3e4c59")
s.text(60, 602, "Restore: impdp REMAP_SCHEMA → eventope_restore (verificado)", 11, "#3e4c59")
s.text(60, 619, "RMAN documentado (base en NOARCHIVELOG en el laboratorio)", 11, "#3e4c59")
s.text(60, 636, "Usuarios: u_admin_fin, u_analista_fin, u_tesorero, u_auditor_fin", 11, "#3e4c59")
s.text(60, 653, "IDs de PostgreSQL como referencias lógicas (_ref)", 11, "#3e4c59")
s.text(60, 670, "Replicación: no exigida (Data Guard no existe en Free)", 11, "#3e4c59")
# MongoDB
s.rect(585, 125, 545, 590, "#ffffff", MGC, 8, sw=1.6)
s.text(600, 148, "MongoDB 9.0 — contenido flexible (consistencia eventual)", 14, MGC, "bold")
s.nodo(605, 165, 505, 75, "Servicio principal :27017 (auth activa)", ["base eventope_nosql: 7 colecciones, 3100 documentos",
       "usuarios u_admin/app/analista/soporte/backup_mongo"], MGC)
s.text(605, 265, "Replicación — replica set rs_eventope (C:\\mongo_rs) · oplog asíncrono n1 → n2, n3", 11.5, MGC, "bold")
s.nodo(605, 275, 155, 88, "n1 :27018", ["PRIMARIO", "priority 2", "recibe escrituras"], MGC)
s.nodo(780, 275, 155, 88, "n2 :27019", ["SECUNDARIO", "priority 1", "failover 5.3 s"], MGC)
s.nodo(955, 275, 155, 88, "n3 :27020", ["SECUNDARIO oculto", "retraso 30 s", "priority 0"], MGC)
s.line([(682, 363), (682, 378), (1032, 378), (1032, 365)], MGC)
s.line([(857, 378), (857, 365)], MGC)
s.text(605, 400, "Fragmentación — sharded cluster (C:\\mongo_sh)", 12, MGC, "bold")
s.nodo(605, 410, 505, 60, "mongos :27040 (router)", ["la aplicación se conecta aquí; enruta con el mapa de chunks"], MGC)
s.nodo(605, 495, 155, 95, "config :27030", ["cfg_eventope", "mapa de chunks", "y zonas"], MGC)
s.nodo(780, 495, 155, 95, "shard 1 :27031", ["sh1_eventope", "hash < 0 · zona", "CLIENTES_A"], MGC)
s.nodo(955, 495, 155, 95, "shard 2 :27032", ["sh2_eventope", "hash ≥ 0 · zona", "CLIENTES_B"], MGC)
for x in (682, 857, 1032):
    s.line([(x, 470), (x, 495)], MGC)
s.text(605, 615, "comentarios_asistentes: { id_evento: hashed, id_cliente: 1 }", 11, "#3e4c59")
s.text(605, 632, "notificaciones: rango id_cliente 1–250 / 251–500 (zonas)", 11, "#3e4c59")
s.text(605, 649, "Respaldo: mongodump --gzip → C:\\backups\\mongo → mongorestore", 11, "#3e4c59")
s.text(605, 666, "Consulta por id_evento → SINGLE_SHARD; sin la clave → SHARD_MERGE", 11, "#3e4c59")
s.text(605, 683, "(replica set y sharding: laboratorios con los mismos datos restaurados)", 10.5, "#52606d", italic=True)
# Docker
s.rect(1165, 90, 710, 1085, "#f2f7fb", "#1d63ed", 10, dash=True)
s.text(1180, 112, "Docker Desktop (WSL2, límite 6 GB / 4 CPU)", 14, "#1d63ed", "bold")
# Cassandra
s.rect(1185, 125, 670, 300, "#ffffff", CSC, 8, sw=1.6)
s.text(1200, 148, "Cassandra 5.0.9 — QR y puerta (red eventope_cass_net)", 14, CSC, "bold")
s.nodo(1205, 165, 200, 120, "cass1 :9042", ["seed", "16 vnodes", "dc_lima / rack1", "~50 % de los tokens"], CSC)
s.nodo(1445, 165, 200, 120, "cass2 :9043", ["16 vnodes", "dc_lima / rack1", "réplica de todo (RF=2)", "~50 % de los tokens"], CSC)
s.nodo(1675, 165, 160, 120, "DbGate :3000", ["cliente gráfico", "web (S14)"], CSC, "#f0f8fb")
s.line([(1405, 205), (1445, 205)], CSC, both=True, label="gossip + réplica", lpos=(1425, 197))
s.line([(1675, 225), (1645, 225)], CSC)
s.text(1200, 310, "keyspace eventope_qr: NetworkTopologyStrategy {'dc_lima': 2}, 7 tablas por consulta", 11, "#3e4c59")
s.text(1200, 327, "Escritura ONE = asíncrona; nodo caído → hints → se entregan al volver", 11, "#3e4c59")
s.text(1200, 344, "Fragmentación: hash Murmur3 del token (prueba RF=1: 282 + 278 particiones)", 11, "#3e4c59")
s.text(1200, 361, "Respaldo: nodetool snapshot en ambos nodos → nodetool import (verificado)", 11, "#3e4c59")
s.text(1200, 378, "Usuarios: u_admin_cass, u_puerta_cass, u_ventas_cass, u_analista_cass", 11, "#3e4c59")
s.text(1200, 395, "QR dinámico: TTL + LWT (IF usado = false) contra la doble entrada", 11, "#3e4c59")
# Hadoop
s.rect(1185, 445, 670, 715, "#ffffff", HDC, 8, sw=1.6)
s.text(1200, 468, "Hadoop 3.5 + Spark 3.5 — analítica (red bigdata_net)", 14, HDC, "bold")
s.nodo(1205, 485, 190, 95, "namenode :9870/9000", ["HDFS: metadatos", "(índice de bloques)"], HDC)
s.nodo(1415, 485, 190, 95, "datanode :9864", ["HDFS: bloques", "copia 1 de cada bloque"], HDC)
s.nodo(1625, 485, 190, 95, "datanode2 :9865", ["HDFS: bloques", "copia 2 (replicación 2)"], HDC)
s.nodo(1205, 610, 190, 95, "resourcemanager :8088", ["YARN: reparte", "CPU y memoria"], HDC)
s.nodo(1415, 610, 190, 95, "nodemanager :8042", ["YARN: ejecuta", "MapReduce (grep)"], HDC)
s.line([(1395, 532), (1415, 532)], HDC, both=True)
s.line([(1605, 532), (1625, 532)], HDC, both=True)
s.line([(1395, 657), (1415, 657)], HDC, both=True)
s.nodo(1205, 740, 630, 150, "jupyter :8888 — JupyterLab + PySpark 3.5 (Spark SQL + Hive)", [
       "notebook EventoPe_BigData.ipynb · base Hive eventope_dw (catálogo Derby)",
       "7 datasets Parquet: dim_evento, dim_cliente, fact_ventas (P mes),",
       "fact_accesos (P fecha), fact_comentarios, fact_liquidaciones, resumen_evento",
       "consulta cruzada: ventas + asistencia + calificación + comisión por evento",
       "conciliación PG ↔ Oracle · lee de Windows vía host.docker.internal"], SPC, "#fff6f0")
s.line([(1720, 740), (1720, 580)], SPC)
s.text(1712, 700, "escribe Parquet", 11, SPC, "bold", "end")
s.text(1200, 920, "Verificación: hdfs dfs -ls/-du/-count, hdfs fsck (HEALTHY, replicación 2.0), dfsadmin -report,", 11, "#3e4c59")
s.text(1200, 937, "yarn application -list (2 trabajos SUCCEEDED), relectura de Parquet desde HDFS", 11, "#3e4c59")
# flujos hacia Spark (por pasillos libres; los nombres van en la leyenda de conexiones)
s.line([(565, 250), (579, 250), (579, 736), (1156, 736), (1156, 830), (1205, 830)], PGC, dash=True)
s.line([(565, 560), (574, 560), (574, 744), (1150, 744), (1150, 852), (1205, 852)], ORC, dash=True)
s.line([(1110, 200), (1161, 200), (1161, 810), (1205, 810)], MGC, dash=True)
s.line([(1855, 300), (1868, 300), (1868, 532), (1815, 532)], CSC, dash=True)
s.text(1728, 612, "COPY TO csv", 11, CSC, "bold")
s.text(1728, 627, "→ hdfs dfs -put", 11, CSC, "bold")
s.text(1200, 975, "Conexiones hacia Spark (líneas punteadas)", 12.5, "#1f2933", "bold")
for i, (col, t) in enumerate([(PGC, "PostgreSQL → JDBC, usuario u_auditor (solo lectura)"),
                              (ORC, "Oracle → JDBC ojdbc11, usuario u_auditor_fin (solo lectura)"),
                              (MGC, "MongoDB → conector Spark 10.7, usuario u_analista_mongo (solo find)"),
                              (CSC, "Cassandra → CSV con COPY TO, ingesta a HDFS con hdfs dfs -put")]):
    yy = 998 + 22 * i
    s.p.append(f'<line x1="1205" y1="{yy - 4}" x2="1245" y2="{yy - 4}" stroke="{col}" stroke-width="2" stroke-dasharray="7 5"/>')
    s.text(1255, yy, t, 11.5, "#3e4c59")
# flujo de negocio y consistencia
s.rect(25, 750, 1120, 425, "#ffffff", "#cbd2d9", 10)
s.text(40, 775, "Flujo de negocio de la demo (los mismos IDs en todos los motores)", 14, "#1f2933", "bold")
flujo = [("1. Compra", "PostgreSQL", PGC, ["sp_comprar_entrada", "transacción + entradas", "id_transaccion, id_entrada"]),
         ("2. Comprobante", "Oracle", ORC, ["comprobante_pago", "comisión 3–5 %", "sp_liquidar_evento"]),
         ("3. QR e ingreso", "Cassandra", CSC, ["codigo_qr con TTL", "LWT en puerta", "accesos y alertas"]),
         ("4. Reseña", "MongoDB", MGC, ["comentarios_asistentes", "solo entradas USADAS", "v_calificacion_evento"]),
         ("5. Analítica", "Hadoop/Spark", HDC, ["resumen_evento", "ventas + asistencia +", "calificación + comisión"])]
for i, (t, m, c, l) in enumerate(flujo):
    x = 45 + i * 218
    s.nodo(x, 790, 190, 120, f"{t} · {m}", l, c)
    if i < 4:
        s.line([(x + 190, 850), (x + 218, 850)], "#3e4c59")
s.text(40, 945, "Consistencia y distribución", 13, "#1f2933", "bold")
filas = [("PostgreSQL", "ACID · partición por rango (trimestre) · réplica streaming asíncrona"),
         ("Oracle", "ACID · partición por rango en auditoria_operacion · respaldo Data Pump"),
         ("MongoDB", "eventual · replica set de 3 nodos (oplog) · sharding hash y por zonas"),
         ("Cassandra", "eventual afinable (ONE / QUORUM / ALL) · anillo de 2 nodos RF=2 · hash Murmur3"),
         ("Hadoop", "lote (batch) · bloques HDFS con 2 copias · particiones Hive por fecha y mes · Spark SQL")]
for i, (m, d) in enumerate(filas):
    s.text(55, 968 + 19 * i, m, 11.5, [PGC, ORC, MGC, CSC, HDC][i], "bold")
    s.text(160, 968 + 19 * i, d, 11.5, "#3e4c59")
s.text(40, 1085, "IDs compartidos: id_organizador, id_evento, id_zona, id_cliente, id_transaccion, id_entrada nacen en PostgreSQL;", 11.5, "#3e4c59")
s.text(40, 1102, "codigo_qr nace en Cassandra. Entre motores no hay llaves foráneas: solo referencias lógicas (en Oracle, columnas _ref).", 11.5, "#3e4c59")
s.text(40, 1119, "Seguridad: cada motor tiene usuarios con mínimo privilegio; Spark lee solo con usuarios de lectura.", 11.5, "#3e4c59")
s.text(40, 1136, "Respaldo fuera del repositorio: C:\\backups\\{pg, oracle, mongo, cassandra}; HDFS persiste en volúmenes de Docker.", 11.5, "#3e4c59")
arq = s.guardar("diagrama_arquitectura")

for n, (w, h) in [("diagrama_logico_mongodb", mongo), ("diagrama_logico_cassandra", cass),
                  ("diagrama_logico_hadoop", had), ("diagrama_arquitectura", arq)]:
    print(n, w, h)
