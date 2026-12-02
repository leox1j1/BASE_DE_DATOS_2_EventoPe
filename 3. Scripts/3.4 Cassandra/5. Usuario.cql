-- 5. Usuario.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: autenticación, roles y mínimo privilegio.
--
-- Autenticación activa desde el arranque (docker-compose.yml): PasswordAuthenticator
-- (usuario + contraseña) y CassandraAuthorizer (GRANT/REVOKE). En Cassandra usuarios y
-- roles son lo mismo: un ROLE con LOGIN = true es un usuario.
--
-- | Rol (sin login)  | Permisos                                                          | Usuario           |
-- |------------------|-------------------------------------------------------------------|-------------------|
-- | rol_app_puerta   | leer/escribir qr_tokens_activos; escribir accesos, escaneos y     | u_puerta_cass     |
-- |                  | alertas; leer accesos_por_entrada (¿ya ingresó?)                   | (app de puerta)   |
-- | rol_app_ventas   | escribir ventas_por_hora_evento y entradas_por_cliente; leer      | u_ventas_cass     |
-- |                  | entradas_por_cliente                                              | (backend compras) |
-- | rol_analista     | solo lectura de todo el keyspace + ejecutar sus funciones        | u_analista_cass   |
-- | (superusuario)   | administración completa                                           | u_admin_cass      |
-- Nombres distintos a los de PostgreSQL, Oracle y MongoDB.
-- El superusuario por defecto "cassandra" (contraseña pública) se DESACTIVA al final.
--
-- ===========================================================================
-- PARTE A. Crear los 4 usuarios (las contraseñas NO quedan en el repo)
-- Abrir cqlsh interactivo:   docker exec -it cass1 cqlsh -u cassandra -p cassandra
-- y pegar estas 4 líneas cambiando cada <PASSWORD_...> por una clave propia:
--   CREATE ROLE IF NOT EXISTS u_admin_cass    WITH PASSWORD = '<PASSWORD_ADMIN_CASS>'    AND LOGIN = true AND SUPERUSER = true;
--   CREATE ROLE IF NOT EXISTS u_puerta_cass   WITH PASSWORD = '<PASSWORD_PUERTA_CASS>'   AND LOGIN = true;
--   CREATE ROLE IF NOT EXISTS u_ventas_cass   WITH PASSWORD = '<PASSWORD_VENTAS_CASS>'   AND LOGIN = true;
--   CREATE ROLE IF NOT EXISTS u_analista_cass WITH PASSWORD = '<PASSWORD_ANALISTA_CASS>' AND LOGIN = true;
-- Salir con: exit
-- ===========================================================================
--
-- PARTE B. Roles, permisos y replicación de las credenciales. Ejecutar ESTE archivo:
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/5. Usuario.cql"
-- ===========================================================================

-- B.1 Las credenciales viven en el keyspace system_auth: se replican en los 2 nodos
--     (si un nodo cae, se puede seguir iniciando sesión en el otro)
ALTER KEYSPACE system_auth WITH replication = {'class': 'NetworkTopologyStrategy', 'dc_lima': 2};
-- luego, en PowerShell (copia completa de las credenciales al nodo 2):
--   docker exec cass1 nodetool repair -full system_auth
-- >>> CAPTURA: 06_repair_system_auth.png   ("Repair completed successfully")

-- B.2 Roles de grupo (sin login)
CREATE ROLE IF NOT EXISTS rol_app_puerta WITH LOGIN = false;
CREATE ROLE IF NOT EXISTS rol_app_ventas WITH LOGIN = false;
CREATE ROLE IF NOT EXISTS rol_analista   WITH LOGIN = false;

-- B.3 Permisos por tabla (mínimo privilegio). MODIFY = INSERT/UPDATE/DELETE/TRUNCATE
GRANT SELECT ON TABLE eventope_qr.qr_tokens_activos         TO rol_app_puerta;
GRANT MODIFY ON TABLE eventope_qr.qr_tokens_activos         TO rol_app_puerta;
GRANT SELECT ON TABLE eventope_qr.accesos_por_entrada       TO rol_app_puerta;
GRANT MODIFY ON TABLE eventope_qr.accesos_por_entrada       TO rol_app_puerta;
GRANT MODIFY ON TABLE eventope_qr.accesos_por_evento_dia    TO rol_app_puerta;
GRANT MODIFY ON TABLE eventope_qr.escaneos_por_puerta       TO rol_app_puerta;
GRANT MODIFY ON TABLE eventope_qr.alertas_fraude_por_evento TO rol_app_puerta;

GRANT MODIFY ON TABLE eventope_qr.ventas_por_hora_evento    TO rol_app_ventas;
GRANT SELECT ON TABLE eventope_qr.entradas_por_cliente      TO rol_app_ventas;
GRANT MODIFY ON TABLE eventope_qr.entradas_por_cliente      TO rol_app_ventas;

GRANT SELECT  ON KEYSPACE eventope_qr                       TO rol_analista;
GRANT EXECUTE ON ALL FUNCTIONS IN KEYSPACE eventope_qr      TO rol_analista;

-- B.4 Asignar cada rol a su usuario (los usuarios de la PARTE A deben existir antes).
-- Si el archivo se ejecuta por 2.a vez, estas 3 líneas avisan "... is a member of ...":
-- es normal, el rol ya estaba asignado (los demás GRANT sí se pueden repetir sin error).
GRANT rol_app_puerta TO u_puerta_cass;
GRANT rol_app_ventas TO u_ventas_cass;
GRANT rol_analista   TO u_analista_cass;

-- B.5 Verificación
LIST ROLES;
-- >>> CAPTURA: 06_roles.png
LIST ALL PERMISSIONS OF rol_app_puerta;
LIST ALL PERMISSIONS OF rol_analista;
-- >>> CAPTURA: 06_permisos.png

-- ===========================================================================
-- PARTE C. Pruebas (PowerShell). Sin -p, cqlsh PIDE la contraseña (no queda en el historial)
-- ===========================================================================
-- C.1 La app de puerta PUEDE validar un QR... (debe mostrar 1 fila)
--   docker exec -it cass1 cqlsh -u u_puerta_cass -e "SELECT id_entrada, usado FROM eventope_qr.qr_tokens_activos LIMIT 1"
-- ...pero NO puede ver las ventas (Unauthorized ... has no SELECT permission)
--   docker exec -it cass1 cqlsh -u u_puerta_cass -e "SELECT * FROM eventope_qr.ventas_por_hora_evento LIMIT 1"
-- >>> CAPTURA: 06_puerta_permitido_denegado.png
--
-- C.2 El analista PUEDE leer y usar el agregado...
--   docker exec -it cass1 cqlsh -u u_analista_cass -e "SELECT eventope_qr.agg_resumen_puerta(resultado) FROM eventope_qr.escaneos_por_puerta WHERE id_evento = 7 AND puerta = 'PUERTA_VIP'"
-- ...pero NO puede escribir (Unauthorized ... has no MODIFY permission)
--   docker exec -it cass1 cqlsh -u u_analista_cass -e "DELETE FROM eventope_qr.qr_tokens_activos WHERE codigo_qr = a0e0b0c0-0040-4000-8000-000000000040"
-- >>> CAPTURA: 06_analista_permitido_denegado.png
--
-- C.3 Contraseña incorrecta -> AuthenticationFailed
--   docker exec -it cass1 cqlsh -u u_ventas_cass -p clave_falsa -e "SELECT now() FROM system.local"
-- >>> CAPTURA: 06_login_fallido.png
--
-- ===========================================================================
-- PARTE D. Desactivar el superusuario por defecto "cassandra" (su contraseña es pública)
-- ===========================================================================
-- Entrar como el nuevo administrador (pide la clave de u_admin_cass):
--   docker exec -it cass1 cqlsh -u u_admin_cass -e "ALTER ROLE cassandra WITH SUPERUSER = false AND LOGIN = false; LIST ROLES;"
-- Comprobar que "cassandra" ya no entra (AuthenticationFailed ... is not permitted to log in):
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -e "SELECT now() FROM system.local"
-- >>> CAPTURA: 06_cassandra_desactivado.png
--
-- DESDE AQUÍ todos los scripts se ejecutan con:  docker exec -it cass1 cqlsh -u u_admin_cass -f "/scripts/<archivo>"
-- (pide la contraseña), y DbGate se conecta con u_admin_cass.
-- ===========================================================================
