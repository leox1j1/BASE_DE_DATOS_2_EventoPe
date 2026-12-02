// 2_Fragmentar_Colecciones.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: registrar los shards y definir CÓMO se fragmenta cada colección.
//
// DISEÑO DE FRAGMENTACIÓN
// | Colección              | Tipo                         | Clave de fragmentación             | Por qué                                        |
// |------------------------|------------------------------|------------------------------------|------------------------------------------------|
// | comentarios_asistentes | Horizontal por HASH          | { id_evento: "hashed", id_cliente: 1 } | la consulta principal es "reseñas del evento X": |
// |                        |                              |                                    | con id_evento al inicio va a UN shard; el hash |
// |                        |                              |                                    | reparte los eventos entre shards; id_cliente   |
// |                        |                              |                                    | permite partir un evento masivo en más chunks  |
// | notificaciones         | Horizontal por RANGO + zonas | { id_cliente: 1 }                  | predicados explícitos (como en PostgreSQL):    |
// |                        |                              |   zona CLIENTES_A: id_cliente 1..250   -> shard 1 | la bandeja de un cliente se lee de UN shard |
// |                        |                              |   zona CLIENTES_B: id_cliente 251..500 -> shard 2 |                              |
// | las otras 5            | Sin fragmentar               | -                                  | son pequeñas (40-1000 docs); viven en el shard |
// |                        |                              |                                    | primario de la base (sh1_eventope)             |
//
// Reglas de corrección de la fragmentación (S08), aplicadas a notificaciones:
//   completitud    : MinKey..251 + 251..MaxKey cubren todo valor de id_cliente
//   disyunción     : los rangos no se solapan (cada documento vive en un solo shard)
//   reconstrucción : el mongos une los fragmentos (unión) -> el script 3 lo comprueba
//
// FRAGMENTACIÓN VERTICAL en el sistema completo (entre motores): el evento se parte por
// columnas con la MISMA llave id_evento: PostgreSQL guarda lo transaccional
// (evento_cultural: fecha, estado, cupos) y MongoDB lo flexible (eventos_detalle: faqs,
// imágenes, ubicación; artistas_lineup). Se reconstruye uniendo por id_evento (Hadoop).
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"; se conecta al router mongos):
//   mongosh --port 27040 --file "Fragmentacion/Scripts/2_Fragmentar_Colecciones.js"

const cfg = db.getSiblingDB("config");
// para mostrar MinKey / MaxKey / valores hash de forma legible
const val = (v) => (v && v._bsontype) ? (["MinKey", "MaxKey"].includes(v._bsontype) ? v._bsontype : v.toString()) : JSON.stringify(v);
const fmt = (o) => "{ " + Object.entries(o).map(([k, v]) => k + ": " + val(v)).join(", ") + " }";
const resumen = (r) => print((r.collectionsharded || "") + "   ok=" + r.ok);

print("=== F1. Registrar los shards en el clúster ===");
["sh1_eventope/localhost:27031", "sh2_eventope/localhost:27032"].forEach((s) => {
  const r = sh.addShard(s);
  print(s.padEnd(32) + "ok=" + r.ok);
});
db.adminCommand({ listShards: 1 }).shards.forEach((s) => print("  shard " + s._id.padEnd(14) + s.host));
// >>> CAPTURA: 07_shards_registrados.png

// F2. Crear las 7 colecciones con su validación (se reutiliza "2. Colecciones.js").
// La prueba 2.9 de ese archivo inserta un documento inválido a propósito: ese error se ignora.
try { load("2. Colecciones.js"); } catch (e) { /* 2.9: "Document failed validation" (esperado) */ }
const ev = db.getSiblingDB("eventope_nosql");
print("\nF2. Colecciones creadas: " + ev.getCollectionNames().filter((c) => !c.startsWith("system.")).length);

print("\n=== F3. Fragmentar comentarios_asistentes por HASH ===");
sh.enableSharding("eventope_nosql");
resumen(sh.shardCollection("eventope_nosql.comentarios_asistentes", { id_evento: "hashed", id_cliente: 1 }));

print("\n=== F4. Fragmentar notificaciones por RANGO con zonas ===");
sh.addShardToZone("sh1_eventope", "CLIENTES_A");
sh.addShardToZone("sh2_eventope", "CLIENTES_B");
sh.updateZoneKeyRange("eventope_nosql.notificaciones", { id_cliente: MinKey }, { id_cliente: 251 }, "CLIENTES_A");
sh.updateZoneKeyRange("eventope_nosql.notificaciones", { id_cliente: 251 }, { id_cliente: MaxKey }, "CLIENTES_B");
resumen(sh.shardCollection("eventope_nosql.notificaciones", { id_cliente: 1 }));

print("\n=== F5. Mapa del config server: chunks (fragmentos) por colección y shard ===");
cfg.collections.find({ _id: /^eventope_nosql\./ }).forEach((c) => {
  print("\n" + c._id + "   clave: " + fmt(c.key));
  cfg.chunks.find({ uuid: c.uuid }).sort({ min: 1 }).forEach((k) =>
    print("  " + k.shard.padEnd(14) + fmt(k.min) + "  ->  " + fmt(k.max)));
});
// comentarios: el mongos calcula hash(id_evento) (un número de 64 bits con signo):
// hash negativo -> un shard, hash positivo -> el otro (1 chunk por shard al inicio).
print("\nZonas:");
cfg.tags.find({ ns: "eventope_nosql.notificaciones" }).sort({ min: 1 }).forEach((t) =>
  print("  " + t.tag.padEnd(12) + fmt(t.min) + "  ->  " + fmt(t.max)));
print("\nShard primario de eventope_nosql (aloja las colecciones sin fragmentar): " +
      cfg.databases.findOne({ _id: "eventope_nosql" }).primary);
// >>> CAPTURA: 07_mapa_chunks.png

// ===========================================================================
// PASO SIGUIENTE (PowerShell): cargar los datos A TRAVÉS del mongos reutilizando el
// respaldo del script 7. El mongos decide a qué shard va cada documento.
// --noIndexRestore: los índices se crean en el script 3, adaptados al sharding.
//   mongorestore --host localhost --port 27040 --gzip --archive="C:\backups\mongo\eventope_nosql_20261201.archive.gz" --nsInclude="eventope_nosql.*" --noIndexRestore
// Debe terminar con "3100 document(s) restored successfully. 0 document(s) failed".
// >>> CAPTURA: 07_restore_mongos.png
// Luego seguir con 3_Pruebas_Fragmentacion.js
// ===========================================================================
