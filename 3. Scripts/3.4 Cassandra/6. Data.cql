-- 6. Data.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: cargar las 7 tablas con COPY FROM desde los CSV de "datos/".
--
-- Los CSV salen de datos/generar_datos.py, que aplica las MISMAS fórmulas de
-- "3.1 Postgresql/6. Data.sql": el evento 1, el cliente 8 o la entrada 1 son los mismos
-- en todos los motores. Accesos = 1 ingreso PERMITIDO por cada entrada USADA en PostgreSQL
-- (560) + 240 intentos RECHAZADOS (QR duplicado o expirado) = 800.
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra"):
--   (opcional, solo si se quieren regenerar los CSV)  docker exec cass1 python3 /scripts/datos/generar_datos.py
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/6. Data.cql"
-- COPY es un comando de cqlsh (no de CQL): por eso se ejecuta con -f y no en DbGate.
-- Si se vuelve a ejecutar, no duplica: en Cassandra un INSERT con la misma clave sobrescribe.

USE eventope_qr;

COPY qr_tokens_activos (codigo_qr, id_entrada, id_evento, id_cliente, emitido, usado)
  FROM '/scripts/datos/qr_tokens_activos.csv' WITH HEADER = true;

COPY accesos_por_evento_dia (id_evento, fecha, hora_ingreso, id_entrada, id_cliente, puerta, resultado)
  FROM '/scripts/datos/accesos_por_evento_dia.csv' WITH HEADER = true;

COPY accesos_por_entrada (id_entrada, fecha_hora, id_evento, puerta, resultado)
  FROM '/scripts/datos/accesos_por_entrada.csv' WITH HEADER = true;

COPY alertas_fraude_por_evento (id_evento, fecha_hora, id_entrada, tipo_alerta, puerta, id_cliente)
  FROM '/scripts/datos/alertas_fraude_por_evento.csv' WITH HEADER = true;

COPY escaneos_por_puerta (id_evento, puerta, fecha_hora, id_entrada, resultado)
  FROM '/scripts/datos/escaneos_por_puerta.csv' WITH HEADER = true;

COPY ventas_por_hora_evento (id_evento, hora_venta, id_transaccion, fecha, cantidad, monto, estado)
  FROM '/scripts/datos/ventas_por_hora_evento.csv' WITH HEADER = true;

COPY entradas_por_cliente (id_cliente, fecha_compra, id_entrada, id_evento, evento, zona, precio, codigo_entrada, estado)
  FROM '/scripts/datos/entradas_por_cliente.csv' WITH HEADER = true;
-- >>> CAPTURA: 03_copy_from.png   (cada COPY dice "N rows imported ... 0 skipped")

-- 6.2 Conteos (en tablas pequeñas COUNT(*) está bien; en producción se evita: recorre todo el clúster)
SELECT COUNT(*) AS qr_tokens            FROM qr_tokens_activos;
SELECT COUNT(*) AS accesos_evento_dia   FROM accesos_por_evento_dia;
SELECT COUNT(*) AS accesos_entrada      FROM accesos_por_entrada;
SELECT COUNT(*) AS alertas_fraude       FROM alertas_fraude_por_evento;
SELECT COUNT(*) AS escaneos_puerta      FROM escaneos_por_puerta;
SELECT COUNT(*) AS ventas_hora          FROM ventas_por_hora_evento;
SELECT COUNT(*) AS entradas_cliente     FROM entradas_por_cliente;
-- Esperado: 800, 800, 800, 240, 800, 600, 800
-- >>> CAPTURA: 03_conteos.png

-- 6.3 Coherencia con PostgreSQL
-- Ingresos PERMITIDOS = entradas USADAS en PostgreSQL (560). En PG:
--   SELECT COUNT(*) FROM eventope.entrada_digital WHERE estado = 'USADA';
SELECT COUNT(*) AS usados FROM qr_tokens_activos WHERE usado = true ALLOW FILTERING;
-- (ALLOW FILTERING solo para esta verificación: recorre la tabla entera)
-- Mismo cliente y entrada que en PostgreSQL: la entrada 1 es del cliente 8, evento 1
SELECT id_entrada, id_evento, evento.nombre, zona, precio, codigo_entrada, estado
  FROM entradas_por_cliente WHERE id_cliente = 8;
-- >>> CAPTURA: 03_coherencia_pg.png
