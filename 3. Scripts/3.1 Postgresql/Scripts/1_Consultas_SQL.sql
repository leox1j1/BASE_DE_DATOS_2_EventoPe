-- 1_Consultas_SQL.sql | EventoPe | PostgreSQL 18
-- Autor: Leo | Propósito: consultas de NEGOCIO sobre el núcleo transaccional, escritas para usar los
-- índices de "3. Indices.sql" y la partición por trimestre de transaccion_compra.
-- Técnicas: JOIN de 4 tablas, CTE, funciones de ventana (RANK, SUM OVER), ROLLUP, HAVING,
-- poda de particiones y EXPLAIN ANALYZE.
--
-- DÓNDE EJECUTAR: pgAdmin, base "eventope" (usuario postgres o u_auditor: todas son de solo lectura).
-- Ejecutar consulta por consulta (seleccionar el bloque y F5) y tomar la captura indicada.
SET search_path TO eventope;

-- C1. Ranking de eventos por ingresos (ventas no anuladas) y su ocupación del aforo
SELECT e.id_evento, e.nombre, e.estado,
       COUNT(en.id_entrada)                                   AS entradas,
       SUM(z.precio)                                          AS ingresos,
       ROUND(100.0 * COUNT(en.id_entrada) / e.aforo, 1)      AS pct_aforo,
       RANK() OVER (ORDER BY SUM(z.precio) DESC)              AS puesto
FROM evento_cultural e
JOIN zona_evento z         ON z.id_evento = e.id_evento
JOIN entrada_digital en    ON en.id_zona = z.id_zona
JOIN transaccion_compra t  ON t.id_transaccion = en.id_transaccion AND t.fecha = en.fecha_compra
WHERE t.estado <> 'ANULADA'
GROUP BY e.id_evento, e.nombre, e.estado, e.aforo
ORDER BY puesto
LIMIT 10;
-- >>> CAPTURA: 10_c1_ranking_eventos.png

-- C2. Eventos que aún se venden (PROGRAMADO): cupo vendido y libre por zona
SELECT e.id_evento, e.nombre, z.nombre AS zona, z.precio, z.capacidad,
       COUNT(en.id_entrada)                        AS vendidas,
       z.capacidad - COUNT(en.id_entrada)          AS libres,
       ROUND(100.0 * COUNT(en.id_entrada) / z.capacidad, 1) AS pct_vendido
FROM evento_cultural e
JOIN zona_evento z           ON z.id_evento = e.id_evento
LEFT JOIN entrada_digital en ON en.id_zona = z.id_zona AND en.estado <> 'ANULADA'
WHERE e.estado = 'PROGRAMADO'
GROUP BY e.id_evento, e.nombre, z.id_zona, z.nombre, z.precio, z.capacidad
ORDER BY e.id_evento, z.precio;
-- >>> CAPTURA: 10_c2_cupos_programados.png

-- C3. Clientes que más gastan (CTE + ventana): gasto, compras y su peso en el total
WITH gasto AS (
  SELECT t.id_cliente, COUNT(*) AS compras, SUM(t.monto_total) AS total
  FROM transaccion_compra t
  WHERE t.estado = 'PAGADA'
  GROUP BY t.id_cliente
)
SELECT c.id_cliente, c.nombres || ' ' || c.apellidos AS cliente, g.compras, g.total,
       ROUND(100 * g.total / SUM(g.total) OVER (), 2) AS pct_del_total,
       DENSE_RANK() OVER (ORDER BY g.total DESC)      AS puesto
FROM gasto g JOIN cliente c ON c.id_cliente = g.id_cliente
ORDER BY puesto, c.id_cliente
LIMIT 10;
-- >>> CAPTURA: 10_c3_mejores_clientes.png

-- C4. Ventas por trimestre y método de pago con subtotales (ROLLUP). tableoid muestra el fragmento.
SELECT t.tableoid::regclass AS fragmento, t.metodo_pago,
       COUNT(*) AS compras, SUM(t.monto_total) AS ventas, SUM(t.comision) AS comision
FROM transaccion_compra t
WHERE t.estado = 'PAGADA'
GROUP BY ROLLUP (t.tableoid::regclass, t.metodo_pago)
ORDER BY 1, 2;
-- (las filas con método vacío son el subtotal del trimestre; la última, el total general)
-- >>> CAPTURA: 10_c4_ventas_trimestre.png

-- C5. Comisión de EventoPe por organizador (3 % a 5 % de las ventas pagadas)
SELECT o.razon_social, COUNT(DISTINCT e.id_evento) AS eventos, SUM(t.monto_total) AS ventas,
       SUM(t.comision) AS comision, ROUND(100 * SUM(t.comision) / SUM(t.monto_total), 2) AS pct_comision
FROM organizador o
JOIN evento_cultural e   ON e.id_organizador = o.id_organizador
JOIN zona_evento z       ON z.id_evento = e.id_evento
JOIN (SELECT DISTINCT id_transaccion, fecha_compra, id_zona FROM entrada_digital) en ON en.id_zona = z.id_zona
JOIN transaccion_compra t ON t.id_transaccion = en.id_transaccion AND t.fecha = en.fecha_compra
WHERE t.estado = 'PAGADA'
GROUP BY o.razon_social
ORDER BY comision DESC;
-- >>> CAPTURA: 10_c5_comision_organizador.png

-- C6. Anti-reventa: clientes con muchas entradas para un MISMO evento (posibles revendedores)
SELECT t.id_cliente, z.id_evento, COUNT(*) AS entradas, COUNT(DISTINCT t.id_transaccion) AS compras
FROM entrada_digital en
JOIN zona_evento z        ON z.id_zona = en.id_zona
JOIN transaccion_compra t ON t.id_transaccion = en.id_transaccion AND t.fecha = en.fecha_compra
WHERE en.estado <> 'ANULADA'
GROUP BY t.id_cliente, z.id_evento
HAVING COUNT(*) >= 2
ORDER BY entradas DESC, compras DESC, t.id_cliente
LIMIT 15;
-- En los datos de prueba nadie supera 2 entradas por evento (ningún revendedor); en producción el
-- umbral sería mayor y sp_comprar_entrada además limita a 6 entradas por compra.
-- >>> CAPTURA: 10_c6_anti_reventa.png

-- C7. Optimización: "mis compras" de un cliente usa los índices idx_trans_cliente e idx_entrada_trans,
--     y el filtro por fecha solo lee el trimestre necesario (poda de particiones)
EXPLAIN (ANALYZE, COSTS OFF)
SELECT t.id_transaccion, t.fecha, en.codigo_entrada, en.estado
FROM transaccion_compra t
JOIN entrada_digital en ON en.id_transaccion = t.id_transaccion AND en.fecha_compra = t.fecha
WHERE t.id_cliente = 8 AND t.fecha >= '2026-01-01' AND t.fecha < '2026-04-01';
-- Esperado: solo aparece compras_2026_q1 (los otros 3 trimestres ni se leen = poda de particiones) y
-- "Index Scan using idx_entrada_trans" para unir las entradas. En compras_2026_q1 (~160 filas)
-- PostgreSQL elige Seq Scan porque leer 3 páginas es más barato que usar idx_trans_cliente; con
-- volumen real usaría el índice (la prueba de 500 000 filas de "3. Indices.sql" lo demuestra).
-- >>> CAPTURA: 10_c7_explain_indices_particion.png
