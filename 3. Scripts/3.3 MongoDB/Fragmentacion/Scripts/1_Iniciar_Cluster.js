// 1_Iniciar_Cluster.js | EventoPe | MongoDB 9.0.8
// Autor: Williams | Propósito: FRAGMENTACIÓN HORIZONTAL con sharding. Se levanta un clúster
// fragmentado (sharded cluster) en la misma PC, en puertos distintos.
//
// ARQUITECTURA (en producción cada pieza va en su propio servidor y cada shard es un
// replica set de 3 nodos como el de Replicacion/; aquí 1 nodo por pieza para no agotar la RAM)
// | Pieza          | Puerto | Replica set   | Para qué                                          |
// |----------------|--------|---------------|---------------------------------------------------|
// | config server  | 27030  | cfg_eventope  | guarda el "mapa": qué rango de datos (chunk) vive |
// |                |        |               | en qué shard                                      |
// | shard 1        | 27031  | sh1_eventope  | guarda una parte de los documentos                |
// | shard 2        | 27032  | sh2_eventope  | guarda la otra parte                              |
// | mongos         | 27040  | (router)      | la aplicación se conecta SOLO aquí; mira el mapa  |
// |                |        |               | y envía cada consulta al shard que corresponde    |
//
// ANTES: apagar el replica set de Replicacion/ (comando al final de Replicacion/Scripts/3_Failover.js)
// y cerrar Oracle, para liberar RAM. El servicio principal (27017) NO se toca.
// Entorno de pruebas sin autenticación interna (en producción: keyFile/x.509 entre nodos).
//
// ===========================================================================
// PASO 1 (PowerShell, carpeta "3.3 MongoDB"): carpetas y arranque de los 3 mongod
// ===========================================================================
//   $mongod = "C:\Program Files\MongoDB\Server\9.0\bin\mongod.exe"
//   foreach ($d in "cfg","s1","s2") { New-Item -ItemType Directory -Force "C:\mongo_sh\$d" | Out-Null }
//   Start-Process -WindowStyle Hidden -FilePath $mongod -ArgumentList "--configsvr --replSet cfg_eventope --port 27030 --dbpath C:\mongo_sh\cfg --bind_ip 127.0.0.1 --logpath C:\mongo_sh\cfg.log --wiredTigerCacheSizeGB 0.25"
//   Start-Process -WindowStyle Hidden -FilePath $mongod -ArgumentList "--shardsvr --replSet sh1_eventope --port 27031 --dbpath C:\mongo_sh\s1 --bind_ip 127.0.0.1 --logpath C:\mongo_sh\s1.log --wiredTigerCacheSizeGB 0.25"
//   Start-Process -WindowStyle Hidden -FilePath $mongod -ArgumentList "--shardsvr --replSet sh2_eventope --port 27032 --dbpath C:\mongo_sh\s2 --bind_ip 127.0.0.1 --logpath C:\mongo_sh\s2.log --wiredTigerCacheSizeGB 0.25"
//   Get-Process mongod | Select-Object Id, StartTime
// (deben verse 4 procesos mongod: el servicio 27017 + config + 2 shards)
//
// ===========================================================================
// PASO 2 (PowerShell): ejecutar ESTE archivo (inicia los 3 replica sets)
//   mongosh --port 27030 --file "Fragmentacion/Scripts/1_Iniciar_Cluster.js"
// ===========================================================================

const nodo = (p) => new Mongo("mongodb://localhost:" + p + "/?directConnection=true").getDB("admin");
const piezas = [
  { p: 27030, conf: { _id: "cfg_eventope", configsvr: true, members: [{ _id: 0, host: "localhost:27030" }] } },
  { p: 27031, conf: { _id: "sh1_eventope", members: [{ _id: 0, host: "localhost:27031" }] } },
  { p: 27032, conf: { _id: "sh2_eventope", members: [{ _id: 0, host: "localhost:27032" }] } }
];

// Si sale "Invalid UTF-8 string in BSON document": algún nodo NO está encendido (revisar PASO 1).
piezas.forEach((x) => {
  const r = nodo(x.p).runCommand({ replSetInitiate: x.conf });
  print(x.conf._id.padEnd(14) + (r.ok ? "iniciado" : (r.codeName === "AlreadyInitialized" ? "ya estaba iniciado" : r.errmsg)));
});

// Esperar a que cada replica set tenga primario
piezas.forEach((x) => {
  let s = 0;
  while (!nodo(x.p).hello().isWritablePrimary && s < 60) { sleep(1000); s++; }
});

print("\n=== Piezas del clúster ===");
piezas.forEach((x) => {
  const h = nodo(x.p).hello();
  print(("localhost:" + x.p).padEnd(18) + h.setName.padEnd(14) +
        (x.conf.configsvr ? "CONFIG SERVER" : "SHARD").padEnd(15) + (h.isWritablePrimary ? "PRIMARY" : "-"));
});
// en: 07_piezas_cluster.png

// ===========================================================================
// PASO 3 (PowerShell): arrancar el router mongos (necesita el config server ya iniciado)
//   Start-Process -WindowStyle Hidden -FilePath "C:\Program Files\MongoDB\Server\9.0\bin\mongos.exe" -ArgumentList "--configdb cfg_eventope/localhost:27030 --port 27040 --bind_ip 127.0.0.1 --logpath C:\mongo_sh\mongos.log"
//   Get-Process mongod, mongos | Select-Object ProcessName, Id, StartTime
// (si Windows muestra un aviso del firewall para mongos.exe: "Redes privadas")
// Luego seguir con 2_Fragmentar_Colecciones.js
// ===========================================================================
