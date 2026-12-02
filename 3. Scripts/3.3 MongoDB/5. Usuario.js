// 5. Usuario.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: roles personalizados y usuarios con MÍNIMO PRIVILEGIO,
// y activación de la autenticación (antes MongoDB aceptaba conexiones sin clave).
//
// ORDEN (como pidió el docente: primero roles, luego usuarios, luego activar y probar)
//   PARTE A  crear administrador + roles + usuarios   (este archivo, sin autenticación aún)
//   PARTE B  activar authorization en mongod.cfg y reiniciar el servicio (PowerShell admin)
//   PARTE C  pruebas de permitido / denegado con cada usuario
//
// | Usuario          | Base de auth   | Rol                       | Puede                                   |
// |------------------|----------------|---------------------------|-----------------------------------------|
// | u_admin_mongo    | admin          | userAdminAnyDatabase,     | administrar usuarios, índices y datos   |
// |                  |                | readWriteAnyDatabase,     |                                         |
// |                  |                | dbAdminAnyDatabase,       |                                         |
// |                  |                | clusterMonitor            |                                         |
// | u_app_mongo      | eventope_nosql | rol_app_web               | lo que hace la web/app: leer catálogo,  |
// |                  |                |                           | registrar reseñas, navegación, favoritos|
// | u_analista_mongo | eventope_nosql | rol_analista              | SOLO lectura de datos de negocio        |
// |                  |                |                           | (sin notificaciones ni tickets)         |
// | u_soporte_mongo  | eventope_nosql | rol_soporte               | atender tickets (leer y actualizar)     |
// | u_backup_mongo   | admin          | backup, restore           | mongodump / mongorestore                |
// Ningún rol de aplicación puede BORRAR documentos (no tienen la acción "remove").
// Nombres distintos a los de PostgreSQL y Oracle (sufijo _mongo).
//
// Las contraseñas NO están en el archivo: passwordPrompt() las pide al ejecutar.
//
// PARTE A — DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"):
//   mongosh "mongodb://localhost:27017/admin" --file "5. Usuario.js"
// Pedirá 5 contraseñas, una por usuario (anotarlas: se usan en las pruebas).

// ===========================================================================
// A.1 Administrador (en la base admin)
// ===========================================================================
const admin = db.getSiblingDB("admin");
print("Contraseña para u_admin_mongo:");
admin.createUser({
  user: "u_admin_mongo", pwd: passwordPrompt(),
  roles: ["userAdminAnyDatabase", "readWriteAnyDatabase", "dbAdminAnyDatabase", "clusterMonitor"]
});

// ===========================================================================
// A.2 Roles personalizados (en eventope_nosql)
// ===========================================================================
const app = db.getSiblingDB("eventope_nosql");
const R = (coleccion, acciones) => ({ resource: { db: "eventope_nosql", collection: coleccion }, actions: acciones });

app.createRole({
  role: "rol_app_web",
  privileges: [
    R("eventos_detalle", ["find"]),
    R("artistas_lineup", ["find"]),
    R("v_calificacion_evento", ["find"]),
    R("comentarios_asistentes", ["find", "insert"]),
    R("historial_navegacion", ["insert"]),
    R("favoritos", ["find", "update"]),
    R("notificaciones", ["find", "update"]),
    R("tickets_soporte", ["find", "insert"])
  ],
  roles: []
});

app.createRole({
  role: "rol_analista",
  privileges: [
    R("eventos_detalle", ["find"]),
    R("artistas_lineup", ["find"]),
    R("comentarios_asistentes", ["find"]),
    R("historial_navegacion", ["find"]),
    R("favoritos", ["find"]),
    R("v_calificacion_evento", ["find"])
  ],
  roles: []
});

app.createRole({
  role: "rol_soporte",
  privileges: [
    R("tickets_soporte", ["find", "update"]),
    R("notificaciones", ["find"])
  ],
  roles: []
});

// ===========================================================================
// A.3 Usuarios (cada uno con UN rol)
// ===========================================================================
print("Contraseña para u_app_mongo:");
app.createUser({ user: "u_app_mongo",      pwd: passwordPrompt(), roles: ["rol_app_web"] });
print("Contraseña para u_analista_mongo:");
app.createUser({ user: "u_analista_mongo", pwd: passwordPrompt(), roles: ["rol_analista"] });
print("Contraseña para u_soporte_mongo:");
app.createUser({ user: "u_soporte_mongo",  pwd: passwordPrompt(), roles: ["rol_soporte"] });
print("Contraseña para u_backup_mongo:");
admin.createUser({ user: "u_backup_mongo", pwd: passwordPrompt(), roles: ["backup", "restore"] });

// ===========================================================================
// A.4 Verificación
// ===========================================================================
print("\n=== Roles personalizados ===");
const roles = app.getRoles({ showPrivileges: true });
(Array.isArray(roles) ? roles : roles.roles).forEach((r) =>
  print(r.role.padEnd(14) + r.privileges.map((p) => p.resource.collection + ":" + p.actions.join("/")).join("  ")));
print("\n=== Usuarios ===");
admin.getUsers().users.concat(app.getUsers().users).forEach((u) =>
  print(u.user.padEnd(18) + u.db.padEnd(16) + u.roles.map((r) => r.role).join(", ")));
// >>> CAPTURA: 06_usuarios_roles.png

// ===========================================================================
// PARTE B — Activar la autenticación (PowerShell COMO ADMINISTRADOR)
// ===========================================================================
//   $cfg = "C:\Program Files\MongoDB\Server\9.0\bin\mongod.cfg"
//   Copy-Item $cfg "$cfg.bak"
//   (Get-Content $cfg) -replace '^#security:', "security:`n  authorization: enabled" | Set-Content $cfg
//   Select-String -Path $cfg -Pattern "security|authorization"
//   Restart-Service MongoDB
// >>> CAPTURA: 06_auth_activada.png  (se ven "security:" y "authorization: enabled")
//
// Desde ahora conectar SIEMPRE con usuario. Compass:
//   mongodb://u_admin_mongo@localhost:27017/?authSource=admin   (pide la clave)

// ===========================================================================
// PARTE C — Pruebas (PowerShell normal). -p sin valor = pide la contraseña.
// Los mensajes de error SON el resultado esperado.
// ===========================================================================
// C.1 Sin usuario: ya no se puede leer nada
//   mongosh "mongodb://localhost:27017/eventope_nosql" --quiet --eval "db.comentarios_asistentes.countDocuments()"
//   Esperado: MongoServerError: Command aggregate requires authentication
// >>> CAPTURA: 06_sin_auth_denegado.png
//
// C.2 Analista: lee y agrega, pero no puede escribir
//   mongosh "mongodb://localhost:27017/eventope_nosql" -u u_analista_mongo -p --quiet --eval "printjson(db.v_calificacion_evento.find().limit(2).toArray()); db.comentarios_asistentes.insertOne({x:1})"
//   Esperado: 2 documentos de la vista y luego "not authorized ... to execute command { insert"
// >>> CAPTURA: 06_analista.png
//
// C.3 App web: registra navegación, pero no puede borrar reseñas
//   mongosh "mongodb://localhost:27017/eventope_nosql" -u u_app_mongo -p --quiet --eval "printjson(db.historial_navegacion.insertOne({id_sesion:'PRUEBA-APP',id_cliente:NumberInt(1),dispositivo:'Mobile',inicio:new Date(),eventos_vistos:[]})); db.comentarios_asistentes.deleteOne({id_entrada:1})"
//   Esperado: acknowledged: true y luego "not authorized ... to execute command { delete"
// >>> CAPTURA: 06_app.png
//
// C.4 Soporte: cierra un ticket, pero no ve la navegación de los clientes
//   mongosh "mongodb://localhost:27017/eventope_nosql" -u u_soporte_mongo -p --quiet --eval "printjson(db.tickets_soporte.updateOne({id_ticket:3},{`$set:{estado:'CERRADO'}})); db.historial_navegacion.findOne()"
//   Esperado: modifiedCount 0 o 1 y luego "not authorized ... to execute command { find"
// >>> CAPTURA: 06_soporte.png
//
// C.5 Limpieza del documento de prueba (como administrador)
//   mongosh "mongodb://localhost:27017/eventope_nosql" -u u_admin_mongo -p --authenticationDatabase admin --quiet --eval "db.historial_navegacion.deleteOne({id_sesion:'PRUEBA-APP'})"
