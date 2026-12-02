-- 1_Consultas_SQL.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Williams | Propósito: consultas de NEGOCIO del área de finanzas (comisiones, liquidaciones,
-- reembolsos y control interno). Técnicas: ROLLUP, PIVOT, funciones de ventana (RANK), LISTAGG,
-- NOT EXISTS y EXPLAIN PLAN con DBMS_XPLAN para comprobar el uso de índices.
--
-- DÓNDE EJECUTAR: SQL Developer, conexión "eventope_owner" (o u_auditor_fin anteponiendo "eventope."
-- a cada tabla). Ejecutar con F5 (script) bloque por bloque y tomar la captura indicada.

-- O1. Comisión cobrada por plan (3 %, 4 %, 5 %) y trimestre, con subtotales (ROLLUP)
SELECT cc.nombre_plan,
       cc.porcentaje,
       TO_CHAR(c.fecha_emision, 'YYYY') || '-T' || TO_CHAR(c.fecha_emision, 'Q') AS trimestre,
       COUNT(*)                AS comprobantes,
       SUM(c.monto_total)      AS ventas,
       SUM(c.monto_comision)   AS comision
FROM comprobante_pago c
JOIN comision_config cc ON cc.id_comision = c.id_comision
WHERE c.estado = 'EMITIDO'
GROUP BY ROLLUP ((cc.nombre_plan, cc.porcentaje),
                 TO_CHAR(c.fecha_emision, 'YYYY') || '-T' || TO_CHAR(c.fecha_emision, 'Q'))
ORDER BY cc.nombre_plan NULLS LAST, trimestre NULLS LAST;
-- (fila con trimestre vacío = subtotal del plan; última fila = total general)
-- en: 10_o1_comision_plan_trimestre.png

-- O2. Reembolsos: monto por motivo y estado (PIVOT convierte los estados en columnas)
SELECT *
FROM (SELECT motivo, estado, monto FROM reembolso)
PIVOT (SUM(monto) FOR estado IN ('SOLICITADO' AS solicitado, 'APROBADO' AS aprobado,
                                 'RECHAZADO'  AS rechazado,  'PAGADO'   AS pagado))
ORDER BY motivo;
-- en: 10_o2_reembolsos_pivot.png

-- O3. Ranking de organizadores por monto neto liquidado y sus eventos (RANK + LISTAGG)
SELECT l.id_organizador_ref                                   AS organizador,
       COUNT(*)                                               AS eventos_liquidados,
       SUM(l.monto_bruto)                                     AS bruto,
       SUM(l.monto_comision)                                  AS comision,
       SUM(l.monto_neto)                                      AS neto,
       RANK() OVER (ORDER BY SUM(l.monto_neto) DESC)          AS puesto,
       LISTAGG(l.id_evento_ref, ', ') WITHIN GROUP (ORDER BY l.id_evento_ref) AS eventos
FROM liquidacion_organizador l
GROUP BY l.id_organizador_ref
ORDER BY puesto;
-- en: 10_o3_ranking_organizadores_a.png y 10_o3_ranking_organizadores_b.png

-- O4. Dinero pendiente: eventos con ventas EMITIDAS que todavía NO tienen liquidación
SELECT c.id_evento_ref                AS evento,
       COUNT(*)                       AS comprobantes,
       SUM(c.monto_total)             AS cobrado,
       SUM(c.monto_comision)          AS comision,
       SUM(c.monto_total) - SUM(c.monto_comision) AS neto_por_pagar
FROM comprobante_pago c
WHERE c.estado = 'EMITIDO'
  AND NOT EXISTS (SELECT 1 FROM liquidacion_organizador l WHERE l.id_evento_ref = c.id_evento_ref)
GROUP BY c.id_evento_ref
ORDER BY c.id_evento_ref;
-- (eventos PROGRAMADOS aún no realizados, y los CANCELADOS, que se reembolsan en vez de liquidarse)
-- en: 10_o4_pendiente_liquidar.png

-- O5. Control interno: qué hizo cada usuario de finanzas según la bitácora (auditoria_operacion)
SELECT r.nombre                                         AS rol,
       u.nombres                                        AS usuario,
       COUNT(a.id_auditoria)                            AS operaciones,
       SUM(CASE WHEN a.operacion = 'APROBAR' THEN 1 ELSE 0 END) AS aprobaciones,
       MAX(a.fecha_operacion)                           AS ultima_operacion
FROM usuario_interno u
JOIN rol r                      ON r.id_rol = u.id_rol
LEFT JOIN auditoria_operacion a ON a.id_usuario = u.id_usuario
GROUP BY r.nombre, u.nombres
ORDER BY operaciones DESC, r.nombre;
-- en: 10_o5_bitacora_por_usuario.png

-- O6. Optimización basada en costos: el optimizador usa el índice SOLO cuando conviene.
--     Primero se actualizan las estadísticas (los datos se recargaron), luego se comparan 2 planes:
--     a) comprobantes de UN cliente  -> ~2 de 576 filas (muy selectivo) -> idx_comprobante_cliente
--     b) comprobantes de UN evento   -> ~15 de 576 filas, pocos bloques -> leer la tabla es más barato
BEGIN
  DBMS_STATS.GATHER_TABLE_STATS(USER, 'COMPROBANTE_PAGO', cascade => TRUE);
END;
/

EXPLAIN PLAN SET STATEMENT_ID = 'o6_cliente' FOR
SELECT id_comprobante, serie, numero, monto_total FROM comprobante_pago WHERE id_cliente_ref = 8;

EXPLAIN PLAN SET STATEMENT_ID = 'o6_evento' FOR
SELECT id_comprobante, serie, numero, monto_total FROM comprobante_pago
WHERE id_evento_ref = 7 AND estado = 'EMITIDO';

SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'o6_cliente', 'TYPICAL'));
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY(NULL, 'o6_evento',  'TYPICAL'));
-- Esperado: a) INDEX RANGE SCAN de IDX_COMPROBANTE_CLIENTE (+ TABLE ACCESS BY INDEX ROWID);
--           b) TABLE ACCESS FULL de COMPROBANTE_PAGO con un costo bajo: con 576 filas la tabla ocupa
--              muy pocos bloques y el optimizador calcula que recorrerla cuesta menos que ir al índice.
-- La mejora con volumen real se midió en "3. Indices.sql" (tabla grande: Cost 580 -> 3).
-- en: 10_o6_plan_indice_a.png y 10_o6_plan_indice_b.png
