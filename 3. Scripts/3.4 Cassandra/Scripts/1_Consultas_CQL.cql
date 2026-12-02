-- 1_Consultas_CQL.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: las 7 PREGUNTAS de la aplicación, cada una respondida leyendo UNA sola
-- partición de su tabla (modelado orientado a consultas, guía S14). Es la contraparte de
-- "3.3 MongoDB/Scripts/1_Consultas_NoSQL.js".
--
-- Por qué son consultas optimizadas en Cassandra:
--   - siempre se filtra por la CLAVE DE PARTICIÓN completa -> Cassandra calcula el token y va directo
--     al nodo que la guarda (sin recorrer el clúster, sin ALLOW FILTERING);
--   - los rangos y el orden se piden sobre las columnas de CLUSTERING (ya vienen ordenadas en disco);
--   - los agregados (COUNT, SUM, MIN, MAX y el agregado propio agg_resumen_puerta) se calculan
--     DENTRO de una partición.
-- Se ejecuta con el usuario de SOLO LECTURA u_analista_cass (rol_analista: SELECT + EXECUTE).
-- Las horas salen en UTC (+0000): 23:00 UTC = 18:00 en Lima.
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra", con el clúster encendido):
--   docker exec -it cass1 cqlsh -u u_analista_cass -f "/scripts/Scripts/1_Consultas_CQL.cql"

USE eventope_qr;

-- Q1. Puerta: ¿este QR es válido, de qué entrada es y ya se usó? (lectura puntual por codigo_qr)
--     codigo_qr de la entrada 1 (UUID generado en Cassandra a partir del id_entrada)
SELECT codigo_qr, id_entrada, id_evento, id_cliente, emitido, usado, TTL(usado) AS segundos_de_vida
  FROM qr_tokens_activos WHERE codigo_qr = 83f10924-9caa-58be-8425-24f186d50a84;
-- >>> CAPTURA: 10_q1_validar_qr.png

-- Q2. Organizador: ingresos del evento 7 el 29/03/2026 desde las 18:30 de Lima (rango sobre el
--     clustering hora_ingreso, ya ordenado de más reciente a más antiguo)
SELECT hora_ingreso, id_entrada, puerta, resultado FROM accesos_por_evento_dia
 WHERE id_evento = 7 AND fecha = '2026-03-29' AND hora_ingreso >= '2026-03-29 23:30:00+0000'
 LIMIT 8;
SELECT COUNT(*) AS escaneos_del_dia, MIN(hora_ingreso) AS primero, MAX(hora_ingreso) AS ultimo
  FROM accesos_por_evento_dia WHERE id_evento = 7 AND fecha = '2026-03-29';
-- >>> CAPTURA: 10_q2_ingresos_evento_dia.png

-- Q3. Puerta: historial de la entrada 7 (¿ya ingresó? ¿alguien intentó reusar su QR?)
SELECT fecha_hora, id_evento, puerta, resultado FROM accesos_por_entrada WHERE id_entrada = 7;
-- >>> CAPTURA: 10_q3_historial_entrada.png

-- Q4. Seguridad: últimas alertas de fraude del evento 7 y cuántas son de cada tipo (índice SAI)
SELECT fecha_hora, id_entrada, tipo_alerta, puerta FROM alertas_fraude_por_evento
 WHERE id_evento = 7 LIMIT 5;
SELECT COUNT(*) AS qr_duplicado FROM alertas_fraude_por_evento WHERE id_evento = 7 AND tipo_alerta = 'QR_DUPLICADO';
SELECT COUNT(*) AS qr_expirado  FROM alertas_fraude_por_evento WHERE id_evento = 7 AND tipo_alerta = 'QR_EXPIRADO';
-- >>> CAPTURA: 10_q4_alertas_fraude.png

-- Q5. Operación: carga y % de rechazo de cada puerta del evento 7 (agregado propio, script 4)
SELECT puerta, COUNT(*) AS escaneos, agg_resumen_puerta(resultado) AS resumen
  FROM escaneos_por_puerta WHERE id_evento = 7 AND puerta = 'PUERTA_GENERAL';
SELECT puerta, COUNT(*) AS escaneos, agg_resumen_puerta(resultado) AS resumen
  FROM escaneos_por_puerta WHERE id_evento = 7 AND puerta = 'PUERTA_PREFERENCIAL';
SELECT puerta, COUNT(*) AS escaneos, agg_resumen_puerta(resultado) AS resumen
  FROM escaneos_por_puerta WHERE id_evento = 7 AND puerta = 'PUERTA_VIP';
-- >>> CAPTURA: 10_q5_carga_por_puerta.png

-- Q6. Organizador: curva de ventas del evento 1 (las compras más recientes primero) y totales
SELECT hora_venta, id_transaccion, cantidad, monto, estado FROM ventas_por_hora_evento
 WHERE id_evento = 1 LIMIT 6;
SELECT COUNT(*) AS compras, SUM(cantidad) AS entradas, SUM(monto) AS monto_total,
       MIN(hora_venta) AS primera_venta, MAX(hora_venta) AS ultima_venta
  FROM ventas_por_hora_evento WHERE id_evento = 1;
-- (los totales coinciden con PostgreSQL: SUM(monto_total) de las transacciones del evento 1)
-- >>> CAPTURA: 10_q6_curva_ventas.png

-- Q7. App del asistente: "mis entradas" del cliente 8 (evento embebido con el UDT) y solo las USADAS
SELECT fecha_compra, id_entrada, evento.nombre, evento.lugar, zona, precio, codigo_entrada, estado
  FROM entradas_por_cliente WHERE id_cliente = 8;
SELECT id_entrada, estado FROM entradas_por_cliente WHERE id_cliente = 8 AND estado = 'USADA';
-- >>> CAPTURA: 10_q7_mis_entradas.png

-- Q8. Lo que NO se debe hacer: buscar por una columna que no es clave sin índice ni partición.
--     Cassandra la RECHAZA (tendría que leer todas las particiones de todos los nodos).
SELECT * FROM ventas_por_hora_evento WHERE estado = 'ANULADA';
-- Esperado: InvalidRequest "... might involve data filtering ... use ALLOW FILTERING"
-- Para esa pregunta se crearía otra tabla con partición estado (o se resuelve en Spark/Hadoop).
-- >>> CAPTURA: 10_q8_consulta_rechazada.png
