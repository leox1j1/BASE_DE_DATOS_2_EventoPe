// 1. Base_datos.js | EventoPe | MongoDB 9.0.8 (Community, servicio Windows, puerto 27017)
// Autor: Leo | Propósito: crear la base "eventope_nosql" (contenido flexible de EventoPe).
//
// Rol de MongoDB en EventoPe: datos semiestructurados que cambian de forma
// (detalle de eventos, line-up, reseñas, navegación, notificaciones, favoritos,
// soporte). Se enlaza con PostgreSQL por los MISMOS IDs (id_evento, id_cliente,
// id_entrada, id_transaccion), sin llaves foráneas entre motores.
//
// DÓNDE EJECUTAR: MongoDB Compass -> conexión mongodb://localhost:27017 ->
// pestaña ">_ MONGOSH" (abajo). Pegar los bloques y presionar Enter.
//
// En MongoDB una base NO se crea con un comando: "use" solo cambia el contexto y
// la base aparece cuando se crea su primera colección (script 2. Colecciones.js).

// 1.1 Versión del servidor y del shell
db.version()
version()
// >>> CAPTURA: 01_version.png

// 1.2 Cambiar a la base del proyecto
// (al pegar varias líneas Compass las trata como JavaScript: por eso
//  db.getSiblingDB(...) en vez de "use", y getDBNames() en vez de "show dbs")
db = db.getSiblingDB("eventope_nosql")
db.getName()

// 1.3 Después de ejecutar "2. Colecciones.js", verificar que la base ya existe
db.getMongo().getDBNames()
// >>> CAPTURA: 01_base_datos.png  (debe aparecer eventope_nosql)
