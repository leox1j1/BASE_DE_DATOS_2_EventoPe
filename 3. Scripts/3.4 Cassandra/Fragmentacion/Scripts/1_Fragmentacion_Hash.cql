-- 1_Fragmentacion_Hash.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: FRAGMENTACIÓN HORIZONTAL en Cassandra (hash consistente).
--
-- CÓMO FRAGMENTA CASSANDRA (automático, no se definen rangos a mano)
-- 1. A la clave de partición se le aplica un hash (Murmur3) -> "token", un número entre
--    -2^63 y 2^63-1.
-- 2. Ese rango de tokens es un ANILLO repartido entre los nodos. Cada nodo tiene 16 trozos
--    (vnodes, num_tokens: 16) para que el reparto sea parejo.
-- 3. La fila va al nodo dueño del rango donde cae su token (+ las réplicas siguientes).
-- Fragmento = conjunto de particiones cuyo token cae en los rangos de un nodo.
-- Reglas (S08): completitud (el anillo cubre todos los tokens), disyunción (cada token
-- tiene un solo dueño primario) y reconstrucción (cualquier nodo coordina y une).
--
-- En eventope_qr (RF=2 con 2 nodos) cada nodo tiene una COPIA de todo: fragmentación +
-- replicación total. Para VER la fragmentación pura se usa un keyspace de prueba con RF=1:
-- ahí cada partición vive en UN solo nodo.
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra"):
--   docker exec -it cass1 cqlsh -u u_admin_cass -f "/scripts/Fragmentacion/Scripts/1_Fragmentacion_Hash.cql"

-- F1. El token que decide dónde va cada partición (keyspace real)
SELECT DISTINCT id_evento, fecha, token(id_evento, fecha) AS token_murmur3
  FROM eventope_qr.accesos_por_evento_dia LIMIT 8;
-- >>> CAPTURA: 07_tokens.png   (eventos seguidos tienen tokens muy distintos: el hash dispersa)

-- F2. Keyspace de prueba SIN réplicas (RF=1) con los mismos 800 escaneos por entrada
CREATE KEYSPACE IF NOT EXISTS eventope_frag
  WITH replication = {'class': 'NetworkTopologyStrategy', 'dc_lima': 1};
CREATE TABLE IF NOT EXISTS eventope_frag.accesos_por_entrada (
  id_entrada int,
  fecha_hora timestamp,
  id_evento  int,
  puerta     text,
  resultado  text,
  PRIMARY KEY ((id_entrada), fecha_hora)
) WITH CLUSTERING ORDER BY (fecha_hora DESC);
COPY eventope_frag.accesos_por_entrada (id_entrada, fecha_hora, id_evento, puerta, resultado)
  FROM '/scripts/datos/accesos_por_entrada.csv' WITH HEADER = true;
SELECT COUNT(*) AS filas_totales FROM eventope_frag.accesos_por_entrada;
-- >>> CAPTURA: 07_keyspace_rf1.png

-- ===========================================================================
-- F3 (PowerShell). ¿En qué nodo quedó cada entrada? (con RF=1 sale UNA sola IP)
--   foreach ($e in 1,2,3,4,6,7,8,9) { "entrada $e -> " + (docker exec cass1 nodetool getendpoints eventope_frag accesos_por_entrada $e) }
--   docker network inspect eventope_cassandra_eventope_cass_net --format "{{range .Containers}}{{.Name}} {{.IPv4Address}}  {{end}}"
-- >>> CAPTURA: 07_entrada_por_nodo.png
--
-- F4 (PowerShell). Tamaño de cada fragmento: particiones y datos que guarda CADA nodo
--   foreach ($n in "cass1","cass2") { docker exec $n nodetool flush eventope_frag; "=== $n"; docker exec $n nodetool tablestats eventope_frag.accesos_por_entrada | Select-String "Number of partitions|Space used \(live\)" }
--   docker exec cass1 nodetool status eventope_frag
-- La suma de particiones de los 2 nodos ≈ 560 (entradas con escaneos; es una estimación
-- HyperLogLog) y "Owns" de cada nodo ≈ 50 %: cada nodo guarda la MITAD, no todo.
-- Comparar con  docker exec cass1 nodetool status eventope_qr  -> Owns 100 % (RF=2).
-- >>> CAPTURA: 07_tamano_fragmentos.png
--
-- F5 (PowerShell). Reconstrucción: con RF=1, si se apaga un nodo se pierde su fragmento
--   docker stop cass2
--   docker exec -it cass1 cqlsh -u u_admin_cass -e "SELECT COUNT(*) FROM eventope_frag.accesos_por_entrada"
--   (falla "Cannot achieve consistency level ONE": falta el fragmento de cass2)
--   docker exec -it cass1 cqlsh -u u_admin_cass -e "SELECT * FROM eventope_frag.accesos_por_entrada WHERE id_entrada = 1"
--   (funciona: la entrada 1 vive en cass1, ver F3) -> por eso eventope_qr usa RF=2
--   docker start cass2
-- >>> CAPTURA: 07_fragmento_perdido.png
--
-- LIMPIEZA (al final):
--   docker exec -it cass1 cqlsh -u u_admin_cass -e "DROP KEYSPACE eventope_frag"
-- ===========================================================================
