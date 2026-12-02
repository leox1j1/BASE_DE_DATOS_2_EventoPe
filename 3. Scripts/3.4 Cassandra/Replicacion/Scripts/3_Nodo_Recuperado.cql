-- 3_Nodo_Recuperado.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: el nodo caído vuelve y RECIBE lo que se escribió sin él
-- (hinted handoff = consistencia eventual).
--
-- ANTES (PowerShell):
--   docker start cass2
--   docker exec cass1 nodetool status eventope_qr        (repetir hasta ver los 2 en UN, ~1 min)
--   docker exec cass1 ls -l /var/lib/cassandra/hints     (el .hints ya NO está: se entregó a cass2)
-- Para PROBAR que cass2 tiene el dato, se apaga ahora el nodo 1 y se lee SOLO desde cass2:
--   docker stop cass1
-- >>> CAPTURA: 09_nodo2_recuperado.png
--
-- DÓNDE EJECUTAR (PowerShell): OJO, en cass2 (el único encendido)
--   docker exec -it cass2 cqlsh -u u_admin_cass -f "/scripts/Replicacion/Scripts/3_Nodo_Recuperado.cql"
-- (el inicio de sesión funciona porque system_auth también tiene RF=2, script 5)

USE eventope_qr;
CONSISTENCY ONE;
SELECT fecha_hora, puerta, resultado FROM accesos_por_entrada WHERE id_entrada = 40;
-- Esperado: aparece la fila de 18:45 que se escribió cuando cass2 estaba apagado
-- >>> CAPTURA: 09_dato_replicado_tarde.png

-- AL TERMINAR (PowerShell): volver a encender el nodo 1 y dejar el anillo completo
--   docker start cass1
--   docker exec cass2 nodetool status eventope_qr        (los 2 en UN)
-- (si algo quedara desigual, "nodetool repair -full eventope_qr" sincroniza las réplicas)
