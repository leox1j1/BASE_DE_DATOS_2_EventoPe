-- 1_Estado_Replicas.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: REPLICACIÓN en Cassandra (anillo de 2 nodos, RF = 2).
--
-- CÓMO REPLICA CASSANDRA (no hay primario: todos los nodos son iguales, "masterless")
-- - El keyspace eventope_qr tiene replication = {'dc_lima': 2}: cada partición se guarda en
--   2 nodos (aquí, en los 2).
-- - El nodo que recibe la consulta (coordinador) envía la escritura a TODAS las réplicas,
--   pero responde al cliente apenas confirman las que pide el NIVEL DE CONSISTENCIA:
--     ONE    -> basta 1 réplica  (la otra se actualiza después: replicación ASÍNCRONA)
--     QUORUM -> mayoría (con RF=2 son las 2)
--     ALL    -> todas
-- - Si una réplica está caída, el coordinador guarda la escritura como "hint" y se la
--   entrega cuando vuelve (hinted handoff) -> consistencia EVENTUAL.
-- Regla: si (réplicas de escritura + réplicas de lectura) > RF, la lectura es consistente.
--
-- PASOS (PowerShell, carpeta "3.4 Cassandra"). Desde el script 5 se usa u_admin_cass.
-- ---------------------------------------------------------------------------
-- R1. Estado del anillo: 2 nodos UN (Up/Normal); "Owns 100%" = cada uno tiene todo (RF=2)
--   docker exec cass1 nodetool status eventope_qr
-- ¿En qué nodos vive la partición (evento 7, 29/03/2026)? Deben salir las 2 IP:
--   docker exec cass1 nodetool getendpoints eventope_qr accesos_por_evento_dia 7:2026-03-29
--   docker network inspect eventope_cassandra_eventope_cass_net --format "{{range .Containers}}{{.Name}} {{.IPv4Address}}  {{end}}"
-- >>> CAPTURA: 09_anillo_rf2.png
--
-- R2. Ejecutar ESTE archivo (lecturas con ALL: las 2 réplicas responden):
--   docker exec -it cass1 cqlsh -u u_admin_cass -f "/scripts/Replicacion/Scripts/1_Estado_Replicas.cql"
-- ---------------------------------------------------------------------------

USE eventope_qr;
DESCRIBE KEYSPACE eventope_qr;
CONSISTENCY ALL;
SELECT COUNT(*) AS ingresos_evento7 FROM accesos_por_evento_dia WHERE id_evento = 7 AND fecha = '2026-03-29';
TRACING ON;
SELECT id_entrada, puerta, resultado FROM accesos_por_entrada WHERE id_entrada = 40;
TRACING OFF;
-- >>> CAPTURA: 09_lectura_all.png   (la traza muestra que se consultó a los 2 nodos)
-- Seguir con 2_Nodo_Caido.cql
