// 4. Procedure_Functions.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: equivalente a "1 procedimiento o función por base de datos".
//
// MongoDB no tiene procedimientos almacenados como PostgreSQL u Oracle (el JavaScript
// en el servidor está obsoleto). Sus equivalentes son:
//   (1) Una función reutilizable con validaciones de negocio, que hace una escritura
//       ATÓMICA (un solo updateOne): sp_agregar_favorito(id_cliente, id_evento).
//   (2) Una VISTA guardada en el servidor (db.createView) con un pipeline de agregación:
//       v_calificacion_evento, que cualquier usuario consulta como una colección.
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"):
//   mongosh "mongodb://localhost:27017/eventope_nosql" --file "4. Procedure_Functions.js"
// La función vive en la sesión: para usarla en Compass, pegar el bloque 4.1 primero.

db = db.getSiblingDB("eventope_nosql");

// ===========================================================================
// 4.1 Función sp_agregar_favorito
// Reglas: (1) el evento existe; (2) solo eventos PROGRAMADOS (no tiene sentido guardar
// uno finalizado o cancelado); (3) el cliente existe; (4) no repetir el evento;
// (5) máximo 50 favoritos. La escritura es atómica: el filtro del updateOne vuelve a
// comprobar (4) y (5), así dos clics simultáneos no pueden duplicar el favorito.
// ===========================================================================
function sp_agregar_favorito(id_cliente, id_evento) {
  const ev = db.eventos_detalle.findOne({ id_evento: id_evento }, { estado: 1, nombre: 1 });
  if (!ev) throw new Error("ERR-01 El evento " + id_evento + " no existe.");
  if (ev.estado !== "PROGRAMADO")
    throw new Error("ERR-02 El evento " + id_evento + " está " + ev.estado + ": solo se guardan eventos PROGRAMADOS.");
  if (!db.favoritos.findOne({ id_cliente: id_cliente }, { _id: 1 }))
    throw new Error("ERR-03 El cliente " + id_cliente + " no existe.");

  const r = db.favoritos.updateOne(
    { id_cliente: id_cliente,
      "eventos.id_evento": { $ne: id_evento },          // regla 4 dentro de la escritura
      "eventos.49": { $exists: false } },               // regla 5: menos de 50 elementos
    { $push: { eventos: { id_evento: NumberInt(id_evento), agregado: new Date() } },
      $set:  { actualizado: new Date() } }
  );
  if (r.modifiedCount === 0)
    throw new Error("ERR-04 El evento " + id_evento + " ya está en favoritos del cliente " + id_cliente + " (o llegó a 50).");
  return "OK: '" + ev.nombre + "' agregado a favoritos del cliente " + id_cliente;
}

// ===========================================================================
// 4.2 Vista v_calificacion_evento (objeto guardado en el servidor)
// Por evento: reseñas, promedio general y por aspecto, y % de reseñas positivas (4-5).
// ===========================================================================
db.v_calificacion_evento.drop();
db.createView("v_calificacion_evento", "comentarios_asistentes", [
  { $group: { _id: "$id_evento",
              resenas: { $sum: 1 },
              promedio: { $avg: "$calificacion" },
              sonido: { $avg: "$aspectos.sonido" },
              ingreso_qr: { $avg: "$aspectos.ingreso_qr" },
              positivas: { $sum: { $cond: [{ $gte: ["$calificacion", 4] }, 1, 0] } } } },
  { $lookup: { from: "eventos_detalle", localField: "_id", foreignField: "id_evento", as: "ev" } },
  { $unwind: "$ev" },
  { $project: { _id: 0, id_evento: "$_id", nombre: "$ev.nombre", categoria: "$ev.categoria", resenas: 1,
                promedio: { $round: ["$promedio", 2] }, sonido: { $round: ["$sonido", 2] },
                ingreso_qr: { $round: ["$ingreso_qr", 2] },
                pct_positivas: { $round: [{ $multiply: [{ $divide: ["$positivas", "$resenas"] }, 100] }, 1] } } }
]);
print("Vista creada. Objetos de la base: " + db.getCollectionInfos({ type: "view" }).map((v) => v.name));
// >>> CAPTURA: 05_funcion_vista_creada.png

// ===========================================================================
// PRUEBAS
// ===========================================================================
const probar = (titulo, fn) => {
  print("\n=== " + titulo + " ===");
  try { print(fn()); } catch (e) { print("RECHAZADO -> " + e.message); }
};

// P0. Estado antes: favoritos del cliente 1
print("\n=== P0. Favoritos del cliente 1 (antes) ===");
printjson(db.favoritos.findOne({ id_cliente: 1 }, { _id: 0, id_cliente: 1, "eventos.id_evento": 1 }));

probar("P1. Caso correcto: cliente 1 guarda el evento 38 (PROGRAMADO)", () => sp_agregar_favorito(1, 38));

print("\n=== P2. Favoritos del cliente 1 (después) ===");
printjson(db.favoritos.findOne({ id_cliente: 1 }, { _id: 0, id_cliente: 1, "eventos.id_evento": 1 }));
// >>> CAPTURA: 05_favorito_ok.png  (P0, P1 y P2)

probar("P3. Error: repetir el evento 38", () => sp_agregar_favorito(1, 38));
probar("P4. Error: evento 37 ya FINALIZADO", () => sp_agregar_favorito(1, 37));
probar("P5. Error: evento 999 no existe", () => sp_agregar_favorito(1, 999));
probar("P6. Error: cliente 9999 no existe", () => sp_agregar_favorito(9999, 40));
// >>> CAPTURA: 05_favorito_errores.png

// P7. Uso de la vista: los 5 eventos mejor calificados
print("\n=== P7. Top 5 eventos por calificación (vista v_calificacion_evento) ===");
printjson(db.v_calificacion_evento.find().sort({ promedio: -1, resenas: -1 }).limit(5).toArray());
// >>> CAPTURA: 05_vista_top5.png

// Limpieza opcional para volver a ejecutar la prueba P1 desde cero:
//   db.favoritos.updateOne({ id_cliente: 1 }, { $pull: { eventos: { id_evento: 38 } } })
