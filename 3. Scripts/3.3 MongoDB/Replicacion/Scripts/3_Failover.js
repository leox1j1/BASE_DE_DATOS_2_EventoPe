// 3_Failover.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: alta disponibilidad. Se APAGA el primario (simula que se cae el
// servidor) y el replica set elige solo un nuevo primario; luego el nodo caído vuelve
// como secundario y se pone al día.
//
// Por qué gana n2: n3 tiene priority 0 (nunca puede ser primario) y quedan 2 de 3 votos
// (n2 + n3) = mayoría -> hay elección. Con 2 nodos caídos no habría mayoría y el sistema
// quedaría solo de lectura (así se evitan dos primarios a la vez, "split brain").
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"):
//   mongosh --port 27019 --file "Replicacion/Scripts/3_Failover.js"
// (se conecta a n2 porque n1 es el que se va a apagar)

const nodo = (p) => new Mongo("mongodb://localhost:" + p + "/?directConnection=true");
const hora = () => new Date().toTimeString().slice(0, 8);          // hora local
const estado = (titulo) => {
  print("\n=== " + titulo + " ===");
  nodo(27019).getDB("admin").adminCommand({ replSetGetStatus: 1 }).members.forEach((m) =>
    print(m.name.padEnd(18) + m.stateStr.padEnd(26) + "salud=" + m.health));
};

estado("F1. Antes: n1 es el primario");

print("\n" + hora() + "  F2. Apagando n1 (27018)...");
const inicio = Date.now();
try { nodo(27018).getDB("admin").adminCommand({ shutdown: 1, timeoutSecs: 5 }); }
catch (e) { /* al apagarse cierra la conexión: es lo esperado */ }

while (!nodo(27019).getDB("admin").hello().isWritablePrimary && Date.now() - inicio < 60000) sleep(500);
print(hora() + "  n2 es el NUEVO PRIMARIO tras " + ((Date.now() - inicio) / 1000).toFixed(1) + " s");
estado("F3. Después de la caída");
// >>> CAPTURA: 09_failover.png

// F4. El servicio sigue: se escribe en el nuevo primario.
// w:1 porque con n1 caído la "mayoría" (2 de 3) incluiría a n3, que tiene 30 s de retraso.
const r = nodo(27019).getDB("eventope_nosql").notificaciones.insertOne(
  { id_cliente: NumberInt(2), tipo: "PROMOCION", canal: "EMAIL", mensaje: "FAILOVER-OK",
    fecha_envio: new Date(), leida: false }, { writeConcern: { w: 1 } });
print("\nF4. Escritura en el nuevo primario n2: acknowledged=" + r.acknowledged);
// >>> CAPTURA: 09_escritura_nuevo_primario.png

// ===========================================================================
// F5 (PowerShell): volver a encender n1
//   Start-Process -WindowStyle Hidden -FilePath "C:\Program Files\MongoDB\Server\9.0\bin\mongod.exe" -ArgumentList "--replSet rs_eventope --port 27018 --dbpath C:\mongo_rs\n1 --bind_ip 127.0.0.1 --logpath C:\mongo_rs\n1.log --wiredTigerCacheSizeGB 0.25"
// Esperar ~15 s y comprobar:
//   mongosh --port 27019 --quiet --eval "rs.status().members.forEach(m => print(m.name, m.stateStr)); print('n1 tiene FAILOVER-OK: ' + new Mongo('mongodb://localhost:27018/?directConnection=true&readPreference=secondaryPreferred').getDB('eventope_nosql').notificaciones.countDocuments({mensaje:'FAILOVER-OK'}))"
// Esperado: n1 vuelve; como tiene priority 2, a los pocos segundos recupera el rol de
// PRIMARY (n2 vuelve a SECONDARY) y tiene la escritura hecha mientras estaba apagado (1).
// >>> CAPTURA: 09_n1_reincorporado.png
//
// APAGAR TODO al terminar (libera RAM; el servicio 27017 sigue normal):
//   foreach ($p in 27018..27020) { mongosh --port $p --quiet --eval "db.getSiblingDB('admin').adminCommand({shutdown:1, force:true})" }
// Para volver a levantarlo otro día: solo el foreach de Start-Process del PASO 1
// (los datos y la configuración se conservan en C:\mongo_rs).
// ===========================================================================
