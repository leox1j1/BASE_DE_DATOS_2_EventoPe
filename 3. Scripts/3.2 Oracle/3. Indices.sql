-- 3. Indices.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Leo | Propósito: (A) demostrar con EXPLAIN PLAN y tiempos cuánto mejora
-- una consulta con índice, usando una tabla de prueba grande (500 000 filas);
-- (B) crear los índices reales del esquema, cada uno justificado.
--
-- DÓNDE EJECUTAR: SQL Developer, conexión "eventope_owner".
-- Ejecutar BLOQUE POR BLOQUE (seleccionar el bloque y F5), no todo de golpe,
-- para tomar cada captura con su resultado a la vista.
-- Nota: el usuario eventope no tiene acceso a V$ (mínimo privilegio), por eso
-- se usa EXPLAIN PLAN + DBMS_XPLAN.DISPLAY y SET TIMING ON en vez de AUTOTRACE.

SET TIMING ON

-- =====================================================================
-- PARTE A. Prueba de rendimiento (tabla temporal de 500 000 filas)
-- =====================================================================

-- A.1 Tabla de prueba con la misma forma que comprobante_pago
CREATE TABLE prueba_comprobante (
    id_comprobante  NUMBER(10)   PRIMARY KEY,
    id_cliente_ref  NUMBER(8)    NOT NULL,
    id_evento_ref   NUMBER(8)    NOT NULL,
    monto_total     NUMBER(12,2) NOT NULL,
    fecha_emision   DATE         NOT NULL
);

-- 1000 x 500 = 500 000 filas (dos generadores pequeños cruzados: menos memoria)
INSERT /*+ APPEND */ INTO prueba_comprobante
SELECT (a.n - 1) * 500 + b.n,
       MOD(((a.n - 1) * 500 + b.n) * 7, 50000) + 1,     -- 50 000 clientes distintos
       MOD((a.n - 1) * 500 + b.n, 40) + 1,
       ROUND(40 + MOD(((a.n - 1) * 500 + b.n) * 13, 440), 2),
       DATE '2026-01-01' + MOD((a.n - 1) * 500 + b.n, 330)
FROM (SELECT LEVEL AS n FROM dual CONNECT BY LEVEL <= 1000) a
CROSS JOIN (SELECT LEVEL AS n FROM dual CONNECT BY LEVEL <= 500) b;
COMMIT;

BEGIN
  DBMS_STATS.GATHER_TABLE_STATS(USER, 'PRUEBA_COMPROBANTE');
END;
/

SELECT COUNT(*) AS filas FROM prueba_comprobante;

-- A.2 ANTES: historial de compras de un cliente (sin índice)
EXPLAIN PLAN FOR
SELECT COUNT(*), SUM(monto_total) FROM prueba_comprobante WHERE id_cliente_ref = 12345;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
-- Esperado: TABLE ACCESS FULL (lee las 500 000 filas)
-- >>> CAPTURA: 04_plan_antes.png

SELECT COUNT(*), SUM(monto_total) FROM prueba_comprobante WHERE id_cliente_ref = 12345;
SELECT COUNT(*), SUM(monto_total) FROM prueba_comprobante WHERE id_cliente_ref = 12345;
-- (se ejecuta 2 veces: anotar el tiempo de la 2.ª, con la caché ya caliente)
-- >>> CAPTURA: 04_indice_antes.png  (tiempos "Transcurrido")

-- A.3 Crear índice compuesto (cliente + monto): la consulta se responde
-- solo con el índice, sin tocar la tabla (índice "cubriente")
CREATE INDEX idx_prueba_cliente ON prueba_comprobante (id_cliente_ref, monto_total);

-- A.4 DESPUÉS: misma consulta
EXPLAIN PLAN FOR
SELECT COUNT(*), SUM(monto_total) FROM prueba_comprobante WHERE id_cliente_ref = 12345;
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
-- Esperado: INDEX RANGE SCAN sobre IDX_PRUEBA_CLIENTE (Cost mucho menor)
-- >>> CAPTURA: 04_plan_despues.png

SELECT COUNT(*), SUM(monto_total) FROM prueba_comprobante WHERE id_cliente_ref = 12345;
SELECT COUNT(*), SUM(monto_total) FROM prueba_comprobante WHERE id_cliente_ref = 12345;
-- >>> CAPTURA: 04_indice_despues.png  (tiempos "Transcurrido")
-- Anotar: Cost antes / Cost después y tiempo antes / tiempo después (para el informe).
-- RESULTADO REAL (01/12/2026, 2.ª ejecución): sin índice 0.008 s -> con índice 0.001 s
-- (~8x; 1.ª ejecución 0.039 s -> 0.003 s, ~13x). Ambas devuelven 10 filas / S/ 2360.
-- Plan: TABLE ACCESS FULL Cost 580 -> INDEX RANGE SCAN (IDX_PRUEBA_CLIENTE) Cost 3
-- (~193x menos costo estimado; el filtro pasa de "filter" a "access" por índice).

-- A.5 Limpiar la tabla de prueba
DROP TABLE prueba_comprobante PURGE;

-- =====================================================================
-- PARTE B. Índices reales del esquema EventoPe
-- (Oracle ya crea índice automático para cada PRIMARY KEY y UNIQUE,
--  p. ej. uk_comprobante_trans sobre id_transaccion_ref; no se repiten.)
-- =====================================================================

-- B.1 Liquidar un evento = sumar sus comprobantes EMITIDOS (lo usa el procedimiento 4.)
CREATE INDEX idx_comprobante_evento  ON comprobante_pago (id_evento_ref, estado);

-- B.2 Historial de comprobantes de un cliente (atención en soporte)
CREATE INDEX idx_comprobante_cliente ON comprobante_pago (id_cliente_ref);

-- B.3 Llaves foráneas sin índice: evita bloqueos de tabla completa al borrar/
-- actualizar el padre y acelera los JOIN hijo-padre
CREATE INDEX idx_reembolso_comprobante ON reembolso (id_comprobante);
CREATE INDEX idx_usuario_rol           ON usuario_interno (id_rol);

-- B.4 Liquidaciones de un organizador (reporte de pagos a la productora)
CREATE INDEX idx_liq_organizador ON liquidacion_organizador (id_organizador_ref);

-- B.5 Bitácora: índice LOCAL = un sub-índice por partición trimestral, así la
-- consulta por rango de fechas solo recorre el fragmento que le toca
CREATE INDEX idx_audit_fecha_usuario ON auditoria_operacion (fecha_operacion, id_usuario) LOCAL;

-- B.6 Verificación
SELECT index_name, table_name, uniqueness, partitioned
FROM user_indexes
WHERE index_name LIKE 'IDX%'
ORDER BY table_name, index_name;
-- >>> CAPTURA: 04_indices_creados.png

-- B.7 Uso real: plan de la consulta que usará el procedimiento.
-- Con estadísticas al día debería usar IDX_COMPROBANTE_EVENTO. Si sale
-- TABLE ACCESS FULL no es error: con solo 576 filas a veces Oracle prefiere leer
-- toda la tabla (es más barato); el beneficio real se vio en la PARTE A.
BEGIN
  DBMS_STATS.GATHER_SCHEMA_STATS(USER);
END;
/
EXPLAIN PLAN FOR
SELECT SUM(monto_total), SUM(monto_comision)
FROM comprobante_pago
WHERE id_evento_ref = 37 AND estado = 'EMITIDO';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
-- >>> CAPTURA: 04_indice_uso_real.png
-- RESULTADO REAL: TABLE ACCESS FULL, Cost 5 (576 filas: leer todo es más barato).
