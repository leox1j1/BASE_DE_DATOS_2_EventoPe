// 3. Indices.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: (A) medir con explain("executionStats") el efecto de un índice
// sobre una colección de prueba de 500 000 documentos; (B) crear los índices reales,
// cada uno derivado de una operación del análisis de carga (ver 2. Colecciones.js).
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"):
//   mongosh "mongodb://localhost:27017/eventope_nosql" --file "3. Indices.js"
// Todo el resultado sale en la consola: tomar las capturas de esa salida.
// (Si ya se activó la seguridad del script 5, agregar: -u u_admin_mongo -p --authenticationDatabase admin)

db = db.getSiblingDB("eventope_nosql");

// Resume un explain: etapas del plan ganador + docs/llaves examinados + tiempo
function resumen(exp) {
  const etapas = [];
  (function recorrer(n) {
    if (!n || typeof n !== "object") return;
    if (n.stage) etapas.push(n.stage + (n.indexName ? "(" + n.indexName + ")" : ""));
    ["queryPlan", "inputStage", "outerStage", "innerStage"].forEach((k) => recorrer(n[k]));
    (n.inputStages || []).forEach(recorrer);
  })(exp.queryPlanner.winningPlan);
  const s = exp.executionStats;
  return { plan: etapas.join(" <- "), devueltos: s.nReturned, docs_examinados: s.totalDocsExamined,
           llaves_examinadas: s.totalKeysExamined, tiempo_ms: s.executionTimeMillis };
}

// ===========================================================================
// PARTE A. Prueba de rendimiento (colección temporal de 500 000 documentos)
// ===========================================================================
print("\n=== A.1 Creando prueba_resenas con 500 000 documentos (tarda unos segundos) ===");
db.prueba_resenas.drop();
for (let lote = 0; lote < 50; lote++) {
  const docs = [];
  for (let i = 1; i <= 10000; i++) {
    const n = lote * 10000 + i;
    docs.push({ id_cliente: NumberInt((n * 7) % 50000 + 1), id_evento: NumberInt(n % 40 + 1),
                calificacion: NumberInt(n % 5 + 1), fecha: new Date(Date.UTC(2026, 0, 1) + (n % 330) * 86400000) });
  }
  db.prueba_resenas.insertMany(docs, { ordered: false });
}
print("documentos: " + db.prueba_resenas.countDocuments());

// Consulta: historial de reseñas de un cliente (50 000 clientes -> 10 documentos)
const consulta = { id_cliente: 12345 };

print("\n=== A.2 ANTES (sin índice) ===");
db.prueba_resenas.find(consulta).toArray();                                    // calienta caché
printjson(resumen(db.prueba_resenas.find(consulta).explain("executionStats")));
// Esperado: COLLSCAN, docs_examinados = 500000
// >>> CAPTURA: 04_indice_antes.png

print("\n=== A.3 Crear índice { id_cliente: 1 } ===");
db.prueba_resenas.createIndex({ id_cliente: 1 }, { name: "idx_prueba_cliente" });

print("\n=== A.4 DESPUÉS (con índice) ===");
db.prueba_resenas.find(consulta).toArray();
printjson(resumen(db.prueba_resenas.find(consulta).explain("executionStats")));
// Esperado: FETCH <- IXSCAN(idx_prueba_cliente), docs_examinados = 10
// >>> CAPTURA: 04_indice_despues.png
// RESULTADO REAL (01/12/2026): COLLSCAN 500000 docs, 213 ms -> IXSCAN 10 docs, 0 ms.

db.prueba_resenas.drop();                                                      // A.5 limpiar

// ===========================================================================
// PARTE B. Índices reales (número de operación del análisis de carga entre [ ])
// Regla ESR (Igualdad, Orden, Rango) para el orden de campos en los compuestos.
// ===========================================================================
print("\n=== B. Creando índices reales ===");

// [1] Ficha de un evento por id_evento; único: 1 documento por evento de PG
db.eventos_detalle.createIndex({ id_evento: 1 }, { unique: true, name: "uq_evento" });
// [2] Buscar por etiqueta y distrito (multikey: tags es un array)
db.eventos_detalle.createIndex({ tags: 1, "ubicacion.distrito": 1 }, { name: "idx_evento_tags_distrito" });
// [2] Búsqueda de texto libre en el buscador de la web (en español)
db.eventos_detalle.createIndex({ nombre: "text", descripcion: "text", tags: "text" },
                               { default_language: "spanish", name: "txt_evento_busqueda" });
// [2] "Eventos cerca de mí" (coordenadas [longitud, latitud])
db.eventos_detalle.createIndex({ "ubicacion.coordenadas": "2dsphere" }, { name: "geo_evento_ubicacion" });

// [3] Line-up de un evento: busca dentro del array presentaciones (multikey)
db.artistas_lineup.createIndex({ id_artista: 1 }, { unique: true, name: "uq_artista" });
db.artistas_lineup.createIndex({ "presentaciones.id_evento": 1 }, { name: "idx_artista_evento" });

// [4][5] Reseñas de un evento, más recientes primero (igualdad id_evento + orden fecha)
db.comentarios_asistentes.createIndex({ id_evento: 1, fecha: -1 }, { name: "idx_resena_evento_fecha" });
// [6] Regla de negocio: UNA reseña por entrada usada
db.comentarios_asistentes.createIndex({ id_entrada: 1 }, { unique: true, name: "uq_resena_entrada" });

// [7] Sesiones de un cliente, más recientes primero
db.historial_navegacion.createIndex({ id_cliente: 1, inicio: -1 }, { name: "idx_nav_cliente_inicio" });
db.historial_navegacion.createIndex({ id_sesion: 1 }, { unique: true, name: "uq_sesion" });

// [9] Bandeja de no leídas: igualdad (id_cliente, leida) + orden (fecha_envio)
db.notificaciones.createIndex({ id_cliente: 1, leida: 1, fecha_envio: -1 }, { name: "idx_notif_bandeja" });

// [10] Favoritos de un cliente (1 documento por cliente)
db.favoritos.createIndex({ id_cliente: 1 }, { unique: true, name: "uq_favoritos_cliente" });

// [11] Cola de soporte: igualdad (estado, prioridad) + orden (creado)
db.tickets_soporte.createIndex({ estado: 1, prioridad: 1, creado: 1 }, { name: "idx_ticket_cola" });
db.tickets_soporte.createIndex({ id_ticket: 1 }, { unique: true, name: "uq_ticket" });

// B.1 Verificación: índices por colección
print("\n=== B.1 Índices creados ===");
db.getCollectionNames().sort().forEach((c) =>
  print(c.padEnd(24) + db.getCollection(c).getIndexes().map((i) => i.name).join(", ")));
// >>> CAPTURA: 04_indices_creados.png

// B.2 Uso real: reseñas del evento 7 más recientes -> IXSCAN y SIN etapa SORT
// (los eventos 5, 10, 15... no tienen reseñas: en PG sus entradas quedaron VALIDA, no USADA)
print("\n=== B.2 Reseñas del evento 7 (índice compuesto evita ordenar en memoria) ===");
printjson(resumen(db.comentarios_asistentes.find({ id_evento: 7 }).sort({ fecha: -1 }).explain("executionStats")));

// B.3 Búsqueda de texto y geográfica usando sus índices
print("\n=== B.3 Búsqueda de texto: 'festival' ===");
printjson(db.eventos_detalle.find({ $text: { $search: "festival" } }, { _id: 0, id_evento: 1, nombre: 1 }).limit(3).toArray());
print("\n=== B.3 Eventos a menos de 3 km del Gran Teatro Nacional ===");
printjson(db.eventos_detalle.find({ "ubicacion.coordenadas": {
  $near: { $geometry: { type: "Point", coordinates: [-76.9960, -12.0880] }, $maxDistance: 3000 } } },
  { _id: 0, id_evento: 1, "ubicacion.lugar": 1 }).limit(5).toArray());
// >>> CAPTURA: 04_indice_uso_real.png

// B.4 La regla "una reseña por entrada" la hace cumplir el índice único -> debe FALLAR
print("\n=== B.4 Reseña duplicada de una entrada ya reseñada (debe fallar con E11000) ===");
try {
  const r = db.comentarios_asistentes.findOne({}, { _id: 0 });
  db.comentarios_asistentes.insertOne(r);
} catch (e) { print("Rechazado: " + e.message); }
// >>> CAPTURA: 04_indice_unico.png
