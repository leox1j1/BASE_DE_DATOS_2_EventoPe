// 3_Pruebas_Fragmentacion.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: DEMOSTRAR la fragmentación:
//   P1  índices adaptados al sharding (un índice único debe incluir la clave de fragmentación)
//   P2  cómo quedaron repartidos los documentos en los 2 shards
//   P3  completitud, disyunción y reconstrucción (reglas de S08)
//   P4  consulta DIRIGIDA (va a 1 shard) vs consulta a TODOS los shards (scatter-gather)
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"; después del mongorestore del script 2):
//   mongosh --port 27040 --file "Fragmentacion/Scripts/3_Pruebas_Fragmentacion.js"

const ev = db.getSiblingDB("eventope_nosql");
const shard = (p) => new Mongo("mongodb://localhost:" + p + "/?directConnection=true").getDB("eventope_nosql");
const S1 = shard(27031), S2 = shard(27032);

// ---------------------------------------------------------------------------
print("=== P1. Índices (mismos de \"3. Indices.js\", adaptados al sharding) ===");
// Regla de MongoDB: en una colección fragmentada, un índice ÚNICO debe empezar por la
// clave de fragmentación (cada shard solo puede comprobar unicidad en sus propios datos).
try {
  ev.comentarios_asistentes.createIndex({ id_entrada: 1 }, { unique: true, name: "uq_resena_entrada" });
} catch (e) { print("RECHAZADO uq_resena_entrada {id_entrada}: " + e.codeName); }
// Solución: { id_evento, id_cliente, id_entrada } es equivalente, porque cada entrada
// pertenece a UN solo evento y a UN solo cliente -> sigue habiendo 1 reseña por entrada.
ev.comentarios_asistentes.createIndex({ id_evento: 1, id_cliente: 1, id_entrada: 1 }, { unique: true, name: "uq_resena_entrada_sh" });
ev.comentarios_asistentes.createIndex({ id_evento: 1, fecha: -1 }, { name: "idx_resena_evento_fecha" });
ev.notificaciones.createIndex({ id_cliente: 1, leida: 1, fecha_envio: -1 }, { name: "idx_notif_bandeja" });
// Colecciones sin fragmentar: índices iguales a los originales
ev.eventos_detalle.createIndex({ id_evento: 1 }, { unique: true, name: "uq_evento" });
ev.eventos_detalle.createIndex({ tags: 1, "ubicacion.distrito": 1 }, { name: "idx_evento_tags_distrito" });
ev.eventos_detalle.createIndex({ nombre: "text", descripcion: "text", tags: "text" },
                               { name: "txt_evento_busqueda", default_language: "spanish" });
ev.eventos_detalle.createIndex({ "ubicacion.coordenadas": "2dsphere" }, { name: "geo_evento_ubicacion" });
ev.artistas_lineup.createIndex({ id_artista: 1 }, { unique: true, name: "uq_artista" });
ev.artistas_lineup.createIndex({ "presentaciones.id_evento": 1 }, { name: "idx_artista_evento" });
ev.historial_navegacion.createIndex({ id_cliente: 1, inicio: -1 }, { name: "idx_nav_cliente_inicio" });
ev.historial_navegacion.createIndex({ id_sesion: 1 }, { unique: true, name: "uq_sesion" });
ev.favoritos.createIndex({ id_cliente: 1 }, { unique: true, name: "uq_favoritos_cliente" });
ev.tickets_soporte.createIndex({ estado: 1, prioridad: 1, creado: 1 }, { name: "idx_ticket_cola" });
ev.tickets_soporte.createIndex({ id_ticket: 1 }, { unique: true, name: "uq_ticket" });
print("ACEPTADO uq_resena_entrada_sh {id_evento, id_cliente, id_entrada}");
print("índices en comentarios_asistentes: " + ev.comentarios_asistentes.getIndexes().map((i) => i.name).join(", "));
// >>> CAPTURA: 07_indice_unico_sharding.png

// ---------------------------------------------------------------------------
print("\n=== P2. Distribución de documentos por shard ===");
print("\n--- comentarios_asistentes (hash) ---");
printjson(ev.comentarios_asistentes.getShardDistribution());
// El hash no reparte 50/50 aquí porque solo 28 eventos tienen reseñas (pocos valores
// distintos de id_evento): un evento entero cae en un shard. Con miles de eventos el
// reparto se equilibra; y si un evento masivo crece, su chunk se puede partir por id_cliente.
// >>> CAPTURA: 07_distribucion_hash.png
print("\n--- notificaciones (rango con zonas) ---");
printjson(ev.notificaciones.getShardDistribution());
const rango = (d) => d.notificaciones.aggregate([{ $group: { _id: null, min: { $min: "$id_cliente" }, max: { $max: "$id_cliente" } } }]).toArray()[0];
print("id_cliente guardados en sh1_eventope: " + rango(S1).min + ".." + rango(S1).max + "   (zona CLIENTES_A 1..250)");
print("id_cliente guardados en sh2_eventope: " + rango(S2).min + ".." + rango(S2).max + "   (zona CLIENTES_B 251..500)");
// >>> CAPTURA: 07_distribucion_zonas.png

// ---------------------------------------------------------------------------
print("\n=== P3. Completitud, disyunción y reconstrucción ===");
print("coleccion".padEnd(24) + "shard1".padStart(8) + "shard2".padStart(8) + "  suma" + "  via mongos" + "  ok");
["comentarios_asistentes", "notificaciones"].forEach((c) => {
  const a = S1.getCollection(c).countDocuments(), b = S2.getCollection(c).countDocuments();
  const m = ev.getCollection(c).countDocuments();
  print(c.padEnd(24) + String(a).padStart(8) + String(b).padStart(8) + String(a + b).padStart(6) +
        String(m).padStart(12) + "  " + (a + b === m ? "SI" : "NO"));
});
// Disyunción: ningún documento está en los dos shards a la vez
const ids = (d) => d.notificaciones.find({}, { _id: 1 }).toArray().map((x) => String(x._id));
const en2 = new Set(ids(S2));
print("notificaciones repetidas en ambos shards: " + ids(S1).filter((i) => en2.has(i)).length);
print("total de la base vía mongos: " +
      ev.getCollectionInfos({ type: "collection" }).filter((c) => !c.name.startsWith("system."))
        .reduce((s, c) => s + ev.getCollection(c.name).countDocuments(), 0) + " documentos (3100 esperados)");
// >>> CAPTURA: 07_reconstruccion.png

// ---------------------------------------------------------------------------
print("\n=== P4. Enrutamiento de consultas por el mongos ===");
const ver = (c, filtro, pregunta) => {
  const e = ev.getCollection(c).find(filtro).explain("executionStats");
  const w = e.queryPlanner.winningPlan;
  print("\n" + pregunta + "\n  " + c + ".find(" + JSON.stringify(filtro) + ")");
  print("  etapa=" + w.stage + "   shards consultados=" + (w.shards || []).map((s) => s.shardName).join(", ") +
        "   documentos=" + e.executionStats.nReturned);
};
ver("comentarios_asistentes", { id_evento: 7 }, "Reseñas del evento 7 (incluye la clave -> DIRIGIDA):");
ver("notificaciones", { id_cliente: 253, leida: false }, "No leídas del cliente 253 (zona CLIENTES_B -> DIRIGIDA):");
ver("notificaciones", { id_cliente: { $lte: 100 } }, "Clientes 1..100 (rango dentro de CLIENTES_A -> DIRIGIDA):");
// >>> CAPTURA: 07_consulta_dirigida.png
ver("comentarios_asistentes", { calificacion: 5 }, "Reseñas de 5 estrellas (sin la clave -> TODOS los shards):");
print("\nSINGLE_SHARD = el mongos fue a un solo shard; SHARD_MERGE = preguntó a todos y unió.");
print("Por eso la clave se eligió según la consulta más frecuente (análisis de carga de 2. Colecciones.js).");
// >>> CAPTURA: 07_consulta_todos_shards.png

// ===========================================================================
// APAGAR TODO al terminar (libera RAM; el servicio 27017 sigue normal). Primero el router:
//   foreach ($p in 27040, 27031, 27032, 27030) { mongosh --port $p --quiet --eval "db.getSiblingDB('admin').adminCommand({shutdown:1, force:true})" }
// Es NORMAL que salga "MongoNetworkError ... closed / ECONNRESET" por cada puerto: el
// servidor se apaga y corta la conexión antes de responder. Comprobar: Get-Process mongod, mongos
// (solo debe quedar 1 mongod: el servicio 27017).
// Para volver a levantarlo otro día: los Start-Process del PASO 1 y del PASO 3 del script 1
// (los datos y el mapa de chunks se conservan en C:\mongo_sh).
// ===========================================================================
