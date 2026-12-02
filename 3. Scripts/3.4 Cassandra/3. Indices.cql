-- 3. Indices.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: índices en Cassandra, con evidencia ANTES / DESPUÉS.
--
-- IDEA CLAVE: en Cassandra el "índice" principal es la CLAVE PRIMARIA. La clave de
-- partición dice en qué nodo está el dato (hash) y el clustering lo deja ordenado dentro
-- de la partición. Por eso las 7 tablas de "2. Tablas.cql" se diseñaron por consulta: cada
-- pregunta de la app usa su clave de partición y NO necesita índices extra.
-- Un índice secundario sirve para filtros OCASIONALES por una columna que no es clave.
-- Cassandra 5 trae SAI (Storage-Attached Index), el índice secundario recomendado.
--
-- PRUEBA con 2 tablas gemelas de 100 000 escaneos (mismos datos):
--   prueba_sin_indice : buscar por id_cliente (no es clave) es RECHAZADO; con
--                       ALLOW FILTERING recorre TODAS las filas.
--   prueba_con_sai    : misma búsqueda con índice SAI -> lee solo las filas que coinciden.
--   (el índice se crea ANTES de cargar, así ya está listo al consultar)
-- Se compara con TRACING ON: líneas "Read N live rows" y "Request complete" (microsegundos).
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra"):
--   docker exec cass1 python3 /scripts/datos/generar_prueba_indices.py
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/3. Indices.cql"
-- La salida es larga (TRACING muestra cada paso): las capturas se toman buscando los
-- títulos y la línea "Request complete" de cada consulta.

USE eventope_qr;

-- 3.1 Índices REALES del proyecto (filtros ocasionales DENTRO de una partición)
-- a) Alertas de un evento filtradas por tipo (QR_DUPLICADO / QR_EXPIRADO): el panel de
--    fraude del organizador las separa. La partición (id_evento) ya limita la búsqueda.
CREATE INDEX IF NOT EXISTS sai_alerta_tipo ON alertas_fraude_por_evento (tipo_alerta) USING 'sai';
-- b) Entradas de un cliente por estado (VALIDA / USADA / ANULADA) en la app "mis entradas".
CREATE INDEX IF NOT EXISTS sai_entrada_estado ON entradas_por_cliente (estado) USING 'sai';

-- 3.2 Tablas gemelas de prueba y carga (COPY con lotes pequeños para no saturar 2 nodos de 1 GB)
DROP TABLE IF EXISTS prueba_sin_indice;
DROP TABLE IF EXISTS prueba_con_sai;
CREATE TABLE prueba_sin_indice (id_escaneo int PRIMARY KEY, id_evento int, id_cliente int, puerta text, resultado text);
CREATE TABLE prueba_con_sai    (id_escaneo int PRIMARY KEY, id_evento int, id_cliente int, puerta text, resultado text);
CREATE INDEX sai_prueba_cliente ON prueba_con_sai (id_cliente) USING 'sai';
COPY prueba_sin_indice (id_escaneo, id_evento, id_cliente, puerta, resultado)
  FROM '/tmp/prueba_escaneos.csv' WITH HEADER = true AND MAXBATCHSIZE = 10 AND NUMPROCESSES = 2;
COPY prueba_con_sai (id_escaneo, id_evento, id_cliente, puerta, resultado)
  FROM '/tmp/prueba_escaneos.csv' WITH HEADER = true AND MAXBATCHSIZE = 10 AND NUMPROCESSES = 2;

-- 3.3 ANTES: sin índice, filtrar por una columna que no es clave es rechazado
SELECT * FROM prueba_sin_indice WHERE id_cliente = 12345;
-- Esperado: InvalidRequest "... might involve data filtering ... use ALLOW FILTERING"
-- >>> CAPTURA: 04_sin_indice_rechazado.png

-- 3.4 ANTES: forzando con ALLOW FILTERING (recorre toda la tabla)
TRACING ON;
SELECT id_escaneo, id_evento, id_cliente FROM prueba_sin_indice WHERE id_cliente = 12345 ALLOW FILTERING;
TRACING OFF;
-- >>> CAPTURA: 04_allow_filtering_traza.png   ("Read ~100000 live rows" y "Request complete")

-- 3.5 DESPUÉS: misma consulta en la tabla con índice SAI (sin ALLOW FILTERING)
TRACING ON;
SELECT id_escaneo, id_evento, id_cliente FROM prueba_con_sai WHERE id_cliente = 12345;
TRACING OFF;
-- >>> CAPTURA: 04_con_indice_sai.png   (lee solo las filas del cliente; "Request complete" menor)

-- 3.6 La solución de diseño: buscar por la clave de partición (1 sola partición, sin índice)
TRACING ON;
SELECT id_entrada, id_evento, zona, estado FROM entradas_por_cliente WHERE id_cliente = 8;
TRACING OFF;
-- >>> CAPTURA: 04_por_particion.png   ("Executing single-partition query")

-- 3.7 Uso de los índices reales del proyecto
SELECT fecha_hora, id_entrada, tipo_alerta, puerta FROM alertas_fraude_por_evento
 WHERE id_evento = 7 AND tipo_alerta = 'QR_DUPLICADO';
SELECT id_entrada, id_evento, estado FROM entradas_por_cliente
 WHERE id_cliente = 8 AND estado = 'USADA';
SELECT index_name, table_name, options FROM system_schema.indexes WHERE keyspace_name = 'eventope_qr';
-- >>> CAPTURA: 04_indices_proyecto.png

-- 3.8 Limpieza de las tablas de prueba (los índices reales se quedan)
DROP TABLE prueba_sin_indice;
DROP TABLE prueba_con_sai;
