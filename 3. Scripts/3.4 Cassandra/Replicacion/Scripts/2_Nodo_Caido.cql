-- 2_Nodo_Caido.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: qué pasa cuando se CAE una réplica.
--
-- ANTES (PowerShell): apagar el nodo 2 y comprobar que figura DN (Down/Normal)
--   docker stop cass2
--   docker exec cass1 nodetool status eventope_qr
-- >>> CAPTURA: 09_nodo2_caido.png
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra"):
--   docker exec -it cass1 cqlsh -u u_admin_cass -f "/scripts/Replicacion/Scripts/2_Nodo_Caido.cql"

USE eventope_qr;

-- 1) Con ALL se exigen las 2 réplicas -> falla (NoHostAvailable / Unavailable)
CONSISTENCY ALL;
SELECT COUNT(*) FROM accesos_por_evento_dia WHERE id_evento = 7 AND fecha = '2026-03-29';
-- >>> CAPTURA: 09_all_falla.png

-- 2) Con ONE basta la réplica viva -> la puerta del concierto SIGUE FUNCIONANDO
CONSISTENCY ONE;
SELECT COUNT(*) AS ingresos_evento7 FROM accesos_por_evento_dia WHERE id_evento = 7 AND fecha = '2026-03-29';

-- 3) Escritura con ONE mientras cass2 está caído: se confirma con 1 réplica y el
--    coordinador guarda un "hint" para cass2 (se lo dará cuando vuelva)
INSERT INTO accesos_por_entrada (id_entrada, fecha_hora, id_evento, puerta, resultado)
VALUES (40, '2026-12-18 18:45:00-0500', 40, 'PUERTA_GENERAL', 'RECHAZADO');
SELECT fecha_hora, puerta, resultado FROM accesos_por_entrada WHERE id_entrada = 40;
-- >>> CAPTURA: 09_one_funciona.png   (3 filas: la de 18:45 se escribió con el nodo 2 caído)

-- DESPUÉS (PowerShell): el hint guardado para el nodo caído. Esperar ~15 s (los hints se
-- pasan a disco cada 10 s) y listar la carpeta de hints de cass1:
--   Start-Sleep 15; docker exec cass1 ls -l /var/lib/cassandra/hints
--   docker exec cass1 nodetool status eventope_qr
-- El archivo .hints empieza con el "Host ID" de cass2 (el de la fila DN del status).
-- >>> CAPTURA: 09_hints_pendientes.png
-- Seguir con 3_Nodo_Recuperado.cql
