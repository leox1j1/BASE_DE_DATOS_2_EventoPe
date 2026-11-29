-- 3. Indices.sql | EventoPe | PostgreSQL
SET search_path TO eventope;

-- ============================================================
-- PARTE A: PRUEBA DE RENDIMIENTO (antes / después)
-- Se usa una tabla temporal de 500,000 filas porque con el
-- volumen real (800 filas) PostgreSQL prefiere leer toda la tabla.
-- ============================================================

-- A.1 Crear tabla de prueba (sin índice)
CREATE TABLE entrada_prueba AS
SELECT g AS id_entrada,
       (g % 120) + 1 AS id_zona,
       'EVP-' || lpad(g::text, 7, '0') AS codigo_entrada
FROM generate_series(1, 500000) AS g;

ANALYZE entrada_prueba;

-- A.2 ANTES: se espera "Seq Scan" y un tiempo alto
EXPLAIN ANALYZE
SELECT COUNT(*) FROM entrada_prueba WHERE id_zona = 45;

-- A.3 Crear el índice
CREATE INDEX idx_prueba_zona ON entrada_prueba (id_zona);
ANALYZE entrada_prueba;

-- A.4 DESPUÉS: se espera "Index Only Scan" o "Bitmap Index Scan" y un tiempo menor
EXPLAIN ANALYZE
SELECT COUNT(*) FROM entrada_prueba WHERE id_zona = 45;

-- A.5 Limpiar la tabla de prueba
DROP TABLE entrada_prueba;

-- ============================================================
-- PARTE B: ÍNDICES DEFINITIVOS DEL PROYECTO
-- (las llaves primarias y los campos UNIQUE ya tienen índice automático)
-- ============================================================
CREATE INDEX idx_evento_organizador ON evento_cultural (id_organizador);
CREATE INDEX idx_evento_fecha       ON evento_cultural (fecha_hora);
CREATE INDEX idx_zona_evento        ON zona_evento (id_evento);
CREATE INDEX idx_trans_cliente      ON transaccion_compra (id_cliente);
CREATE INDEX idx_entrada_zona       ON entrada_digital (id_zona);
CREATE INDEX idx_entrada_trans      ON entrada_digital (id_transaccion, fecha_compra);

-- Verificación de índices creados
SELECT tablename, indexname
FROM pg_indexes
WHERE schemaname = 'eventope'
ORDER BY tablename, indexname;

-- ============================================================
-- JUSTIFICACIÓN TÉCNICA
-- idx_evento_organizador : acelera "eventos de un organizador" y el JOIN organizador-evento.
-- idx_evento_fecha       : acelera la búsqueda de eventos por rango de fecha (cartelera).
-- idx_zona_evento        : acelera "zonas de un evento", consulta frecuente al comprar.
-- idx_trans_cliente      : acelera el historial de compras de un cliente.
-- idx_entrada_zona       : acelera el conteo de entradas vendidas por zona (control de aforo).
-- idx_entrada_trans      : acelera "entradas de una compra" y valida la FK compuesta.
-- Prueba de rendimiento: ver evidencias 04_indice_antes y 04_indice_despues.
-- ============================================================