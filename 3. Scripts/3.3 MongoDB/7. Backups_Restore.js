// 7. Backups_Restore.js | EventoPe | MongoDB 9.0.8 + Database Tools 100.20.1
// Autor: Leo | Propósito: estrategia de respaldo y RESTAURACIÓN VERIFICADA.
//
// ESTRATEGIA
// | Tipo                     | Herramienta                       | Frecuencia | Para qué                                  |
// |--------------------------|-----------------------------------|------------|-------------------------------------------|
// | Lógico completo de la BD | mongodump --gzip --archive        | Diario     | recuperar colecciones/datos borrados,     |
// |                          |                                   |            | llevar la BD a otra PC                    |
// | Punto en el tiempo       | mongodump --oplog (replica set)   | Diario     | restaurar hasta un instante exacto        |
// |                          | + mongorestore --oplogReplay      |            | (se aplica en el replica set del lab 09)  |
// | Copia viva               | Replica set de 3 nodos            | Continuo   | si cae el primario, otro nodo sigue       |
// Retención: 7 archivos diarios. Usuario dedicado: u_backup_mongo (roles backup/restore,
// mínimo privilegio: no puede leer con find ni administrar usuarios).
// Los respaldos viven FUERA del repo, en C:\backups\mongo (solo se suben evidencias).
//
// Prueba de restauración: se restaura en una base NUEVA (eventope_restore) con
// --nsFrom/--nsTo, y se compara con el origen sin tocar la base real
// (mismo enfoque que en PostgreSQL y Oracle).
//
// Las herramientas mongodump/mongorestore se ejecutan en PowerShell. Al no poner -p,
// piden la contraseña de u_backup_mongo (no queda escrita en el historial).

// ===========================================================================
// PARTE A. Respaldo (PowerShell)
// ===========================================================================
//   New-Item -ItemType Directory -Force C:\backups\mongo
//   mongodump --host localhost --port 27017 -u u_backup_mongo --authenticationDatabase admin --db eventope_nosql --gzip --archive="C:\backups\mongo\eventope_nosql_20261201.archive.gz"
//
// Debe listar cada colección "done dumping eventope_nosql.<coleccion> (N documents)".
// >>> CAPTURA: 08_mongodump.png
//   Get-ChildItem C:\backups\mongo
// >>> CAPTURA: 08_backup_archivos.png

// ===========================================================================
// PARTE B. Restauración de prueba en otra base (PowerShell)
// ===========================================================================
//   mongorestore --host localhost --port 27017 -u u_backup_mongo --authenticationDatabase admin --gzip --archive="C:\backups\mongo\eventope_nosql_20261201.archive.gz" --nsInclude="eventope_nosql.*" --nsFrom="eventope_nosql.*" --nsTo="eventope_restore.*"
//
// Debe terminar con "N document(s) restored successfully. 0 document(s) failed to restore."
// >>> CAPTURA: 08_restore_log.png

// ===========================================================================
// PARTE C. Verificación origen vs restaurado. Ejecutar ESTE archivo (PowerShell):
//   mongosh "mongodb://localhost:27017/admin" -u u_admin_mongo -p --file "7. Backups_Restore.js"
// ===========================================================================
const origen = db.getSiblingDB("eventope_nosql");
const copia  = db.getSiblingDB("eventope_restore");

print("\n=== C.1 Documentos por colección: origen vs restaurado ===");
print("coleccion".padEnd(24) + "origen".padStart(8) + "restaurado".padStart(12) + "  ok");
origen.getCollectionInfos({ type: "collection" }).map((c) => c.name)
      .filter((c) => !c.startsWith("system."))            // system.views es interna (guarda la vista)
      .sort().forEach((c) => {
  const a = origen.getCollection(c).countDocuments(), b = copia.getCollection(c).countDocuments();
  print(c.padEnd(24) + String(a).padStart(8) + String(b).padStart(12) + "  " + (a === b ? "SI" : "NO"));
});
// >>> CAPTURA: 08_conteos_comparados.png

print("\n=== C.2 También se restauraron índices, validación y la vista ===");
print("índices origen/copia en comentarios_asistentes: " +
      origen.comentarios_asistentes.getIndexes().length + " / " + copia.comentarios_asistentes.getIndexes().length);
print("validación $jsonSchema en la copia: " +
      (copia.getCollectionInfos({ name: "comentarios_asistentes" })[0].options.validator ? "SI" : "NO"));
print("vistas en la copia: " + copia.getCollectionInfos({ type: "view" }).map((v) => v.name));

print("\n=== C.3 Comparación de contenido: suma de calificaciones y huella del evento 12 ===");
const suma = (d) => d.comentarios_asistentes.aggregate([{ $group: { _id: null, s: { $sum: "$calificacion" } } }]).toArray()[0].s;
print("suma calificaciones origen/copia: " + suma(origen) + " / " + suma(copia));
const huella = (d) => JSON.stringify(d.eventos_detalle.findOne({ id_evento: 12 }, { _id: 0 }));
print("documento del evento 12 idéntico: " + (huella(origen) === huella(copia) ? "SI" : "NO"));
// >>> CAPTURA: 08_restore_verificado.png

// ===========================================================================
// PARTE D. Limpieza (opcional, después de las capturas) — como u_admin_mongo:
//   mongosh "mongodb://localhost:27017/admin" -u u_admin_mongo -p --quiet --eval "db.getSiblingDB('eventope_restore').dropDatabase()"
// ===========================================================================
