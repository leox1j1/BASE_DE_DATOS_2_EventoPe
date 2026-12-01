-- 7. Backups_Restore.sql | EventoPe | PostgreSQL
-- ESTRATEGIA DE RESPALDO
--  | Tipo                     | Herramienta                | Frecuencia          | Retención |
--  | Lógico completo          | pg_dump -Fc                | Diario 02:00        | 7 días    |
--  | Roles y usuarios         | pg_dumpall --globals-only  | Diario 02:00        | 7 días    |
--  | Físico completo          | pg_basebackup              | Semanal (ver réplica) | 4 semanas |
-- Verificación: cada respaldo se prueba restaurándolo en otra base (eventope_restore).
--
-- ---------- COMANDOS (ejecutar en PowerShell) ----------
-- $PGBIN = "C:\Program Files\PostgreSQL\18\bin"
-- $env:PGPASSWORD = "<PASSWORD_POSTGRES>"
-- New-Item -ItemType Directory -Force C:\backups\pg | Out-Null
-- $f = Get-Date -Format yyyyMMdd
--
-- # 1) Respaldo lógico (formato custom comprimido)
-- & "$PGBIN\pg_dump.exe" -h localhost -p 5432 -U postgres -d eventope -Fc -Z 6 -f "C:\backups\pg\eventope_$f.dump"
--
-- # 2) Roles y usuarios (son globales: no viajan dentro del dump de la base)
-- & "$PGBIN\pg_dumpall.exe" -h localhost -p 5432 -U postgres --globals-only -f "C:\backups\pg\globals_$f.sql"
--
-- # 3) Evidencia del respaldo
-- Get-ChildItem C:\backups\pg | Select-Object Name, Length, LastWriteTime
--
-- # 4) RESTAURACIÓN DE PRUEBA en una base distinta
-- & "$PGBIN\createdb.exe" -h localhost -p 5432 -U postgres eventope_restore
-- & "$PGBIN\pg_restore.exe" -h localhost -p 5432 -U postgres -d eventope_restore -v "C:\backups\pg\eventope_$f.dump"
--
-- # 5) Retención de 7 días (opcional)
-- Get-ChildItem C:\backups\pg\*.dump | Where-Object LastWriteTime -lt (Get-Date).AddDays(-7) | Remove-Item
--
-- # 6) Programar a las 02:00 (opcional; guarda los comandos 1 y 2 en backup_eventope.ps1)
-- schtasks /Create /SC DAILY /ST 02:00 /TN "EventoPe_Backup_PG" /TR "powershell.exe -ExecutionPolicy Bypass -File C:\backups\pg\backup_eventope.ps1"
-- ----------------------------------------------------------

-- VERIFICACIÓN DE LA RESTAURACIÓN
-- Ejecutar primero en "eventope" y luego en "eventope_restore".
SELECT 'organizador' AS tabla, COUNT(*) AS filas FROM eventope.organizador
UNION ALL SELECT 'categoria_evento',   COUNT(*) FROM eventope.categoria_evento
UNION ALL SELECT 'evento_cultural',    COUNT(*) FROM eventope.evento_cultural
UNION ALL SELECT 'zona_evento',        COUNT(*) FROM eventope.zona_evento
UNION ALL SELECT 'cliente',            COUNT(*) FROM eventope.cliente
UNION ALL SELECT 'transaccion_compra', COUNT(*) FROM eventope.transaccion_compra
UNION ALL SELECT 'entrada_digital',    COUNT(*) FROM eventope.entrada_digital;