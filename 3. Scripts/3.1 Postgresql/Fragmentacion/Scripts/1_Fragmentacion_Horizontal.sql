-- 1_Fragmentacion_Horizontal.sql | EventoPe | PostgreSQL
-- CRITERIO: fragmentación horizontal por RANGO sobre transaccion_compra.fecha (trimestral).
-- JUSTIFICACIÓN: es la tabla de mayor crecimiento; consultar por fecha solo toca el trimestre
--   necesario y los trimestres antiguos se pueden archivar sin tocar los vigentes.
-- NOTA: la PK incluye la columna de partición (id_transaccion, fecha), requisito de PostgreSQL.
-- La creación de los fragmentos está en "2. Tablas.sql".

-- F.1 Definición de fragmentos y sus predicados
SELECT c.relname AS fragmento, pg_get_expr(c.relpartbound, c.oid) AS predicado
FROM pg_inherits i
JOIN pg_class c ON c.oid = i.inhrelid
JOIN pg_class p ON p.oid = i.inhparent
WHERE p.relname = 'transaccion_compra'
ORDER BY c.relname; 

-- F.2 Distribución de filas por fragmento
SELECT tableoid::regclass AS fragmento, COUNT(*) AS filas,
       MIN(fecha) AS desde, MAX(fecha) AS hasta
FROM eventope.transaccion_compra
GROUP BY 1 ORDER BY 1;

-- F.3 Poda de particiones: una consulta del 2.º trimestre solo debe leer compras_2026_q2
EXPLAIN (ANALYZE, COSTS OFF)
SELECT COUNT(*) FROM eventope.transaccion_compra
WHERE fecha >= '2026-04-01' AND fecha < '2026-07-01';