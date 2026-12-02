// 1_Consultas_NoSQL.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: consultas de negocio en 4 niveles (estructura de la guía S12):
//   Nivel 1  filtros y operadores de comparación
//   Nivel 2  lógica ($and, $or, $nor, $not, $elemMatch, $expr)
//   Nivel 3  ordenar, paginar y contar (sort, skip, limit, countDocuments)
//   Nivel 4  agregaciones ($match, $group, $lookup, $unwind, $facet, $bucket, $dateToString)
// Cada consulta responde una pregunta de un usuario real de EventoPe y usa los índices de
// "3. Indices.js" (se muestra el plan de algunas para evidenciarlo).
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"):
//   mongosh "mongodb://localhost:27017/eventope_nosql" -u u_admin_mongo -p --authenticationDatabase admin --file "Scripts/1_Consultas_NoSQL.js"
// Tomar una captura por nivel (10_consultas_nivel1.png ... nivel4).

db = db.getSiblingDB("eventope_nosql");

const ver = (titulo, resultado) => {
  print("\n--- " + titulo);
  const filas = Array.isArray(resultado) ? resultado : (resultado.toArray ? resultado.toArray() : [resultado]);
  filas.forEach((d) => print("  " + JSON.stringify(d)));
};
const plan = (cursor) => {          // etapas del plan ganador (para evidenciar el índice)
  const e = [];
  (function r(n) { if (!n) return; if (n.stage) e.push(n.stage + (n.indexName ? "(" + n.indexName + ")" : ""));
    ["queryPlan", "inputStage"].forEach((k) => r(n[k])); (n.inputStages || []).forEach(r); })(cursor.explain().queryPlanner.winningPlan);
  print("  plan: " + e.join(" <- "));
};

// ===========================================================================
print("\n================ NIVEL 1: filtros y comparación ================");
// ===========================================================================

// 1.1 Cartelera: ¿qué eventos siguen PROGRAMADOS? ($eq)
ver("1.1 Eventos programados (cartelera)",
  db.eventos_detalle.find({ estado: "PROGRAMADO" }, { _id: 0, id_evento: 1, nombre: 1, fecha_hora: 1, "ubicacion.lugar": 1 }));

// 1.2 Control de calidad: reseñas con calificación baja (<= 2) del evento 7 ($lte)
ver("1.2 Reseñas negativas del evento 7",
  db.comentarios_asistentes.find({ id_evento: 7, calificacion: { $lte: 2 } }, { _id: 0, id_cliente: 1, calificacion: 1, comentario: 1 }).limit(5));

// 1.3 Eventos en San Borja o Santiago de Surco ($in, mejor que $or sobre el mismo campo)
ver("1.3 Eventos en San Borja o Surco",
  db.eventos_detalle.find({ "ubicacion.distrito": { $in: ["San Borja", "Santiago de Surco"] } },
                          { _id: 0, id_evento: 1, nombre: 1, "ubicacion.lugar": 1 }).limit(6));

// 1.4 Soporte: tickets de prioridad ALTA que NO están cerrados ($ne)
ver("1.4 Tickets ALTA sin cerrar (primeros 5)",
  db.tickets_soporte.find({ prioridad: "ALTA", estado: { $ne: "CERRADO" } }, { _id: 0, id_ticket: 1, categoria: 1, estado: 1 }).limit(5));

// 1.5 Eventos que tienen restricción de edad (campo anidado con $gt) y su edad mínima
ver("1.5 Eventos con restricción de edad",
  db.eventos_detalle.find({ "politicas.edad_minima": { $gt: 0 } }, { _id: 0, nombre: 1, "politicas.edad_minima": 1 }).limit(5));
// >>> CAPTURA: 10_consultas_nivel1.png

// ===========================================================================
print("\n================ NIVEL 2: lógica y arrays ================");
// ===========================================================================

// 2.1 Marketing: sesiones desde celular que terminaron en compra (AND implícito)
ver("2.1 Sesiones Mobile que compraron",
  db.historial_navegacion.countDocuments({ dispositivo: "Mobile", convirtio: true }));

// 2.2 Bandeja: notificaciones NO leídas que son de reembolso O recordatorio ($or)
ver("2.2 No leídas de REEMBOLSO o RECORDATORIO",
  db.notificaciones.countDocuments({ leida: false, $or: [{ tipo: "REEMBOLSO" }, { tipo: "RECORDATORIO" }] }));

// 2.3 Programación: artistas que abren (orden 1) el evento 3 ($elemMatch: ambas condiciones en el MISMO elemento)
ver("2.3 Artista que abre el evento 3",
  db.artistas_lineup.find({ presentaciones: { $elemMatch: { id_evento: 3, orden: 1 } } }, { _id: 0, nombre: 1, tipo: 1 }));

// 2.4 Artistas con más de una presentación en la temporada ($expr + $size)
ver("2.4 Artistas con 2 o más presentaciones",
  db.artistas_lineup.find({ $expr: { $gte: [{ $size: "$presentaciones" }, 2] } },
                          { _id: 0, nombre: 1, n: { $size: "$presentaciones" } }).limit(5));

// 2.5 Tickets en los que soporte AÚN no ha respondido ($not + $elemMatch dentro del array mensajes)
ver("2.5 Tickets sin respuesta de soporte",
  db.tickets_soporte.countDocuments({ mensajes: { $not: { $elemMatch: { autor: "SOPORTE" } } } }));

// 2.6 Reseñas que NO son ni muy malas ni muy buenas ($nor)
ver("2.6 Reseñas neutras (ni 1 ni 5)",
  db.comentarios_asistentes.countDocuments({ $nor: [{ calificacion: 1 }, { calificacion: 5 }] }));
// >>> CAPTURA: 10_consultas_nivel2.png

// ===========================================================================
print("\n================ NIVEL 3: ordenar, paginar y contar ================");
// ===========================================================================

// 3.1 Web: las 5 reseñas más útiles (más votos) del evento 8
ver("3.1 Top 5 reseñas más útiles del evento 8",
  db.comentarios_asistentes.find({ id_evento: 8 }, { _id: 0, calificacion: 1, votos_util: 1, comentario: 1 })
                           .sort({ votos_util: -1 }).limit(5));

// 3.2 Cola de soporte, página 2 (5 por página): abiertos, prioridad ALTA, los más antiguos primero
const c32 = () => db.tickets_soporte.find({ estado: "ABIERTO", prioridad: "ALTA" }, { _id: 0, id_ticket: 1, categoria: 1, creado: 1 })
                                    .sort({ creado: 1 }).skip(5).limit(5);
ver("3.2 Tickets abiertos ALTA - página 2", c32());
plan(c32());   // usa idx_ticket_cola (igualdad estado+prioridad, orden creado): sin SORT en memoria

// 3.3 Bandeja de un cliente (el 117): no leídas, más recientes primero
const c33 = () => db.notificaciones.find({ id_cliente: 117, leida: false }, { _id: 0, tipo: 1, mensaje: 1, fecha_envio: 1 })
                                   .sort({ fecha_envio: -1 });
ver("3.3 Notificaciones no leídas del cliente 117", c33());
plan(c33());   // usa idx_notif_bandeja

// 3.4 ¿Cuántas sesiones fueron de visitantes anónimos?
ver("3.4 Sesiones anónimas", db.historial_navegacion.countDocuments({ id_cliente: null }));
// >>> CAPTURA: 10_consultas_nivel3.png

// ===========================================================================
print("\n================ NIVEL 4: agregaciones (analítica) ================");
// ===========================================================================

// 4.1 Organizadores: calificación promedio por CATEGORÍA de evento ($lookup al detalle)
ver("4.1 Calificación promedio por categoría", db.comentarios_asistentes.aggregate([
  { $lookup: { from: "eventos_detalle", localField: "id_evento", foreignField: "id_evento", as: "ev" } },
  { $unwind: "$ev" },
  { $group: { _id: "$ev.categoria", resenas: { $sum: 1 }, promedio: { $avg: "$calificacion" } } },
  { $project: { _id: 0, categoria: "$_id", resenas: 1, promedio: { $round: ["$promedio", 2] } } },
  { $sort: { promedio: -1 } }
]));

// 4.2 Embudo: los 5 eventos más vistos y cuántas de esas sesiones terminaron en compra ($unwind de array)
ver("4.2 Eventos más vistos vs. conversión", db.historial_navegacion.aggregate([
  { $unwind: "$eventos_vistos" },
  { $group: { _id: "$eventos_vistos.id_evento", vistas: { $sum: 1 },
              segundos_prom: { $avg: "$eventos_vistos.segundos" },
              compras: { $sum: { $cond: ["$convirtio", 1, 0] } } } },
  { $project: { _id: 0, id_evento: "$_id", vistas: 1, compras: 1, segundos_prom: { $round: ["$segundos_prom", 0] },
                conversion_pct: { $round: [{ $multiply: [{ $divide: ["$compras", "$vistas"] }, 100] }, 1] } } },
  { $sort: { vistas: -1 } }, { $limit: 5 }
]));

// 4.3 Producto: uso por dispositivo (sesiones, duración media, % de conversión)
ver("4.3 Comportamiento por dispositivo", db.historial_navegacion.aggregate([
  { $group: { _id: "$dispositivo", sesiones: { $sum: 1 }, duracion: { $avg: "$duracion_seg" },
              compras: { $sum: { $cond: ["$convirtio", 1, 0] } } } },
  { $project: { _id: 0, dispositivo: "$_id", sesiones: 1, duracion_seg: { $round: ["$duracion", 0] },
                conversion_pct: { $round: [{ $multiply: [{ $divide: ["$compras", "$sesiones"] }, 100] }, 1] } } },
  { $sort: { sesiones: -1 } }
]));

// 4.4 Soporte: tablero en UNA consulta ($facet = varias agregaciones en paralelo)
ver("4.4 Tablero de soporte", db.tickets_soporte.aggregate([
  { $facet: {
      por_estado:    [{ $group: { _id: "$estado", n: { $sum: 1 } } }, { $sort: { n: -1 } }],
      por_categoria: [{ $group: { _id: "$categoria", n: { $sum: 1 } } }, { $sort: { n: -1 } }],
      mensajes_prom: [{ $group: { _id: null, prom: { $avg: { $size: "$mensajes" } } } }, { $project: { _id: 0, prom: { $round: ["$prom", 2] } } }]
  } }
]));

// 4.5 Distribución de calificaciones en rangos ($bucket)
ver("4.5 Reseñas por rango de calificación", db.comentarios_asistentes.aggregate([
  { $bucket: { groupBy: "$calificacion", boundaries: [1, 3, 4, 6], default: "otro",
               output: { resenas: { $sum: 1 } } } },
  { $project: { _id: 0, rango: { $switch: { branches: [
      { case: { $eq: ["$_id", 1] }, then: "malas (1-2)" },
      { case: { $eq: ["$_id", 3] }, then: "regulares (3)" } ], default: "buenas (4-5)" } }, resenas: 1 } }
]));

// 4.6 Marketing: eventos PROGRAMADOS más guardados en favoritos (para campañas)
ver("4.6 Programados más agregados a favoritos", db.favoritos.aggregate([
  { $unwind: "$eventos" },
  { $group: { _id: "$eventos.id_evento", clientes: { $sum: 1 } } },
  { $lookup: { from: "eventos_detalle", localField: "_id", foreignField: "id_evento", as: "ev" } },
  { $unwind: "$ev" },
  { $match: { "ev.estado": "PROGRAMADO" } },
  { $project: { _id: 0, id_evento: "$_id", nombre: "$ev.nombre", clientes: 1 } },
  { $sort: { clientes: -1 } }
]));

// 4.7 Comunicación: tasa de lectura por canal
ver("4.7 Tasa de lectura de notificaciones por canal", db.notificaciones.aggregate([
  { $group: { _id: "$canal", enviadas: { $sum: 1 }, leidas: { $sum: { $cond: ["$leida", 1, 0] } } } },
  { $project: { _id: 0, canal: "$_id", enviadas: 1,
                lectura_pct: { $round: [{ $multiply: [{ $divide: ["$leidas", "$enviadas"] }, 100] }, 1] } } },
  { $sort: { lectura_pct: -1 } }
]));

// 4.8 Tendencia: reseñas y calificación promedio por MES ($dateToString en hora de Lima)
ver("4.8 Reseñas por mes", db.comentarios_asistentes.aggregate([
  { $group: { _id: { $dateToString: { format: "%Y-%m", date: "$fecha", timezone: "America/Lima" } },
              resenas: { $sum: 1 }, promedio: { $avg: "$calificacion" } } },
  { $project: { _id: 0, mes: "$_id", resenas: 1, promedio: { $round: ["$promedio", 2] } } },
  { $sort: { mes: 1 } }
]));

// 4.9 Ficha 360° de un evento para el organizador: reseñas + vistas + favoritos + artistas
//     ($lookup con pipeline = "join" con filtros dentro de otra colección)
ver("4.9 Ficha 360 del evento 12", db.eventos_detalle.aggregate([
  { $match: { id_evento: 12 } },
  { $lookup: { from: "comentarios_asistentes", let: { e: "$id_evento" },
               pipeline: [{ $match: { $expr: { $eq: ["$id_evento", "$$e"] } } },
                          { $group: { _id: null, n: { $sum: 1 }, prom: { $avg: "$calificacion" } } }], as: "resenas" } },
  { $lookup: { from: "historial_navegacion", let: { e: "$id_evento" },
               pipeline: [{ $unwind: "$eventos_vistos" }, { $match: { $expr: { $eq: ["$eventos_vistos.id_evento", "$$e"] } } },
                          { $count: "n" }], as: "vistas" } },
  { $lookup: { from: "favoritos", let: { e: "$id_evento" },
               pipeline: [{ $match: { $expr: { $in: ["$$e", "$eventos.id_evento"] } } }, { $count: "n" }], as: "favs" } },
  { $lookup: { from: "artistas_lineup", localField: "artistas", foreignField: "id_artista", as: "art" } },
  { $project: { _id: 0, nombre: 1, estado: 1, lugar: "$ubicacion.lugar",
                artistas: "$art.nombre",
                resenas: { $ifNull: [{ $first: "$resenas.n" }, 0] },
                calificacion: { $round: [{ $ifNull: [{ $first: "$resenas.prom" }, 0] }, 2] },
                vistas: { $ifNull: [{ $first: "$vistas.n" }, 0] },
                en_favoritos: { $ifNull: [{ $first: "$favs.n" }, 0] } } }
]));
// >>> CAPTURA: 10_consultas_nivel4a.png (4.1 a 4.5) y 10_consultas_nivel4b.png (4.6 a 4.9)
