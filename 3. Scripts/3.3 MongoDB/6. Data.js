// 6. Data.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: poblar las 7 colecciones con datos COHERENTES con PostgreSQL.
//
// Igual que en Oracle, se usan las MISMAS fórmulas de "3.1 Postgresql/6. Data.sql":
//   evento e: categoría ((e-1)%6)+1, lugar ((e-1)%8)+1, fecha 2026-02-01 20:00 + 8e días,
//             CANCELADO si e%13=0, FINALIZADO si fecha < 2026-11-29, si no PROGRAMADO
//   transacción t: cliente (t*7)%500+1, evento ((t-1)%40)+1, ANULADA si t%25=0,
//             fecha = día del evento 08:00 − (1 + (t*37) % min(60, 27+8e)) días + ((t*13)%600) min
//             (siempre ANTES de su evento; corregido 03/12/2026)
//   entrada j (1..800): transacción j (j<=600) o j-600; ANULADA si su transacción lo es;
//             USADA si el evento está FINALIZADO y j%5<>0; si no VALIDA
// Reglas de negocio que se respetan:
//   - Solo hay reseña de entradas USADAS (el cliente realmente asistió).
//   - Cada notificación corresponde a una entrada real (QR listo / recordatorio / reembolso).
//   - Cada ticket de soporte apunta a una transacción real y a SU cliente.
// Las fechas se guardan en UTC (hora de Lima + 5 h), como hace MongoDB con ISODate.
//
// DÓNDE EJECUTAR (PowerShell, desde la carpeta "3.3 MongoDB"):
//   mongosh "mongodb://localhost:27017/eventope_nosql" --file "6. Data.js"
// Se puede ejecutar varias veces: primero vacía cada colección.
// Volúmenes esperados: eventos_detalle 40, artistas_lineup 50, comentarios_asistentes 560,
//   historial_navegacion 1000, notificaciones 800, favoritos 500, tickets_soporte 150.

db = db.getSiblingDB("eventope_nosql");

// ---------------------------------------------------------------------------
// Utilidades
// ---------------------------------------------------------------------------
const I = (x) => NumberInt(x);
const DIA = 24 * 3600 * 1000, MIN = 60 * 1000, LIMA = 5 * 3600 * 1000;
const lima = (y, m, d, h = 0, mi = 0) => new Date(Date.UTC(y, m - 1, d, h, mi) + LIMA);
const masDias = (f, n) => new Date(f.getTime() + n * DIA);
const masMin  = (f, n) => new Date(f.getTime() + n * MIN);
const tope = (x) => Math.max(1, Math.min(5, x));

// ---------------------------------------------------------------------------
// Datos maestros calculados con las fórmulas de PostgreSQL
// ---------------------------------------------------------------------------
const CATS   = ["CONCIERTO", "OBRA DE TEATRO", "FESTIVAL", "DANZA", "STAND-UP", "FERIA CULTURAL"];
const INITC  = ["Concierto", "Obra De Teatro", "Festival", "Danza", "Stand-Up", "Feria Cultural"];
const LUGARES = [
  { lugar: "Estadio Nacional",         distrito: "Cercado de Lima",  coord: [-77.0336, -12.0670] },
  { lugar: "Teatro Municipal de Lima", distrito: "Cercado de Lima",  coord: [-77.0365, -12.0510] },
  { lugar: "Gran Teatro Nacional",     distrito: "San Borja",        coord: [-76.9960, -12.0880] },
  { lugar: "Arena Perú",               distrito: "Santiago de Surco", coord: [-76.9790, -12.1350] },
  { lugar: "Parque de la Exposición",  distrito: "Cercado de Lima",  coord: [-77.0360, -12.0620] },
  { lugar: "Teatro Segura",            distrito: "Cercado de Lima",  coord: [-77.0300, -12.0480] },
  { lugar: "Anfiteatro Costa Verde",   distrito: "San Miguel",       coord: [-77.0900, -12.0850] },
  { lugar: "Centro de Convenciones",   distrito: "San Borja",        coord: [-76.9950, -12.0860] }
];

const eventos = {};
for (let e = 1; e <= 40; e++) {
  const naive = Date.UTC(2026, 1, 1 + 8 * e, 20, 0);            // hora local de Lima
  const estado = e % 13 === 0 ? "CANCELADO"
               : naive < Date.UTC(2026, 10, 29) ? "FINALIZADO" : "PROGRAMADO";
  const ci = (e - 1) % 6;
  eventos[e] = { e, ci, cat: CATS[ci], nombre: INITC[ci] + " Edición " + e,
                 sede: LUGARES[(e - 1) % 8], fecha: new Date(naive + LIMA), estado };
}

const trans = (t) => ({
  t, cliente: (t * 7) % 500 + 1, ev: ((t - 1) % 40) + 1, anulada: t % 25 === 0,
  // compra 1 a 60 días ANTES de su evento (nunca antes del 05/01/2026), de 08:00 a 18:00 (corregido 03/12/2026)
  fecha: masMin(masDias(lima(2026, 2, 1, 8, 0),
                        8 * (((t - 1) % 40) + 1) - (1 + (t * 37) % Math.min(60, 27 + 8 * (((t - 1) % 40) + 1)))),
                (t * 13) % 600)
});

const entradas = [];
for (let j = 1; j <= 800; j++) {
  const tr = trans(j <= 600 ? j : j - 600);
  const ev = eventos[tr.ev];
  const estado = tr.anulada ? "ANULADA"
               : (ev.estado === "FINALIZADO" && j % 5 !== 0) ? "USADA" : "VALIDA";
  entradas.push({ j, tr, ev, estado });
}

// ---------------------------------------------------------------------------
// 6.1 artistas_lineup (10 artistas posibles por categoría; se guardan los que actúan)
// ---------------------------------------------------------------------------
const NOMBRES = [
  ["Banda Kuntur", "Wayra Sonqo", "Los Faroles del Rímac", "Inti Eléctrico", "Mar de Fondo",
   "Ruta Siete", "Selva Sónica", "Nevado Norte", "Puerto Alegre", "Cholo Groove"],
  ["Elenco Telón Abierto", "Elenco La Quinta Pared", "Elenco Retablo", "Elenco Candilejas", "Elenco Barranco Escena",
   "Elenco Viento Sur", "Elenco La Caja Negra", "Elenco Tablas Limeñas", "Elenco Máscara", "Elenco Proscenio"],
  ["Sonido Amazónico", "Cumbia Satélite", "Los Huaynos Modernos", "Festejo Total", "Electro Andes",
   "Rock de la Costa", "Salsa del Callao", "Fusión Q'ero", "Bosque Acústico", "Cajón Rebelde"],
  ["Compañía Marinera Viva", "Compañía Danzantes de Tijeras", "Compañía Ballet Andino", "Compañía Saya Negra", "Compañía Contemporánea Lima",
   "Compañía Huaconada", "Compañía Festejo y Landó", "Compañía Selva en Movimiento", "Compañía Diablada Puneña", "Compañía Pasos Urbanos"],
  ["Toño Risas", "La Flaca Ocurrente", "Pepe Improvisa", "Chalo Monólogos", "Meche Stand-Up",
   "El Profe Bromista", "Kike Sin Filtro", "Rocío Chistes", "Beto del Barrio", "Nina Sarcasmo"],
  ["Colectivo Artesanal Cusco", "Colectivo Retablos Ayacucho", "Colectivo Cerámica Chulucanas", "Colectivo Textil Puno", "Colectivo Mates Burilados",
   "Colectivo Plata Catacaos", "Colectivo Pintura Sarhua", "Colectivo Tallado Huancayo", "Colectivo Joyería Shipibo", "Colectivo Arte Lambayeque"]
];
const TIPO   = ["SOLISTA", "ELENCO", "BANDA", "COMPANIA_DANZA", "COMEDIANTE", "EXPOSITOR"];
const GENERO = ["Rock / Pop peruano", "Teatro", "Fusión / Cumbia", "Danza folclórica", "Comedia", "Arte popular"];
const POR_EVENTO = [2, 1, 3, 1, 2, 2];          // artistas por evento según categoría
const DURACION   = [60, 90, 45, 50, 40, 240];   // minutos por presentación

const presentaciones = {};                       // id_artista -> [presentaciones]
const artistasEvento = {};                       // id_evento  -> [id_artista]
for (let e = 1; e <= 40; e++) {
  const ev = eventos[e];
  artistasEvento[e] = [];
  for (let k = 0; k < POR_EVENTO[ev.ci]; k++) {
    const id = ev.ci * 10 + ((e + k * 3) % 10) + 1;
    if (artistasEvento[e].includes(id)) continue;
    artistasEvento[e].push(id);
    (presentaciones[id] = presentaciones[id] || []).push(
      { id_evento: I(e), orden: I(artistasEvento[e].length), duracion_min: I(DURACION[ev.ci]) });
  }
}
const artistas = Object.keys(presentaciones).map(Number).sort((a, b) => a - b).map((id) => {
  const ci = Math.floor((id - 1) / 10), i = (id - 1) % 10;
  const slug = NOMBRES[ci][i].toLowerCase().normalize("NFD").replace(/[^a-z0-9]/g, "");
  return {
    id_artista: I(id), nombre: NOMBRES[ci][i],
    tipo: ci === 0 && i % 2 === 0 ? "BANDA" : TIPO[ci],
    genero: GENERO[ci], origen: ["Lima", "Cusco", "Arequipa", "Trujillo", "Piura", "Puno"][i % 6],
    redes: i % 3 === 0 ? { instagram: "@" + slug } : { instagram: "@" + slug, tiktok: "@" + slug + ".pe" },
    presentaciones: presentaciones[id]
  };
});
db.artistas_lineup.deleteMany({});
db.artistas_lineup.insertMany(artistas);

// ---------------------------------------------------------------------------
// 6.2 eventos_detalle (40)
// ---------------------------------------------------------------------------
const TAGS = [["musica", "en vivo"], ["teatro", "drama"], ["festival", "aire libre", "musica"],
              ["danza", "tradicion"], ["comedia", "mayores de edad"], ["arte", "familia", "artesania"]];
const EDAD = [14, 0, 14, 0, 18, 0];
db.eventos_detalle.deleteMany({});
db.eventos_detalle.insertMany(Object.values(eventos).map((ev) => ({
  id_evento: I(ev.e), nombre: ev.nombre, categoria: ev.cat,
  descripcion: ev.nombre + " en " + ev.sede.lugar + ". Entradas digitales con QR dinámico anti-reventa.",
  fecha_hora: ev.fecha, estado: ev.estado,
  imagenes: ["https://cdn.eventope.pe/eventos/" + ev.e + "/portada.jpg",
             "https://cdn.eventope.pe/eventos/" + ev.e + "/galeria1.jpg"],
  tags: TAGS[ev.ci].concat([ev.sede.distrito.toLowerCase()]),
  ubicacion: { lugar: ev.sede.lugar, distrito: ev.sede.distrito, coordenadas: ev.sede.coord },
  politicas: { edad_minima: I(EDAD[ev.ci]), reingreso: ev.ci === 5,
               objetos_prohibidos: ["camaras profesionales", "bebidas", "objetos punzocortantes"] },
  faqs: [
    { pregunta: "¿Puedo mostrar una captura del QR?", respuesta: "No. El QR rota cada 30 segundos; muestre la app en vivo." },
    { pregunta: "¿Hasta qué hora se puede ingresar?", respuesta: "Hasta 60 minutos después del inicio." }
  ].concat(EDAD[ev.ci] > 0 ? [{ pregunta: "¿Hay restricción de edad?", respuesta: "Mayores de " + EDAD[ev.ci] + " años con DNI." }] : []),
  artistas: artistasEvento[ev.e].map(I)
})));

// ---------------------------------------------------------------------------
// 6.3 comentarios_asistentes: 1 reseña por entrada USADA
// ---------------------------------------------------------------------------
const TEXTOS = {
  1: "Muy mala experiencia, el ingreso fue un caos.",
  2: "Regular, el sonido falló varias veces.",
  3: "Estuvo bien, aunque la cola para entrar fue larga.",
  4: "Muy buen evento, el QR funcionó rapidísimo en la puerta.",
  5: "¡Excelente! Volvería sin dudarlo, todo muy bien organizado."
};
db.comentarios_asistentes.deleteMany({});
db.comentarios_asistentes.insertMany(entradas.filter((x) => x.estado === "USADA").map((x) => {
  // base por evento (2, 3 o 4) + variación -2..+2 por entrada -> promedios distintos por evento
  const c = tope(2 + (x.ev.e % 3) + ((x.j * 7 + Math.floor(x.j / 5)) % 5) - 2);
  return {
    id_evento: I(x.ev.e), id_cliente: I(x.tr.cliente), id_entrada: I(x.j),
    calificacion: I(c), comentario: TEXTOS[c],
    aspectos: { sonido: I(tope(c + (x.j % 3) - 1)), organizacion: I(tope(c + ((x.j >> 1) % 3) - 1)),
                ingreso_qr: I(tope(c + 1 - (x.j % 2))) },
    votos_util: I((x.j * 13) % 25),
    fecha: masMin(masDias(x.ev.fecha, 1 + (x.j % 3)), x.j % 600)
  };
}));

// ---------------------------------------------------------------------------
// 6.4 historial_navegacion (1000 sesiones; 1 de cada 4 es anónima)
// ---------------------------------------------------------------------------
const BUSQ = ["rock", "teatro lima", "festival verano", "stand up", "danza", "entradas baratas",
              "cumbia", "feria artesanal", "concierto estadio"];
db.historial_navegacion.deleteMany({});
db.historial_navegacion.insertMany(Array.from({ length: 1000 }, (_, i) => {
  const s = i + 1;
  const cliente = s % 4 === 0 ? null : I(((s * 11) % 500) + 1);
  const vistos = [];
  for (let k = 0; k <= s % 4; k++) {
    const ev = ((s * 3 + k * 7) % 40) + 1;
    if (!vistos.some((v) => v.id_evento == ev)) vistos.push({ id_evento: I(ev), segundos: I(20 + (s * (k + 1) * 13) % 300) });
  }
  return {
    id_sesion: "S" + String(s).padStart(6, "0"), id_cliente: cliente,
    dispositivo: ["Mobile", "Mobile", "Desktop", "Tablet"][s % 4],
    inicio: masMin(masDias(lima(2026, 1, 1, 0, 0), (s * 7) % 330), (s * 37) % 1440),
    duracion_seg: I(vistos.reduce((a, v) => a + v.segundos, 0) + 30),
    eventos_vistos: vistos,
    busquedas: s % 3 === 0 ? [] : [BUSQ[s % 9]].concat(s % 2 === 0 ? [BUSQ[(s * 5) % 9]] : []),
    convirtio: cliente !== null && s % 5 === 0
  };
}));

// ---------------------------------------------------------------------------
// 6.5 notificaciones: 1 por entrada (800)
// ---------------------------------------------------------------------------
db.notificaciones.deleteMany({});
db.notificaciones.insertMany(entradas.map((x) => {
  const tipo = (x.estado === "ANULADA" || x.ev.estado === "CANCELADO") ? "REEMBOLSO"
             : x.ev.estado === "PROGRAMADO" ? "RECORDATORIO" : "QR_LISTO";
  const msg = { REEMBOLSO: "Tu compra de " + x.ev.nombre + " será reembolsada.",
                RECORDATORIO: "Recuerda: " + x.ev.nombre + " es el " + x.ev.fecha.toISOString().slice(0, 10) + ".",
                QR_LISTO: "Tu entrada para " + x.ev.nombre + " está lista. El QR se activa el día del evento." }[tipo];
  return { id_cliente: I(x.tr.cliente), id_evento: I(x.ev.e), id_entrada: I(x.j), tipo,
           canal: ["EMAIL", "PUSH", "SMS"][x.j % 3], mensaje: msg,
           fecha_envio: masMin(x.tr.fecha, 5), leida: x.j % 4 !== 0 };
}));

// ---------------------------------------------------------------------------
// 6.6 favoritos: 1 documento por cliente (500), de 0 a 5 eventos
// ---------------------------------------------------------------------------
db.favoritos.deleteMany({});
db.favoritos.insertMany(Array.from({ length: 500 }, (_, i) => {
  const c = i + 1, evs = [];
  for (let k = 0; k < c % 6; k++) {
    const ev = ((c * 7 + k * 11) % 40) + 1;
    if (!evs.some((x) => x.id_evento == ev)) evs.push({ id_evento: I(ev), agregado: masDias(lima(2026, 1, 1, 12), (c * 3 + k * 17) % 300) });
  }
  const fechas = evs.map((x) => x.agregado.getTime());
  return { id_cliente: I(c), eventos: evs,
           actualizado: fechas.length ? new Date(Math.max(...fechas)) : lima(2026, 1, 1, 12) };
}));

// ---------------------------------------------------------------------------
// 6.7 tickets_soporte (150), cada uno ligado a una transacción real y su cliente
// ---------------------------------------------------------------------------
const CAT_T = ["PAGO", "QR", "REEMBOLSO", "CUENTA", "EVENTO"];
const PRIMER = { PAGO: "Me cobraron pero no veo mi entrada.", QR: "El QR no carga en mi celular.",
                 REEMBOLSO: "¿Cuándo llega mi reembolso?", CUENTA: "No puedo cambiar mi correo.",
                 EVENTO: "¿El evento cambió de horario?" };
db.tickets_soporte.deleteMany({});
db.tickets_soporte.insertMany(Array.from({ length: 150 }, (_, i) => {
  const k = i + 1, tr = trans(((k * 17) % 600) + 1), cat = CAT_T[k % 5];
  const estado = ["ABIERTO", "CERRADO", "EN_PROCESO"][k % 3];
  const creado = masDias(tr.fecha, k % 10);
  const mensajes = [{ autor: "CLIENTE", texto: PRIMER[cat], fecha: creado }];
  if (estado !== "ABIERTO") mensajes.push({ autor: "SOPORTE", texto: "Hola, ya revisamos tu caso #" + k + ".", fecha: masMin(creado, 120) });
  if (estado === "CERRADO") mensajes.push({ autor: "CLIENTE", texto: "Gracias, solucionado.", fecha: masDias(creado, 1) });
  const doc = { id_ticket: I(k), id_cliente: I(tr.cliente), categoria: cat, estado,
                prioridad: (cat === "PAGO" || cat === "REEMBOLSO") ? "ALTA" : cat === "QR" ? "MEDIA" : "BAJA",
                creado, mensajes };
  if (cat === "PAGO" || cat === "QR" || cat === "REEMBOLSO") doc.id_transaccion = I(tr.t);
  return doc;
}));

// ---------------------------------------------------------------------------
// 6.8 Verificación
// ---------------------------------------------------------------------------
print("=== Documentos por colección ===");
["eventos_detalle", "artistas_lineup", "comentarios_asistentes", "historial_navegacion",
 "notificaciones", "favoritos", "tickets_soporte"].forEach((c) =>
  print(c.padEnd(24) + db.getCollection(c).countDocuments()));
// >>> CAPTURA: 03_data_conteos.png  (la salida de la consola de PowerShell)

// En Compass/mongosh, ejemplo de un documento de cada tipo embebido:
//   db.eventos_detalle.findOne({ id_evento: 1 })
//   db.tickets_soporte.findOne({ estado: "CERRADO" })
// >>> CAPTURA: 03_data_documento.png
//
// Coherencia con PostgreSQL: el número de reseñas debe ser IGUAL al de entradas USADAS.
//   Mongo:  db.comentarios_asistentes.countDocuments()
//   PG:     SELECT COUNT(*) FROM eventope.entrada_digital WHERE estado = 'USADA';
// >>> CAPTURA: 03_coherencia_mongo.png y 03_coherencia_pg.png
