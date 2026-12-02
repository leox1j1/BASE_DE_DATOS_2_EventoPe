// 1_Iniciar_ReplicaSet.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: replicación ASÍNCRONA con un replica set de 3 nodos (rs_eventope).
//
// ARQUITECTURA (los 3 nodos en la misma PC, puertos distintos; en producción, 3 servidores)
// | Nodo | Puerto | Rol            | Configuración                     | Para qué                          |
// |------|--------|----------------|-----------------------------------|-----------------------------------|
// | n1   | 27018  | PRIMARIO       | priority 2                        | recibe TODAS las escrituras       |
// | n2   | 27019  | SECUNDARIO     | priority 1                        | copia casi inmediata; reemplaza al|
// |      |        |                |                                   | primario si cae; lecturas/reportes|
// | n3   | 27020  | SECUNDARIO     | priority 0, hidden,               | copia con 30 s de RETRASO: protege|
// |      |        | retrasado      | secondaryDelaySecs 30             | ante errores humanos (un borrado  |
// |      |        |                |                                   | masivo se puede rescatar de aquí) |
// Cómo replica: el primario anota cada cambio en su oplog (local.oplog.rs); cada secundario
// lo copia y lo aplica DESPUÉS, por su cuenta -> replicación asíncrona (el primario no espera
// a los secundarios, salvo que la escritura pida writeConcern "majority").
// Laboratorio: los nodos solo escuchan en 127.0.0.1 y no tienen autenticación interna;
// en producción se agrega keyFile/x.509 entre nodos. El servicio principal (27017) NO se toca.
//
// ===========================================================================
// PASO 1 (PowerShell): carpetas y arranque de los 3 nodos en segundo plano
// ===========================================================================
//   $mongod = "C:\Program Files\MongoDB\Server\9.0\bin\mongod.exe"
//   foreach ($n in 1..3) { New-Item -ItemType Directory -Force "C:\mongo_rs\n$n" | Out-Null }
//   foreach ($n in 1..3) { $p = 27017 + $n; Start-Process -WindowStyle Hidden -FilePath $mongod -ArgumentList "--replSet rs_eventope --port $p --dbpath C:\mongo_rs\n$n --bind_ip 127.0.0.1 --logpath C:\mongo_rs\n$n.log --wiredTigerCacheSizeGB 0.25" }
//   Get-Process mongod | Select-Object Id, StartTime
// (deben verse 4 procesos mongod: el servicio 27017 + los 3 nodos)
// >>> CAPTURA: 09_nodos_iniciados.png
//
// ===========================================================================
// PASO 2 (PowerShell): ejecutar ESTE archivo contra el nodo 1
//   mongosh --port 27018 --file "Replicacion/Scripts/1_Iniciar_ReplicaSet.js"
// ===========================================================================

const conf = {
  _id: "rs_eventope",
  members: [
    { _id: 0, host: "localhost:27018", priority: 2 },
    { _id: 1, host: "localhost:27019", priority: 1 },
    { _id: 2, host: "localhost:27020", priority: 0, hidden: true, secondaryDelaySecs: 30 }
  ]
};

// Si sale "Invalid UTF-8 string in BSON document": algún nodo NO está encendido (Windows
// responde "conexión denegada" en español y mongosh no puede mostrar las tildes).
// Revisar el PASO 1 con Get-Process mongod.
try { printjson(rs.initiate(conf)); }
catch (e) { print("rs.initiate: " + e.message + " (si dice 'already initialized', ya estaba creado)"); }

// Esperar a que se elija el primario
let espera = 0;
while (!db.hello().isWritablePrimary && espera < 60) { sleep(1000); espera++; }
print("\nPrimario elegido en " + espera + " s: " + db.hello().primary);

// Estado de los miembros
print("\n=== Miembros del replica set ===");
rs.status().members.forEach((m) =>
  print(m.name.padEnd(18) + m.stateStr.padEnd(12) + "salud=" + m.health));
print("\n=== Configuración (prioridad / oculto / retraso) ===");
rs.conf().members.forEach((m) =>
  print(m.host.padEnd(18) + "priority=" + m.priority + "  hidden=" + m.hidden + "  secondaryDelaySecs=" + m.secondaryDelaySecs));
// >>> CAPTURA: 09_rs_status.png

// ===========================================================================
// PASO 3 (PowerShell): cargar los datos de EventoPe en el replica set reutilizando el
// respaldo del script 7 (se escribe SOLO en el primario; los secundarios copian solos)
//   mongorestore --host "rs_eventope/localhost:27018,localhost:27019" --gzip --archive="C:\backups\mongo\eventope_nosql_20261201.archive.gz" --nsInclude="eventope_nosql.*"
// >>> CAPTURA: 09_restore_en_primario.png
// Luego seguir con 2_Pruebas_Replicacion.js
// ===========================================================================
