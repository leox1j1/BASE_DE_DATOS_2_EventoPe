-- 5. Usuario.sql | EventoPe | PostgreSQL
-- Ejecutar como postgres, conectado a la base "eventope".
-- Orden: (1) seguridad base  (2) roles de grupo y permisos  (3) usuarios  (4) asignación  (5) pruebas

-- (Opcional) Limpieza si se necesita repetir el script:
-- DROP OWNED BY u_admin, u_organiza, u_puerta, u_auditor, rol_admin_app, rol_organizador, rol_taquilla, rol_auditor;
-- DROP ROLE IF EXISTS u_admin, u_organiza, u_puerta, u_auditor, rol_admin_app, rol_organizador, rol_taquilla, rol_auditor;

-- 1. SEGURIDAD BASE: nadie accede por defecto
REVOKE ALL ON DATABASE eventope FROM PUBLIC;
REVOKE ALL ON SCHEMA eventope FROM PUBLIC;

-- 2. ROLES DE GRUPO (NOLOGIN: solo agrupan permisos)
CREATE ROLE rol_admin_app   NOLOGIN;
CREATE ROLE rol_organizador NOLOGIN;
CREATE ROLE rol_taquilla    NOLOGIN;
CREATE ROLE rol_auditor     NOLOGIN;

-- 2.1 CONNECT y USAGE sobre el esquema, ANTES de los permisos sobre tablas
GRANT CONNECT ON DATABASE eventope TO rol_admin_app, rol_organizador, rol_taquilla, rol_auditor;
GRANT USAGE ON SCHEMA eventope     TO rol_admin_app, rol_organizador, rol_taquilla, rol_auditor;

-- 2.2 rol_admin_app: lectura/escritura completa y ejecución del procedimiento de compra
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA eventope TO rol_admin_app;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA eventope TO rol_admin_app;
REVOKE EXECUTE ON PROCEDURE eventope.sp_comprar_entrada(INT, INT, INT, VARCHAR, INT) FROM PUBLIC;
GRANT  EXECUTE ON PROCEDURE eventope.sp_comprar_entrada(INT, INT, INT, VARCHAR, INT) TO rol_admin_app;

-- 2.3 rol_organizador: gestiona eventos y zonas; solo consulta lo demás
GRANT SELECT, INSERT, UPDATE, DELETE ON eventope.evento_cultural, eventope.zona_evento TO rol_organizador;
GRANT SELECT ON eventope.organizador, eventope.categoria_evento,
                eventope.transaccion_compra, eventope.entrada_digital TO rol_organizador;

-- 2.4 rol_taquilla: consulta entradas y SOLO puede cambiar el estado (ej. a USADA)
GRANT SELECT ON eventope.entrada_digital, eventope.zona_evento, eventope.evento_cultural TO rol_taquilla;
GRANT UPDATE (estado) ON eventope.entrada_digital TO rol_taquilla;

-- 2.5 rol_auditor: solo lectura en todo el esquema
GRANT SELECT ON ALL TABLES IN SCHEMA eventope TO rol_auditor;

-- 3. USUARIOS (LOGIN) con límite de conexiones
-- Las contraseñas NO se guardan en el repositorio (igual que en Oracle, MongoDB y Cassandra):
-- al ejecutar, reemplazar cada <PASSWORD_...> por la clave de laboratorio, solo en la pestaña de
-- pgAdmin, SIN guardar el archivo. (PostgreSQL guarda solo el hash SCRAM-SHA-256, nunca la clave.)
CREATE ROLE u_admin    LOGIN PASSWORD '<PASSWORD_U_ADMIN>'    CONNECTION LIMIT 5;
CREATE ROLE u_organiza LOGIN PASSWORD '<PASSWORD_U_ORGANIZA>' CONNECTION LIMIT 10;
CREATE ROLE u_puerta   LOGIN PASSWORD '<PASSWORD_U_PUERTA>'   CONNECTION LIMIT 20;
CREATE ROLE u_auditor  LOGIN PASSWORD '<PASSWORD_U_AUDITOR>'  CONNECTION LIMIT 3 VALID UNTIL '2027-06-30';
-- Cambio de clave de un usuario que ya existe (mismo cuidado: no guardar el archivo con la clave):
--   ALTER ROLE u_auditor PASSWORD '<PASSWORD_U_AUDITOR>';
-- u_auditor es el usuario de solo lectura con el que Spark (3.5 Hadoop) lee PostgreSQL por JDBC.

-- 4. ASIGNACIÓN DE ROLES A USUARIOS
GRANT rol_admin_app   TO u_admin;
GRANT rol_organizador TO u_organiza;
GRANT rol_taquilla    TO u_puerta;
GRANT rol_auditor     TO u_auditor;

-- ============================================================
-- 5. PRUEBAS (ejecutar línea por línea; SET ROLE simula ser ese usuario)
-- ============================================================

-- P.1 Lista de roles creados
SELECT rolname, rolcanlogin AS login, rolconnlimit AS limite_conex, rolvaliduntil AS vence
FROM pg_roles WHERE rolname ~ '^(u_|rol_)' ORDER BY rolname;

-- P.2 u_auditor: puede leer, NO puede borrar
SET ROLE u_auditor;
SELECT COUNT(*) AS clientes FROM eventope.cliente;                      -- OK
--
DELETE FROM eventope.cliente WHERE id_cliente = 1;                      -- ERROR esperado
--
RESET ROLE;

-- P.3 u_puerta: solo puede cambiar el estado de una entrada, no otras columnas ni tablas
SET ROLE u_puerta;
UPDATE eventope.entrada_digital SET estado = estado WHERE id_entrada = 1;   -- OK (UPDATE 1)
-- 
UPDATE eventope.zona_evento SET precio = 0 WHERE id_zona = 1;               -- ERROR esperado
-- 
RESET ROLE;

-- P.4 u_organiza: gestiona eventos, no ve clientes
SET ROLE u_organiza;
UPDATE eventope.evento_cultural SET aforo = aforo WHERE id_evento = 1;      -- OK (UPDATE 1)
SELECT * FROM eventope.cliente LIMIT 1;                                     -- ERROR esperado
-- 
RESET ROLE;