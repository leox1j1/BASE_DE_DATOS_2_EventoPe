-- 5. Usuario.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Leo | Propósito: perfil, roles y usuarios del área de finanzas con
-- MÍNIMO PRIVILEGIO sobre el esquema eventope.
--
-- Diseño (nombres distintos a los de PostgreSQL para no confundir motores):
--   Rol                    Usuario          Puede
--   rol_finanzas_admin     u_admin_fin      leer todo + EJECUTAR sp_liquidar_evento
--                                           (no toca tablas directamente: el procedimiento
--                                            corre con los permisos del dueño)
--   rol_finanzas_analista  u_analista_fin   emitir comprobantes y cambiar SOLO su estado
--   rol_tesoreria          u_tesorero       leer comprobantes; registrar/aprobar reembolsos
--   rol_auditoria_fin      u_auditor_fin    SOLO lectura de las 7 tablas
-- Nadie (salvo eventope) puede borrar filas: no se otorga DELETE a ningún rol.
--
-- Las contraseñas del repo son marcadores <PASSWORD_...>: reemplazarlas SOLO en la
-- hoja de SQL Developer al ejecutar, sin guardar el archivo con la clave real.
--
-- PARTE A: conexión "Oracle_Local" (SYSTEM), F5.
-- PARTE B: pruebas con cada usuario (ver instrucciones en la parte B).

-- =====================================================================
-- PARTE A (como SYSTEM)
-- =====================================================================

-- A.1 Perfil de seguridad: bloqueo por intentos fallidos, caducidad de clave
-- y máximo de sesiones simultáneas (equivale a CONNECTION LIMIT de PostgreSQL)
CREATE PROFILE prf_eventope_fin LIMIT
    FAILED_LOGIN_ATTEMPTS 5
    PASSWORD_LOCK_TIME    1/24        -- 1 hora bloqueado
    PASSWORD_LIFE_TIME    90
    SESSIONS_PER_USER     3
    IDLE_TIME             30;         -- minutos

-- A.2 Roles (agrupan permisos; a los usuarios se les da el rol, no permisos sueltos)
CREATE ROLE rol_finanzas_admin;
CREATE ROLE rol_finanzas_analista;
CREATE ROLE rol_tesoreria;
CREATE ROLE rol_auditoria_fin;

-- A.3 Permisos de cada rol sobre los objetos del esquema eventope
-- Admin de finanzas: consulta todo y liquida SOLO a través del procedimiento
GRANT SELECT ON eventope.rol                     TO rol_finanzas_admin;
GRANT SELECT ON eventope.usuario_interno         TO rol_finanzas_admin;
GRANT SELECT, INSERT, UPDATE ON eventope.comision_config TO rol_finanzas_admin;
GRANT SELECT ON eventope.liquidacion_organizador TO rol_finanzas_admin;
GRANT SELECT ON eventope.comprobante_pago        TO rol_finanzas_admin;
GRANT SELECT ON eventope.reembolso               TO rol_finanzas_admin;
GRANT SELECT ON eventope.auditoria_operacion     TO rol_finanzas_admin;
GRANT EXECUTE ON eventope.sp_liquidar_evento     TO rol_finanzas_admin;

-- Analista: emite comprobantes; de los existentes solo puede cambiar la columna estado
GRANT SELECT ON eventope.comision_config         TO rol_finanzas_analista;
GRANT SELECT, INSERT ON eventope.comprobante_pago TO rol_finanzas_analista;
GRANT UPDATE (estado) ON eventope.comprobante_pago TO rol_finanzas_analista;
GRANT INSERT ON eventope.auditoria_operacion     TO rol_finanzas_analista;

-- Tesorería: ve comprobantes; registra reembolsos y solo cambia su estado/aprobador
GRANT SELECT ON eventope.comprobante_pago        TO rol_tesoreria;
GRANT SELECT, INSERT ON eventope.reembolso       TO rol_tesoreria;
GRANT UPDATE (estado, id_usuario_aprueba) ON eventope.reembolso TO rol_tesoreria;
GRANT INSERT ON eventope.auditoria_operacion     TO rol_tesoreria;

-- Auditoría: solo lectura de las 7 tablas
GRANT SELECT ON eventope.rol                     TO rol_auditoria_fin;
GRANT SELECT ON eventope.usuario_interno         TO rol_auditoria_fin;
GRANT SELECT ON eventope.comision_config         TO rol_auditoria_fin;
GRANT SELECT ON eventope.liquidacion_organizador TO rol_auditoria_fin;
GRANT SELECT ON eventope.comprobante_pago        TO rol_auditoria_fin;
GRANT SELECT ON eventope.reembolso               TO rol_auditoria_fin;
GRANT SELECT ON eventope.auditoria_operacion     TO rol_auditoria_fin;

-- A.4 Usuarios (no crean objetos: sin cuota en ningún tablespace)
CREATE USER u_admin_fin    IDENTIFIED BY "<PASSWORD_U_ADMIN_FIN>"
    DEFAULT TABLESPACE ts_eventope QUOTA 0 ON ts_eventope PROFILE prf_eventope_fin;
CREATE USER u_analista_fin IDENTIFIED BY "<PASSWORD_U_ANALISTA_FIN>"
    DEFAULT TABLESPACE ts_eventope QUOTA 0 ON ts_eventope PROFILE prf_eventope_fin;
CREATE USER u_tesorero     IDENTIFIED BY "<PASSWORD_U_TESORERO>"
    DEFAULT TABLESPACE ts_eventope QUOTA 0 ON ts_eventope PROFILE prf_eventope_fin;
CREATE USER u_auditor_fin  IDENTIFIED BY "<PASSWORD_U_AUDITOR_FIN>"
    DEFAULT TABLESPACE ts_eventope QUOTA 0 ON ts_eventope PROFILE prf_eventope_fin;

-- A.5 Cada usuario recibe CREATE SESSION (poder conectarse) y UN rol
GRANT CREATE SESSION TO u_admin_fin, u_analista_fin, u_tesorero, u_auditor_fin;
GRANT rol_finanzas_admin    TO u_admin_fin;
GRANT rol_finanzas_analista TO u_analista_fin;
GRANT rol_tesoreria         TO u_tesorero;
GRANT rol_auditoria_fin     TO u_auditor_fin;

-- A.6 Verificación
SELECT username, account_status, profile, default_tablespace
FROM dba_users
WHERE username IN ('U_ADMIN_FIN','U_ANALISTA_FIN','U_TESORERO','U_AUDITOR_FIN')
ORDER BY username;

SELECT grantee, granted_role FROM dba_role_privs
WHERE grantee IN ('U_ADMIN_FIN','U_ANALISTA_FIN','U_TESORERO','U_AUDITOR_FIN')
ORDER BY grantee;
-- >>> CAPTURA: 06_usuarios_roles.png

SELECT grantee AS rol, table_name, privilege
FROM dba_tab_privs
WHERE owner = 'EVENTOPE' AND grantee LIKE 'ROL\_%' ESCAPE '\'
ORDER BY grantee, table_name, privilege;

SELECT grantee AS rol, table_name, column_name, privilege
FROM dba_col_privs
WHERE owner = 'EVENTOPE'
ORDER BY grantee, table_name;
-- >>> CAPTURA: 06_permisos_por_rol.png

-- =====================================================================
-- PARTE B. Pruebas de mínimo privilegio
-- En SQL Developer crear una conexión por usuario (igual que eventope_owner:
-- localhost, 1521, servicio FREEPDB1) y ejecutar cada bloque en SU conexión.
-- Los errores en rojo SON el resultado esperado.
-- =====================================================================

-- B.1 Conexión u_auditor_fin: lee, pero no puede modificar
SELECT COUNT(*) AS comprobantes FROM eventope.comprobante_pago;
SELECT COUNT(*) AS auditoria    FROM eventope.auditoria_operacion;
-- >>> CAPTURA: 06_auditor_lee.png
DELETE FROM eventope.reembolso WHERE id_reembolso = 1;
-- Esperado: ORA-01031: privilegios insuficientes
-- >>> CAPTURA: 06_auditor_denegado.png

-- B.2 Conexión u_analista_fin: puede anular (columna estado) pero NO cambiar montos
UPDATE eventope.comprobante_pago SET estado = 'ANULADO' WHERE id_comprobante = 1;
ROLLBACK;   -- solo era una prueba
-- >>> CAPTURA: 06_analista_update_ok.png
UPDATE eventope.comprobante_pago SET monto_total = 1 WHERE id_comprobante = 1;
-- Esperado: ORA-01031: privilegios insuficientes
-- >>> CAPTURA: 06_analista_denegado.png

-- B.3 Conexión u_tesorero: aprueba un reembolso, pero no ve liquidaciones
UPDATE eventope.reembolso SET estado = 'PAGADO', id_usuario_aprueba = 6
WHERE estado = 'APROBADO' AND ROWNUM = 1;
ROLLBACK;   -- solo era una prueba
-- >>> CAPTURA: 06_tesorero_update_ok.png
SELECT COUNT(*) FROM eventope.liquidacion_organizador;
-- Esperado: ORA-00942: la tabla o vista no existe (para él la tabla es invisible)
-- >>> CAPTURA: 06_tesorero_denegado.png

-- B.4 Conexión u_admin_fin: ejecuta el procedimiento, pero no puede tocar la tabla
-- directamente. (El evento 37 ya está liquidado: el ORA-20002 prueba que SÍ tiene
-- permiso de EJECUTAR y que la regla de negocio se aplica.)
SET SERVEROUTPUT ON
DECLARE
    v_id NUMBER;
BEGIN
    eventope.sp_liquidar_evento(37, 7, 1, v_id);
END;
/
-- >>> CAPTURA: 06_admin_ejecuta.png
DELETE FROM eventope.liquidacion_organizador WHERE id_evento_ref = 37;
-- Esperado: ORA-01031: privilegios insuficientes
-- >>> CAPTURA: 06_admin_denegado.png
