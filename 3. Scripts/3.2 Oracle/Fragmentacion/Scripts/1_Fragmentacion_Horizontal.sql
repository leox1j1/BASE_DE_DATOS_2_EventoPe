-- 1_Fragmentacion_Horizontal.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Leo
-- CRITERIO: fragmentación horizontal por RANGO sobre auditoria_operacion.fecha_operacion
--   (un fragmento por trimestre + audit_max para fechas futuras).
-- JUSTIFICACIÓN: la bitácora es la tabla que más crece (cada venta, anulación,
--   reembolso y liquidación agrega filas). Los auditores consultan por periodo, así
--   que cada consulta lee solo el trimestre necesario; los trimestres cerrados se
--   pueden comprimir o archivar sin tocar el vigente. Es el mismo criterio que
--   transaccion_compra en PostgreSQL (consistencia del diseño distribuido).
-- Predicados (minitérminos) de cada fragmento:
--   audit_2026_q1: fecha <  2026-04-01
--   audit_2026_q2: 2026-04-01 <= fecha < 2026-07-01
--   audit_2026_q3: 2026-07-01 <= fecha < 2026-10-01
--   audit_2026_q4: 2026-10-01 <= fecha < 2027-01-01
--   audit_max    : fecha >= 2027-01-01
-- Completitud: toda fecha cae en algún fragmento (MAXVALUE). Disyunción: los rangos
-- no se solapan. Reconstrucción: la tabla auditoria_operacion = unión de fragmentos.
-- La creación de los fragmentos está en "2. Tablas.sql".
--
-- DÓNDE EJECUTAR: SQL Developer, conexión "eventope_owner", bloque por bloque.

SET TIMING ON

-- F.1 Definición de los fragmentos y su predicado (HIGH_VALUE = límite superior)
SELECT partition_position AS n, partition_name AS fragmento, high_value AS menor_que
FROM user_tab_partitions
WHERE table_name = 'AUDITORIA_OPERACION'
ORDER BY partition_position;
-- >>> CAPTURA: 07_frag_predicados.png

-- F.2 Distribución de filas por fragmento (lectura directa de cada partición)
SELECT 'audit_2026_q1' AS fragmento, COUNT(*) AS filas, MIN(fecha_operacion) AS desde, MAX(fecha_operacion) AS hasta FROM auditoria_operacion PARTITION (audit_2026_q1)
UNION ALL SELECT 'audit_2026_q2', COUNT(*), MIN(fecha_operacion), MAX(fecha_operacion) FROM auditoria_operacion PARTITION (audit_2026_q2)
UNION ALL SELECT 'audit_2026_q3', COUNT(*), MIN(fecha_operacion), MAX(fecha_operacion) FROM auditoria_operacion PARTITION (audit_2026_q3)
UNION ALL SELECT 'audit_2026_q4', COUNT(*), MIN(fecha_operacion), MAX(fecha_operacion) FROM auditoria_operacion PARTITION (audit_2026_q4)
UNION ALL SELECT 'audit_max',     COUNT(*), MIN(fecha_operacion), MAX(fecha_operacion) FROM auditoria_operacion PARTITION (audit_max)
UNION ALL SELECT 'TOTAL (tabla)', COUNT(*), MIN(fecha_operacion), MAX(fecha_operacion) FROM auditoria_operacion;
-- La suma de los fragmentos = TOTAL -> se cumple la reconstrucción.
-- >>> CAPTURA: 07_frag_distribucion.png

-- F.3 Poda de particiones (partition pruning): una consulta del 2.º trimestre
-- solo debe leer el fragmento 2 -> PARTITION RANGE SINGLE, Pstart = Pstop = 2
EXPLAIN PLAN FOR
SELECT COUNT(*) FROM auditoria_operacion
WHERE fecha_operacion >= DATE '2026-04-01' AND fecha_operacion < DATE '2026-07-01';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
-- >>> CAPTURA: 07_frag_pruning.png

-- F.4 Contraste: sin filtro de fecha se recorren TODOS los fragmentos
-- -> PARTITION RANGE ALL, Pstart = 1, Pstop = 5
EXPLAIN PLAN FOR
SELECT COUNT(*) FROM auditoria_operacion WHERE operacion = 'APROBAR';
SELECT * FROM TABLE(DBMS_XPLAN.DISPLAY);
-- >>> CAPTURA: 07_frag_sin_pruning.png

-- F.5 Consulta de negocio por periodo: operaciones por tipo en el 3.er trimestre
SELECT operacion, tabla_afectada, COUNT(*) AS cantidad
FROM auditoria_operacion
WHERE fecha_operacion >= DATE '2026-07-01' AND fecha_operacion < DATE '2026-10-01'
GROUP BY operacion, tabla_afectada
ORDER BY cantidad DESC;
-- >>> CAPTURA: 07_frag_consulta_negocio.png

-- F.6 Mantenimiento: llega 2027 -> se crea el fragmento del 1.er trimestre
-- dividiendo audit_max (sin detener la tabla; los índices se actualizan solos)
ALTER TABLE auditoria_operacion
  SPLIT PARTITION audit_max AT (DATE '2027-04-01')
  INTO (PARTITION audit_2027_q1, PARTITION audit_max)
  UPDATE INDEXES;

SELECT partition_position AS n, partition_name AS fragmento, high_value AS menor_que
FROM user_tab_partitions
WHERE table_name = 'AUDITORIA_OPERACION'
ORDER BY partition_position;
-- >>> CAPTURA: 07_frag_split.png

-- F.7 El índice LOCAL creado en "3. Indices.sql" también está fragmentado:
-- un sub-índice por fragmento de la tabla (incluido el nuevo audit_2027_q1)
SELECT index_name, partition_name, status
FROM user_ind_partitions
WHERE index_name = 'IDX_AUDIT_FECHA_USUARIO'
ORDER BY partition_position;
-- >>> CAPTURA: 07_frag_indice_local.png
