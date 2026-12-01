-- 1_Replicacion_Asincrona.sql | EventoPe | PostgreSQL
-- MODELO: Primary/Replica (maestro-esclavo) con streaming de WAL, modo ASÍNCRONO.
--   Primary: localhost:5432 (lectura/escritura)  |  Replica: localhost:5433 (Hot Standby, solo lectura)
-- ASÍNCRONA: el primary confirma el COMMIT sin esperar a la réplica (synchronous_standby_names vacío).
--   Ventaja: no hay penalización en las escrituras. Costo: la réplica puede ir unos milisegundos atrasada.
-- CONSISTENCIA: ACID en el primary; la réplica ofrece consistencia eventual en lectura.
-- El mismo pg_basebackup sirve como respaldo físico de la estrategia de backups.

-- ===== PARTE A (pgAdmin, conectado a "postgres" en el PRIMARY) =====
CREATE ROLE replicador WITH REPLICATION LOGIN PASSWORD '<PASSWORD_REPLICADOR>';
SELECT pg_create_physical_replication_slot('replica_slot');

SELECT name, setting FROM pg_settings
WHERE name IN ('wal_level','max_wal_senders','max_replication_slots','hot_standby','synchronous_standby_names');

SELECT line_number, type, database, user_name, address, auth_method
FROM pg_hba_file_rules WHERE 'replication' = ANY(database);
-- Si no hay regla para 127.0.0.1, agregar a pg_hba.conf y ejecutar SELECT pg_reload_conf();
--   host    replication     replicador      127.0.0.1/32            scram-sha-256

-- ===== PARTE B (PowerShell) =====
-- $PGBIN = "C:\Program Files\PostgreSQL\18\bin"
-- $env:PGPASSWORD = '<PASSWORD_REPLICADOR>'
-- New-Item -ItemType Directory -Force C:\pgreplica | Out-Null
-- & "$PGBIN\pg_basebackup.exe" -h 127.0.0.1 -p 5432 -U replicador -D "C:\pgreplica\data" -X stream -R -S replica_slot -P -v
-- Add-Content "C:\pgreplica\data\postgresql.conf" "`nport = 5433"
-- & "$PGBIN\pg_ctl.exe" -D "C:\pgreplica\data" -l "C:\pgreplica\replica.log" start
-- Get-Content (Get-ChildItem C:\pgreplica\data\log\* | Sort-Object LastWriteTime | Select-Object -Last 1).FullName -Tail 20

-- ===== PARTE C: VERIFICACIÓN =====
-- C.1 En el PRIMARY: la réplica conectada en streaming y asíncrona
SELECT client_addr, state, sync_state, replay_lag FROM pg_stat_replication;
SELECT slot_name, slot_type, active FROM pg_replication_slots;

-- C.2 En la RÉPLICA (puerto 5433): es réplica y tiene los datos
SELECT pg_is_in_recovery() AS es_replica, COUNT(*) AS clientes FROM eventope.cliente;

-- C.3 En la RÉPLICA: rechaza escrituras (ERROR: no se puede ejecutar INSERT en una transacción de sólo lectura)
INSERT INTO eventope.categoria_evento (nombre) VALUES ('NO_DEBE_ENTRAR');

-- C.4 Prueba en vivo: insertar en el PRIMARY y leer desde la RÉPLICA
--   PRIMARY:  INSERT INTO eventope.categoria_evento (nombre, descripcion) VALUES ('PRUEBA_REPLICA','prueba');
--   RÉPLICA:  SELECT * FROM eventope.categoria_evento WHERE nombre = 'PRUEBA_REPLICA';
--   PRIMARY:  DELETE FROM eventope.categoria_evento WHERE nombre = 'PRUEBA_REPLICA';