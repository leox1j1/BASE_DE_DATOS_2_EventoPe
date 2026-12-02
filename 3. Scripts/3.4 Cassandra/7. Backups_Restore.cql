-- 7. Backups_Restore.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Williams | Propósito: estrategia de respaldo y RESTAURACIÓN VERIFICADA.
--
-- ESTRATEGIA
-- | Tipo                | Herramienta                          | Frecuencia | Para qué                                    |
-- |---------------------|--------------------------------------|------------|---------------------------------------------|
-- | Snapshot físico     | nodetool snapshot (en CADA nodo)     | Diario     | copia instantánea de los SSTables (hard     |
-- |                     |                                      |            | links): restaurar tablas o el keyspace      |
-- | Esquema             | DESCRIBE KEYSPACE > schema.cql       | Con cada   | recrear tablas, tipos, índices y funciones  |
-- |                     | (cada snapshot trae también su       | cambio     |                                             |
-- |                     | schema.cql por tabla)                |            |                                             |
-- | Lógico (CSV)        | cqlsh COPY ... TO                    | Semanal    | llevar datos a otro sistema (Hadoop)        |
-- | Copia viva          | Replicación RF=2                     | Continuo   | si cae un nodo, el otro tiene todo          |
-- auto_snapshot (activo por defecto): Cassandra hace un snapshot solo antes de un TRUNCATE o
-- DROP, como red de seguridad. Los respaldos se copian FUERA del contenedor y del repo, a
-- C:\backups\cassandra. Retención: 7 snapshots (nodetool clearsnapshot borra los viejos).
--
-- Prueba de restauración: se simula la pérdida de una tabla (TRUNCATE accesos_por_entrada)
-- y se recupera desde el snapshot con nodetool import en los 2 nodos.
--
-- Desde el script 5 se usa u_admin_cass (cqlsh pide la contraseña).

-- ===========================================================================
-- PARTE A. Respaldo (PowerShell, carpeta "3.4 Cassandra")
-- ===========================================================================
-- A.1 Conteos ANTES (ejecutar ESTE archivo; la parte C son solo SELECT):
--   docker exec -it cass1 cqlsh -u u_admin_cass -f "/scripts/7. Backups_Restore.cql"
-- en: 08_conteos_antes_a.png y 08_conteos_antes_b.png
--
-- A.2 Snapshot en los 2 nodos (cada nodo guarda SUS archivos)
--   foreach ($n in "cass1","cass2") { docker exec $n nodetool snapshot -t eventope_20261201 eventope_qr }
--   docker exec cass1 nodetool listsnapshots
-- en: 08_snapshot.png
--
-- A.3 Copiar los snapshots y el esquema FUERA del contenedor
--   New-Item -ItemType Directory -Force C:\backups\cassandra
--   foreach ($n in "cass1","cass2") { docker exec $n bash -c "cd /var/lib/cassandra/data && tar czf /tmp/snapshot_$n.tgz eventope_qr/*/snapshots/eventope_20261201"; docker cp "${n}:/tmp/snapshot_$n.tgz" "C:\backups\cassandra\snapshot_${n}_20261201.tgz" }
--   docker exec -it cass1 bash -c "cqlsh -u u_admin_cass -e 'DESCRIBE KEYSPACE eventope_qr' > /tmp/schema_eventope_qr.cql"
--   docker cp cass1:/tmp/schema_eventope_qr.cql C:\backups\cassandra\
--   Get-ChildItem C:\backups\cassandra
-- en: 08_backup_archivos.png
--
-- ===========================================================================
-- PARTE B. Simular la pérdida y restaurar (PowerShell)
-- ===========================================================================
-- B.1 "Accidente": se vacía la tabla del historial de escaneos en TODO el clúster
--   docker exec -it cass1 cqlsh -u u_admin_cass -e "TRUNCATE eventope_qr.accesos_por_entrada; SELECT COUNT(*) FROM eventope_qr.accesos_por_entrada;"
-- (debe mostrar 0)
-- en: 08_tabla_vaciada.png
--
-- B.2 Restaurar desde el snapshot en cada nodo: se copian los SSTables del snapshot a una
--     carpeta temporal y nodetool import los vuelve a cargar en la tabla
--   foreach ($n in "cass1","cass2") { docker exec $n bash -c "rm -rf /tmp/restore; mkdir /tmp/restore; cp /var/lib/cassandra/data/eventope_qr/accesos_por_entrada-*/snapshots/eventope_20261201/nb-* /tmp/restore/; chown -R cassandra:cassandra /tmp/restore; nodetool import eventope_qr accesos_por_entrada /tmp/restore && echo $n restaurado" }
-- en: 08_import.png
--
-- (Restaurar en OTRA PC: docker compose up -d, recrear el esquema con schema_eventope_qr.cql,
--  descomprimir el .tgz de cada nodo y aplicar el mismo nodetool import por tabla.)

-- ===========================================================================
-- PARTE C. Verificación (ejecutar ESTE archivo otra vez, después de B.2)
--   docker exec -it cass1 cqlsh -u u_admin_cass -f "/scripts/7. Backups_Restore.cql"
-- ===========================================================================
USE eventope_qr;
SELECT COUNT(*) AS qr_tokens          FROM qr_tokens_activos;
SELECT COUNT(*) AS accesos_evento_dia FROM accesos_por_evento_dia;
SELECT COUNT(*) AS accesos_entrada    FROM accesos_por_entrada;
SELECT COUNT(*) AS alertas_fraude     FROM alertas_fraude_por_evento;
SELECT COUNT(*) AS escaneos_puerta    FROM escaneos_por_puerta;
SELECT COUNT(*) AS ventas_hora        FROM ventas_por_hora_evento;
SELECT COUNT(*) AS entradas_cliente   FROM entradas_por_cliente;
-- contenido: historial de la entrada 40 (escrito por el script 4)
SELECT fecha_hora, puerta, resultado FROM accesos_por_entrada WHERE id_entrada = 40;
-- en: 08_restore_verificado_a.png y 08_restore_verificado_b.png   (mismos números que 08_conteos_antes)

-- ===========================================================================
-- PARTE D. Logico a CSV (para Hadoop; se usa en la etapa de Big Data)
--   New-Item -ItemType Directory -Force C:\backups\cassandra\csv
--   docker exec -it cass1 cqlsh -u u_admin_cass -e "COPY eventope_qr.accesos_por_evento_dia TO '/tmp/accesos_por_evento_dia.csv' WITH HEADER = true"
--   docker cp cass1:/tmp/accesos_por_evento_dia.csv C:\backups\cassandra\csv\
-- ===========================================================================
