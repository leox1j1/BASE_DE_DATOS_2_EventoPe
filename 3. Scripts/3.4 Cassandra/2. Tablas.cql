-- 2. Tablas.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: 7 tablas diseñadas A PARTIR DE LAS CONSULTAS (query-driven, S14).
--
-- En Cassandra no hay JOIN ni GROUP BY libre: primero se listan las preguntas y luego se
-- crea una tabla por pregunta. El mismo dato (un escaneo) se guarda en varias tablas
-- (desnormalización) para que cada pregunta lea UNA sola partición.
--
-- | # | Pregunta de la aplicación                            | Tabla                     | Clave de partición   | Clustering (orden)          |
-- |---|------------------------------------------------------|---------------------------|----------------------|-----------------------------|
-- | 1 | ¿Este QR escaneado es válido y de qué entrada es?     | qr_tokens_activos         | codigo_qr            | -                           |
-- | 2 | Ingresos de un evento en un día, más recientes primero| accesos_por_evento_dia    | (id_evento, fecha)   | hora_ingreso DESC, id_entrada|
-- | 3 | Historial de escaneos de una entrada (¿ya ingresó?)   | accesos_por_entrada       | id_entrada           | fecha_hora DESC             |
-- | 4 | Alertas de fraude de un evento                        | alertas_fraude_por_evento | id_evento            | fecha_hora DESC, id_entrada |
-- | 5 | Escaneos de una puerta de un evento (carga por puerta)| escaneos_por_puerta       | (id_evento, puerta)  | fecha_hora DESC, id_entrada |
-- | 6 | Curva de ventas por hora de un evento                 | ventas_por_hora_evento    | id_evento            | hora_venta DESC, id_transaccion |
-- | 7 | "Mis entradas" de un cliente, la compra más reciente  | entradas_por_cliente      | id_cliente           | fecha_compra DESC, id_entrada|
--
-- Decisiones de diseño:
-- - accesos_por_evento_dia usa partición COMPUESTA (id_evento, fecha): un concierto masivo
--   no queda en una sola partición gigante; se reparte por día.
-- - qr_tokens_activos tiene TTL por defecto (default_time_to_live): el QR caduca solo, sin
--   DELETE. La rotación del QR dinámico (cada 30 s) se prueba en "4. Procedure_Functions.cql".
-- - entradas_por_cliente guarda el evento EMBEBIDO con un tipo propio (UDT evento_resumen),
--   como en la clase S14: la app muestra la entrada sin consultar otra tabla.
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra"):
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/2. Tablas.cql"

USE eventope_qr;

-- Tipo definido por el usuario (UDT)
CREATE TYPE IF NOT EXISTS evento_resumen (
  nombre     text,
  lugar      text,
  fecha_hora timestamp
);

-- 1) Token QR vigente (rota y caduca)
CREATE TABLE IF NOT EXISTS qr_tokens_activos (
  codigo_qr  uuid PRIMARY KEY,
  id_entrada int,
  id_evento  int,
  id_cliente int,
  emitido    timestamp,
  usado      boolean
) WITH default_time_to_live = 2592000      -- 30 días: si no se usa, el token desaparece solo
  AND comment = 'Pregunta 1: validar el QR escaneado en puerta';

-- 2) Ingresos por evento y día
CREATE TABLE IF NOT EXISTS accesos_por_evento_dia (
  id_evento    int,
  fecha        date,
  hora_ingreso timestamp,
  id_entrada   int,
  id_cliente   int,
  puerta       text,
  resultado    text,                        -- PERMITIDO / RECHAZADO
  PRIMARY KEY ((id_evento, fecha), hora_ingreso, id_entrada)
) WITH CLUSTERING ORDER BY (hora_ingreso DESC, id_entrada ASC)
  AND comment = 'Pregunta 2: ingresos de un evento en un día';

-- 3) Historial de una entrada
CREATE TABLE IF NOT EXISTS accesos_por_entrada (
  id_entrada int,
  fecha_hora timestamp,
  id_evento  int,
  puerta     text,
  resultado  text,
  PRIMARY KEY ((id_entrada), fecha_hora)
) WITH CLUSTERING ORDER BY (fecha_hora DESC)
  AND comment = 'Pregunta 3: escaneos de una entrada';

-- 4) Alertas de fraude
CREATE TABLE IF NOT EXISTS alertas_fraude_por_evento (
  id_evento   int,
  fecha_hora  timestamp,
  id_entrada  int,
  tipo_alerta text,                         -- QR_DUPLICADO / QR_EXPIRADO
  puerta      text,
  id_cliente  int,
  PRIMARY KEY ((id_evento), fecha_hora, id_entrada)
) WITH CLUSTERING ORDER BY (fecha_hora DESC, id_entrada ASC)
  AND comment = 'Pregunta 4: alertas de fraude de un evento';

-- 5) Escaneos por puerta
CREATE TABLE IF NOT EXISTS escaneos_por_puerta (
  id_evento  int,
  puerta     text,
  fecha_hora timestamp,
  id_entrada int,
  resultado  text,
  PRIMARY KEY ((id_evento, puerta), fecha_hora, id_entrada)
) WITH CLUSTERING ORDER BY (fecha_hora DESC, id_entrada ASC)
  AND comment = 'Pregunta 5: carga de una puerta';

-- 6) Ventas por hora
CREATE TABLE IF NOT EXISTS ventas_por_hora_evento (
  id_evento      int,
  hora_venta     timestamp,                 -- fecha de la compra truncada a la hora
  id_transaccion int,
  fecha          timestamp,
  cantidad       int,
  monto          decimal,
  estado         text,
  PRIMARY KEY ((id_evento), hora_venta, id_transaccion)
) WITH CLUSTERING ORDER BY (hora_venta DESC, id_transaccion ASC)
  AND comment = 'Pregunta 6: curva de ventas de un evento';

-- 7) Entradas de un cliente
CREATE TABLE IF NOT EXISTS entradas_por_cliente (
  id_cliente     int,
  fecha_compra   timestamp,
  id_entrada     int,
  id_evento      int,
  evento         frozen<evento_resumen>,    -- UDT embebido
  zona           text,
  precio         decimal,
  codigo_entrada text,
  estado         text,
  PRIMARY KEY ((id_cliente), fecha_compra, id_entrada)
) WITH CLUSTERING ORDER BY (fecha_compra DESC, id_entrada ASC)
  AND comment = 'Pregunta 7: mis entradas';

-- 2.8 Verificación
DESCRIBE TABLES;
SELECT table_name, comment FROM system_schema.tables WHERE keyspace_name = 'eventope_qr';
-- >>> CAPTURA: 02_tablas.png
SELECT column_name, kind, position, type FROM system_schema.columns
 WHERE keyspace_name = 'eventope_qr' AND table_name = 'accesos_por_evento_dia';
-- >>> CAPTURA: 02_claves_accesos.png   (partition_key x2 = partición compuesta)
DESCRIBE TYPE evento_resumen;
-- >>> CAPTURA: 02_udt.png
