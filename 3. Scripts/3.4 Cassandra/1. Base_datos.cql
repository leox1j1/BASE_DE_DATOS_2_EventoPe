-- 1. Base_datos.cql | EventoPe | Apache Cassandra 5.0.9 (2 nodos en Docker)
-- Autor: Leo | Propósito: crear el keyspace "eventope_qr" (equivale a la base de datos).
--
-- Rol de Cassandra en EventoPe: QR dinámico y control de acceso en puerta. Miles de
-- escaneos por minuto al abrir las puertas de un concierto -> escrituras muy rápidas,
-- sin punto único de falla, consultas conocidas de antemano (modelado orientado a
-- consultas, guía S14). Se enlaza con PostgreSQL por los MISMOS IDs (id_evento,
-- id_cliente, id_entrada, id_transaccion). El codigo_qr NACE aquí.
--
-- Replicación: NetworkTopologyStrategy (la recomendada en producción, S14) con
-- factor 2 en el data center dc_lima -> cada dato vive en los 2 nodos.
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra", con "docker compose up -d" hecho):
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/1. Base_datos.cql"

-- 1.1 Versión y nodos del clúster
SELECT release_version, cluster_name, data_center FROM system.local;
SELECT peer, data_center, release_version FROM system.peers;
-- >>> CAPTURA: 01_version_nodos.png   (+ en PowerShell: docker exec cass1 nodetool status)

-- 1.2 Keyspace con replicación en los 2 nodos
CREATE KEYSPACE IF NOT EXISTS eventope_qr
  WITH replication = {'class': 'NetworkTopologyStrategy', 'dc_lima': 2}
  AND durable_writes = true;

-- 1.3 Verificación
DESCRIBE KEYSPACE eventope_qr;
-- >>> CAPTURA: 01_keyspace.png
