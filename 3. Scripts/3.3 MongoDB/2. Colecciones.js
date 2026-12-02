// 2. Colecciones.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: 7 colecciones con validación $jsonSchema (guía S11).
//
// ANÁLISIS DE CARGA (de aquí salen el modelo y los índices de "3. Indices.js")
// | # | Colección              | Operación                               | Tipo                 | Tasa estimada  |
// |---|------------------------|-----------------------------------------|----------------------|----------------|
// | 1 | eventos_detalle        | Ver ficha de un evento (por id_evento)  | Lectura puntual      | Muy alta       |
// | 2 | eventos_detalle        | Buscar eventos por etiqueta / distrito  | Lectura filtro       | Alta           |
// | 3 | artistas_lineup        | Line-up de un evento                    | Lectura (array)      | Alta           |
// | 4 | comentarios_asistentes | Reseñas de un evento, más recientes     | Lectura filtro+sort  | Muy alta       |
// | 5 | comentarios_asistentes | Calificación promedio por evento        | Agregación           | Media          |
// | 6 | comentarios_asistentes | Registrar reseña (1 por entrada usada)  | Escritura            | Media          |
// | 7 | historial_navegacion   | Registrar sesión de navegación          | Escritura            | Muy alta       |
// | 8 | historial_navegacion   | Eventos más vistos / embudo de compra   | Agregación           | Baja (reporte) |
// | 9 | notificaciones         | Bandeja de no leídas de un cliente      | Lectura filtro+sort  | Muy alta       |
// |10 | favoritos              | Favoritos de un cliente / agregar uno   | Lectura + $addToSet  | Alta           |
// |11 | tickets_soporte        | Cola de tickets abiertos por prioridad  | Lectura filtro+sort  | Media          |
//
// DECISIONES DE MODELADO
// - Embebido (lo que se lee junto y no crece sin límite): faqs, imagenes, politicas y
//   ubicacion en eventos_detalle; presentaciones en artistas_lineup; eventos en
//   favoritos; mensajes en tickets_soporte; eventos_vistos en historial_navegacion.
// - Referenciado (crece mucho o se consulta solo): comentarios_asistentes y
//   notificaciones van en colección propia con id_evento / id_cliente.
// - Los IDs que vienen de PostgreSQL se guardan como enteros (int).
//
// DÓNDE EJECUTAR: Compass -> pestaña MONGOSH, con "use eventope_nosql" ya hecho.
// Pegar el archivo completo. Si una colección ya existe da error "already exists":
// en ese caso borrarla antes con db.<coleccion>.drop().
// Nota: al pegar VARIAS líneas, Compass las lee como JavaScript, por eso se usa
// db.getSiblingDB(...) en vez de "use" y db.getCollectionNames() en vez de "show".

db = db.getSiblingDB("eventope_nosql")

// 2.1 Ficha extendida del evento (1 documento por evento de PostgreSQL)
db.createCollection("eventos_detalle", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_evento", "nombre", "categoria", "fecha_hora", "estado", "ubicacion", "tags"],
    properties: {
      id_evento:   { bsonType: "int", minimum: 1, description: "evento_cultural.id_evento (PG)" },
      nombre:      { bsonType: "string" },
      categoria:   { enum: ["CONCIERTO", "OBRA DE TEATRO", "FESTIVAL", "DANZA", "STAND-UP", "FERIA CULTURAL"] },
      descripcion: { bsonType: "string" },
      fecha_hora:  { bsonType: "date" },
      estado:      { enum: ["PROGRAMADO", "AGOTADO", "CANCELADO", "FINALIZADO"] },
      imagenes:    { bsonType: "array", items: { bsonType: "string" } },
      tags:        { bsonType: "array", minItems: 1, items: { bsonType: "string" } },
      ubicacion:   { bsonType: "object", required: ["lugar", "distrito"],
                     properties: { lugar: { bsonType: "string" }, distrito: { bsonType: "string" },
                                   coordenadas: { bsonType: "array", items: { bsonType: "double" } } } },
      politicas:   { bsonType: "object",
                     properties: { edad_minima: { bsonType: "int", minimum: 0 },
                                   reingreso:   { bsonType: "bool" },
                                   objetos_prohibidos: { bsonType: "array" } } },
      faqs:        { bsonType: "array",
                     items: { bsonType: "object", required: ["pregunta", "respuesta"],
                              properties: { pregunta: { bsonType: "string" }, respuesta: { bsonType: "string" } } } },
      artistas:    { bsonType: "array", items: { bsonType: "int" }, description: "id_artista de artistas_lineup" }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.2 Artistas y sus presentaciones (embebidas)
db.createCollection("artistas_lineup", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_artista", "nombre", "tipo", "presentaciones"],
    properties: {
      id_artista:     { bsonType: "int", minimum: 1 },
      nombre:         { bsonType: "string" },
      tipo:           { enum: ["BANDA", "SOLISTA", "ELENCO", "COMEDIANTE", "COMPANIA_DANZA", "EXPOSITOR"] },
      genero:         { bsonType: "string" },
      origen:         { bsonType: "string" },
      redes:          { bsonType: "object" },
      presentaciones: { bsonType: "array", minItems: 1,
                        items: { bsonType: "object", required: ["id_evento", "orden", "duracion_min"],
                                 properties: { id_evento:    { bsonType: "int" },
                                               orden:        { bsonType: "int", minimum: 1 },
                                               duracion_min: { bsonType: "int", minimum: 10 } } } }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.3 Reseñas post-evento (solo de entradas USADAS)
db.createCollection("comentarios_asistentes", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_evento", "id_cliente", "id_entrada", "calificacion", "fecha"],
    properties: {
      id_evento:    { bsonType: "int" },
      id_cliente:   { bsonType: "int" },
      id_entrada:   { bsonType: "int", description: "entrada_digital.id_entrada (PG), estado USADA" },
      calificacion: { bsonType: "int", minimum: 1, maximum: 5 },
      comentario:   { bsonType: "string", maxLength: 500 },
      aspectos:     { bsonType: "object",
                      properties: { sonido: { bsonType: "int", minimum: 1, maximum: 5 },
                                    organizacion: { bsonType: "int", minimum: 1, maximum: 5 },
                                    ingreso_qr: { bsonType: "int", minimum: 1, maximum: 5 } } },
      votos_util:   { bsonType: "int", minimum: 0 },
      fecha:        { bsonType: "date" }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.4 Sesiones de navegación en la web/app (clientes o anónimos)
db.createCollection("historial_navegacion", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_sesion", "dispositivo", "inicio", "eventos_vistos"],
    properties: {
      id_sesion:      { bsonType: "string" },
      id_cliente:     { bsonType: ["int", "null"], description: "null = visitante anónimo" },
      dispositivo:    { enum: ["Mobile", "Desktop", "Tablet"] },
      inicio:         { bsonType: "date" },
      duracion_seg:   { bsonType: "int", minimum: 0 },
      eventos_vistos: { bsonType: "array",
                        items: { bsonType: "object", required: ["id_evento", "segundos"],
                                 properties: { id_evento: { bsonType: "int" }, segundos: { bsonType: "int" } } } },
      busquedas:      { bsonType: "array", items: { bsonType: "string" } },
      convirtio:      { bsonType: "bool", description: "terminó en compra" }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.5 Notificaciones enviadas a clientes
db.createCollection("notificaciones", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_cliente", "tipo", "canal", "mensaje", "fecha_envio", "leida"],
    properties: {
      id_cliente:  { bsonType: "int" },
      id_evento:   { bsonType: "int" },
      id_entrada:  { bsonType: "int" },
      tipo:        { enum: ["QR_LISTO", "RECORDATORIO", "REEMBOLSO", "PROMOCION"] },
      canal:       { enum: ["EMAIL", "PUSH", "SMS"] },
      mensaje:     { bsonType: "string" },
      fecha_envio: { bsonType: "date" },
      leida:       { bsonType: "bool" }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.6 Favoritos: 1 documento por cliente con sus eventos embebidos
db.createCollection("favoritos", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_cliente", "eventos"],
    properties: {
      id_cliente: { bsonType: "int" },
      eventos:    { bsonType: "array", maxItems: 50,
                    items: { bsonType: "object", required: ["id_evento", "agregado"],
                             properties: { id_evento: { bsonType: "int" }, agregado: { bsonType: "date" } } } },
      actualizado: { bsonType: "date" }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.7 Tickets de soporte con su conversación embebida
db.createCollection("tickets_soporte", {
  validator: { $jsonSchema: {
    bsonType: "object",
    required: ["id_ticket", "id_cliente", "categoria", "estado", "prioridad", "creado", "mensajes"],
    properties: {
      id_ticket:      { bsonType: "int" },
      id_cliente:     { bsonType: "int" },
      id_transaccion: { bsonType: "int", description: "transaccion_compra.id_transaccion (PG)" },
      categoria:      { enum: ["PAGO", "QR", "REEMBOLSO", "CUENTA", "EVENTO"] },
      estado:         { enum: ["ABIERTO", "EN_PROCESO", "CERRADO"] },
      prioridad:      { enum: ["BAJA", "MEDIA", "ALTA"] },
      creado:         { bsonType: "date" },
      mensajes:       { bsonType: "array", minItems: 1,
                        items: { bsonType: "object", required: ["autor", "texto", "fecha"],
                                 properties: { autor: { enum: ["CLIENTE", "SOPORTE"] },
                                               texto: { bsonType: "string" },
                                               fecha: { bsonType: "date" } } } }
    }
  } },
  validationLevel: "strict",
  validationAction: "error"
})

// 2.8 Verificación
db.getCollectionNames()
// >>> CAPTURA: 02_colecciones.png

db.getCollectionInfos({}, { nameOnly: false }).map(c => ({ coleccion: c.name, validacion: c.options.validationAction }))

// 2.9 Prueba de la validación: calificación 7 está fuera de 1..5 -> debe FALLAR
db.comentarios_asistentes.insertOne({
  id_evento: NumberInt(1), id_cliente: NumberInt(8), id_entrada: NumberInt(1),
  calificacion: NumberInt(7), fecha: new Date()
})
// Esperado: MongoServerError: Document failed validation
// >>> CAPTURA: 02_validacion_rechaza.png
