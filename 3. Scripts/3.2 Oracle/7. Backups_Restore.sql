-- 7. Backups_Restore.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Leo | Propósito: estrategia de respaldo y una RESTAURACIÓN VERIFICADA.
--
-- ESTRATEGIA
-- | Tipo                    | Herramienta            | Frecuencia | Para qué                          |
-- |-------------------------|------------------------|------------|-----------------------------------|
-- | Lógico del esquema      | Data Pump (expdp)      | Diario     | Recuperar tablas/datos borrados,  |
-- |                         |                        |            | migrar a otra PC o versión        |
-- | Físico completo         | RMAN nivel 0           | Semanal    | Recuperar la BD entera tras fallo |
-- | Físico incremental      | RMAN nivel 1 + archive | Diario     | Recuperar hasta el último cambio  |
-- | Control/parámetros      | CONTROLFILE AUTOBACKUP | Automático | Sin controlfile no hay restore    |
-- Retención: 7 días de expdp; RMAN con REDUNDANCY 1 (laboratorio, poco disco).
-- Los respaldos viven FUERA del repo, en C:\backups\oracle (solo se suben evidencias).
--
-- En esta entrega se EJECUTA y VERIFICA el respaldo lógico (Data Pump, como en la
-- guía S06). RMAN queda documentado en la PARTE D (requiere modo ARCHIVELOG).
--
-- Restauración de prueba: se importa el respaldo en un esquema NUEVO
-- (eventope_restore) con REMAP_SCHEMA, así se compara origen vs restaurado sin
-- borrar el esquema real (mismo enfoque que eventope_restore en PostgreSQL).

-- =====================================================================
-- PARTE A. Preparación (una sola vez)
-- =====================================================================

-- A.1 En PowerShell (como administrador): carpeta de respaldos y permiso para el
-- servicio de Oracle (el que escribe el archivo es el servicio, no tu usuario)
--   New-Item -ItemType Directory -Force C:\backups\oracle
--   icacls C:\backups\oracle /grant "NT SERVICE\OracleServiceFREE:(OI)(CI)M"

-- A.2 En SQL Developer, conexión "Oracle_Local" (SYSTEM): directorio lógico
CREATE OR REPLACE DIRECTORY backup_dir AS 'C:\backups\oracle';
GRANT READ, WRITE ON DIRECTORY backup_dir TO eventope;

SELECT directory_name, directory_path FROM all_directories WHERE directory_name = 'BACKUP_DIR';
-- >>> CAPTURA: 08_directorio.png

-- A.3 Conteos del ORIGEN antes del respaldo (como SYSTEM)
SELECT 'rol' AS tabla, COUNT(*) AS filas FROM eventope.rol
UNION ALL SELECT 'usuario_interno',         COUNT(*) FROM eventope.usuario_interno
UNION ALL SELECT 'comision_config',         COUNT(*) FROM eventope.comision_config
UNION ALL SELECT 'comprobante_pago',        COUNT(*) FROM eventope.comprobante_pago
UNION ALL SELECT 'reembolso',               COUNT(*) FROM eventope.reembolso
UNION ALL SELECT 'liquidacion_organizador', COUNT(*) FROM eventope.liquidacion_organizador
UNION ALL SELECT 'auditoria_operacion',     COUNT(*) FROM eventope.auditoria_operacion;
-- >>> CAPTURA: 08_conteos_origen.png

-- =====================================================================
-- PARTE B. Respaldo con Data Pump (PowerShell, NO en SQL Developer)
-- Pide la contraseña de SYSTEM al ejecutar (no queda escrita en el historial).
-- =====================================================================
--   expdp system@localhost:1521/FREEPDB1 DIRECTORY=backup_dir SCHEMAS=eventope DUMPFILE=eventope_20261201.dmp LOGFILE=eventope_exp_20261201.log
-- OJO: si pide "Usuario:" otra vez, escribir system@localhost:1521/FREEPDB1 (con solo
-- "system" entra al contenedor raíz y da ORA-39087: directorio BACKUP_DIR no válido).
-- RESULTADO REAL (01/12/2026): 576 comprobantes, 69 reembolsos, 34 liquidaciones,
-- 772 filas de auditoría en 4 fragmentos; terminado correctamente en 37 s.
--
-- Debe terminar con: "Job "SYSTEM"."SYS_EXPORT_SCHEMA_01" successfully completed"
-- >>> CAPTURA: 08_expdp_log.png
--   Get-ChildItem C:\backups\oracle
-- >>> CAPTURA: 08_backup_archivos.png   (se ven el .dmp y el .log)
--
-- Si sale ORA-39002 / ORA-39070 / ORA-29283 (no puede escribir): revisar el paso A.1.
-- Alternativa sin permisos: usar DIRECTORY=DATA_PUMP_DIR (carpeta propia de Oracle;
-- su ruta sale con: SELECT directory_path FROM all_directories WHERE directory_name='DATA_PUMP_DIR';)

-- =====================================================================
-- PARTE C. Restauración de prueba en otro esquema (PowerShell)
-- EXCLUDE=GRANT: la copia no hereda los permisos de los roles de finanzas.
-- =====================================================================
--   impdp system@localhost:1521/FREEPDB1 DIRECTORY=backup_dir DUMPFILE=eventope_20261201.dmp LOGFILE=eventope_imp_20261201.log REMAP_SCHEMA=eventope:eventope_restore EXCLUDE=GRANT
--
-- Debe terminar con "successfully completed" (puede decir "with N error(s)" solo si
-- son avisos de objetos ya existentes; revisar el .log).
-- >>> CAPTURA: 08_restore_log.png

-- C.1 Verificación (SQL Developer, Oracle_Local / SYSTEM): conteos del RESTAURADO
SELECT 'rol' AS tabla, COUNT(*) AS filas FROM eventope_restore.rol
UNION ALL SELECT 'usuario_interno',         COUNT(*) FROM eventope_restore.usuario_interno
UNION ALL SELECT 'comision_config',         COUNT(*) FROM eventope_restore.comision_config
UNION ALL SELECT 'comprobante_pago',        COUNT(*) FROM eventope_restore.comprobante_pago
UNION ALL SELECT 'reembolso',               COUNT(*) FROM eventope_restore.reembolso
UNION ALL SELECT 'liquidacion_organizador', COUNT(*) FROM eventope_restore.liquidacion_organizador
UNION ALL SELECT 'auditoria_operacion',     COUNT(*) FROM eventope_restore.auditoria_operacion;
-- Deben ser IGUALES a 08_conteos_origen.png
-- >>> CAPTURA: 08_conteos_restaurado.png

-- C.2 También se restauraron procedimiento, índices y particiones (no solo datos)
SELECT object_type, COUNT(*) AS cantidad, MIN(status) AS estado
FROM dba_objects
WHERE owner = 'EVENTOPE_RESTORE'
GROUP BY object_type
ORDER BY object_type;

-- Comparación fila a fila de los montos: debe devolver 0 filas
SELECT id_comprobante, monto_total, monto_comision FROM eventope.comprobante_pago
MINUS
SELECT id_comprobante, monto_total, monto_comision FROM eventope_restore.comprobante_pago;
-- >>> CAPTURA: 08_restore_objetos.png

-- C.3 Limpieza (opcional, después de tomar las capturas)
-- DROP USER eventope_restore CASCADE;

-- =====================================================================
-- PARTE D. Respaldo físico con RMAN (documentado; ejecución opcional)
-- RMAN incremental y PLUS ARCHIVELOG exigen que la BD esté en modo ARCHIVELOG.
-- =====================================================================
-- D.1 Ver el modo actual (SYSTEM):
SELECT log_mode FROM v$database;
-- >>> CAPTURA: 08_log_mode.png
-- RESULTADO REAL (01/12/2026): NOARCHIVELOG. Se decide NO activarlo en el laboratorio:
-- exige reiniciar la instancia y los archivelogs llenan el disco del equipo. La
-- recuperación queda cubierta y VERIFICADA con Data Pump (partes B y C); RMAN es la
-- estrategia para producción (con ARCHIVELOG activo).
--
-- D.2 Si dice NOARCHIVELOG, activarlo (reinicia la BD; en PowerShell como admin):
--   sqlplus / as sysdba
--     SHUTDOWN IMMEDIATE;
--     STARTUP MOUNT;
--     ALTER DATABASE ARCHIVELOG;
--     ALTER DATABASE OPEN;
--     ALTER PLUGGABLE DATABASE ALL OPEN;
--     ARCHIVE LOG LIST;
--     EXIT;
--
-- D.3 Configuración y respaldos (PowerShell: rman target /)
--   CONFIGURE CONTROLFILE AUTOBACKUP ON;
--   CONFIGURE RETENTION POLICY TO REDUNDANCY 1;
--   CONFIGURE CHANNEL DEVICE TYPE DISK FORMAT 'C:\backups\oracle\rman_%U.bkp';
--   BACKUP INCREMENTAL LEVEL 0 DATABASE PLUS ARCHIVELOG;   -- semanal (base)
--   BACKUP INCREMENTAL LEVEL 1 DATABASE PLUS ARCHIVELOG;   -- diario (solo cambios)
--   LIST BACKUP SUMMARY;
--   RESTORE DATABASE VALIDATE;                             -- comprueba que se puede restaurar
--
-- D.4 Recuperación ante pérdida de la BD (referencia):
--   STARTUP MOUNT; RESTORE DATABASE; RECOVER DATABASE; ALTER DATABASE OPEN;
