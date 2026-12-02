// 2_Pruebas_Replicacion.js | EventoPe | MongoDB 9.0.8
// Autor: Leo | Propósito: DEMOSTRAR que la replicación es asíncrona:
//   R1  los 3 nodos tienen los mismos datos (n3 con 30 s de retraso)
//   R2  una escritura en el primario aparece en n2 casi al instante y en n3 recién ~30 s después
//   R3  el retraso (lag) de cada secundario medido por el propio MongoDB
//   R4  los secundarios NO aceptan escrituras
//
// DÓNDE EJECUTAR (PowerShell, carpeta "3.3 MongoDB"; tarda ~40 s por la espera de R2):
//   mongosh --port 27018 --file "Replicacion/Scripts/2_Pruebas_Replicacion.js"

// Conexión directa a cada nodo (directConnection = no redirigir al primario)
const nodo = (p) => new Mongo("mongodb://localhost:" + p + "/?directConnection=true&readPreference=secondaryPreferred");
const P = nodo(27018).getDB("eventope_nosql");
const N2 = nodo(27019).getDB("eventope_nosql");
const N3 = nodo(27020).getDB("eventope_nosql");
const hora = () => new Date().toTimeString().slice(0, 8);          // hora local

// ---------------------------------------------------------------------------
print("\n=== R1. Documentos por colección en cada nodo ===");
print("coleccion".padEnd(24) + "n1:27018".padStart(10) + "n2:27019".padStart(10) + "n3:27020".padStart(10));
P.getCollectionInfos({ type: "collection" }).map((c) => c.name).filter((c) => !c.startsWith("system.")).sort()
  .forEach((c) => print(c.padEnd(24) + [P, N2, N3].map((d) => String(d.getCollection(c).countDocuments()).padStart(10)).join("")));
// >>> CAPTURA: 09_datos_en_3_nodos.png

// ---------------------------------------------------------------------------
print("\n=== R2. Escritura en el PRIMARIO y lectura en cada secundario ===");
const marca = "REPLICA-" + Date.now();
P.notificaciones.insertOne({ id_cliente: NumberInt(1), tipo: "PROMOCION", canal: "PUSH",
                             mensaje: marca, fecha_envio: new Date(), leida: false },
                           { writeConcern: { w: 1 } });        // w:1 = el primario NO espera a nadie
print(hora() + "  insertado en n1 (primario): " + marca);
sleep(1000);
const esta = (d) => d.notificaciones.countDocuments({ mensaje: marca }) === 1 ? "SÍ está" : "todavía NO";
print(hora() + "  +1 s   n2: " + esta(N2) + "   |   n3 (retrasado): " + esta(N3));
print("          esperando 35 s para que n3 aplique el cambio...");
sleep(35000);
print(hora() + "  +36 s  n2: " + esta(N2) + "   |   n3 (retrasado): " + esta(N3));
// >>> CAPTURA: 09_escritura_asincrona.png

// ---------------------------------------------------------------------------
print("\n=== R3. Retraso de cada secundario según el replica set ===");
const st = P.getSiblingDB("admin").adminCommand({ replSetGetStatus: 1 });
const prim = st.members.find((m) => m.stateStr === "PRIMARY");
st.members.forEach((m) => print(m.name.padEnd(18) + m.stateStr.padEnd(12) +
  "último cambio aplicado: " + m.optimeDate.toTimeString().slice(0, 8) +
  "   retraso: " + ((prim.optimeDate - m.optimeDate) / 1000) + " s"));
// (n3 aparece con ~30 s de retraso solo si hubo escrituras en los últimos 30 s)
// >>> CAPTURA: 09_lag_secundarios.png

// ---------------------------------------------------------------------------
print("\n=== R4. Intento de escribir directamente en un SECUNDARIO (n2) ===");
try {
  N2.notificaciones.insertOne({ id_cliente: NumberInt(1), tipo: "PROMOCION", canal: "PUSH",
                                mensaje: "no debe entrar", fecha_envio: new Date(), leida: false });
} catch (e) { print("RECHAZADO -> " + e.codeName + ": " + e.message); }
// >>> CAPTURA: 09_secundario_solo_lectura.png
