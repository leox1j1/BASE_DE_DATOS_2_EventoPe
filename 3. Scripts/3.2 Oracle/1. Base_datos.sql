-- 1. Base_datos.sql | EventoPe | Oracle AI Database 26ai Free (23.26.3)
-- Autor: Leo | Propósito: crear el espacio físico (tablespace) y el usuario/esquema
-- propietario "eventope" dentro del PDB FREEPDB1 (dinero y control interno).
--
-- DÓNDE EJECUTAR: SQL Developer, conexión "Oracle_Local" (usuario SYSTEM,
--                 servicio FREEPDB1, puerto 1521). Ejecutar con F5 (script).
-- Nota: en Oracle no se crea una "base" como en PostgreSQL. La instancia FREE
-- ya existe; se trabaja dentro del contenedor conectable (PDB) FREEPDB1.
-- Si se ejecuta en el contenedor raíz (CDB$ROOT) aparece ORA-65096.

-- 1.0 Verificar versión, estado y contenedor (debe decir FREEPDB1)
SELECT banner FROM v$version;
SELECT name, open_mode FROM v$database;
SELECT sys_context('USERENV','CON_NAME') AS contenedor FROM dual;
-- >>> CAPTURA: 01_version.png

-- 1.1 Tablespace permanente para los datos de EventoPe
CREATE TABLESPACE ts_eventope
  DATAFILE 'ts_eventope01.dbf'
  SIZE 100M
  AUTOEXTEND ON NEXT 50M MAXSIZE 2G
  EXTENT MANAGEMENT LOCAL
  SEGMENT SPACE MANAGEMENT AUTO
  LOGGING;
-- >>> CAPTURA: 01_tablespace.png

-- 1.2 Verificar tablespace y ubicación del datafile
SELECT tablespace_name, status, contents, logging
FROM dba_tablespaces
WHERE tablespace_name = 'TS_EVENTOPE';

SELECT tablespace_name, file_name, bytes/1024/1024 AS tamano_mb
FROM dba_data_files
WHERE tablespace_name = 'TS_EVENTOPE';

-- 1.3 Usuario propietario del esquema (la contraseña real NO se sube al repo)
CREATE USER eventope
  IDENTIFIED BY "<PASSWORD_ORACLE_EVENTOPE>"
  DEFAULT TABLESPACE ts_eventope
  TEMPORARY TABLESPACE temp
  QUOTA UNLIMITED ON ts_eventope
  PROFILE DEFAULT
  ACCOUNT UNLOCK;

-- 1.4 Privilegios mínimos (sin roles amplios CONNECT/RESOURCE: mínimo privilegio)
GRANT CREATE SESSION, CREATE TABLE, CREATE SEQUENCE, CREATE VIEW TO eventope;
GRANT CREATE PROCEDURE TO eventope;

-- 1.5 Verificar usuario y privilegios
SELECT username, default_tablespace, account_status FROM dba_users WHERE username = 'EVENTOPE';
SELECT privilege FROM dba_sys_privs WHERE grantee = 'EVENTOPE';
-- >>> CAPTURA: 01_usuario.png

-- Después: crear en SQL Developer la conexión "eventope_owner"
--   Usuario: eventope | Host: localhost | Puerto: 1521 | Servicio: FREEPDB1
