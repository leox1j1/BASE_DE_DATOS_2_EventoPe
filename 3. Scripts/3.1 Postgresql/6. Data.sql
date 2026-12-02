-- 6. Data.sql | EventoPe | PostgreSQL
-- Autor: Williams | Propósito: datos de prueba con IDs explícitos. PostgreSQL es la FUENTE de los IDs que
-- usan los demás motores (Oracle, MongoDB y Cassandra repiten estas mismas fórmulas).
-- Reglas de fechas (corregidas el 03/12/2026): toda compra ocurre entre 1 y 60 días ANTES de su
-- evento y cada cliente se registró en 2025, antes de cualquier compra.
--
-- PARA VOLVER A CARGAR (base con datos): ejecutar primero, sola, esta línea y luego todo el archivo:
--   TRUNCATE eventope.entrada_digital, eventope.transaccion_compra, eventope.zona_evento,
--            eventope.evento_cultural, eventope.cliente, eventope.categoria_evento,
--            eventope.organizador RESTART IDENTITY CASCADE;
-- (la réplica de 5433, si está encendida, recibe la recarga sola por streaming)
SET search_path TO eventope;

-- 1) Organizadores (10)
INSERT INTO organizador (id_organizador, razon_social, ruc, correo, telefono)
SELECT i,
       'Productora ' || (ARRAY['Andina','Inti','Pachamama','Costa Sur','Raíces',
                               'Altiplano','Nuevo Mundo','Lima Live','Sol Naciente',
                               'Escena Peruana'])[i] || ' SAC',
       '20' || lpad((100000000 + i * 1234567)::text, 9, '0'),
       'contacto' || i || '@productora' || i || '.pe',
       '9' || lpad((10000000 + i * 777777)::text, 8, '0')
FROM generate_series(1, 10) AS i;

-- 2) Categorías (6)
INSERT INTO categoria_evento (id_categoria, nombre, descripcion)
SELECT i,
       (ARRAY['CONCIERTO','OBRA DE TEATRO','FESTIVAL','DANZA','STAND-UP','FERIA CULTURAL'])[i],
       'Eventos de la categoría ' ||
       (ARRAY['concierto','obra de teatro','festival','danza','stand-up','feria cultural'])[i]
FROM generate_series(1, 6) AS i;

-- 3) Eventos (40)
INSERT INTO evento_cultural (id_evento, id_organizador, id_categoria, nombre, lugar,
                             fecha_hora, aforo, estado)
SELECT x.e,
       ((x.e - 1) % 10) + 1,
       c.id_categoria,
       initcap(c.nombre) || ' Edición ' || x.e,
       (ARRAY['Estadio Nacional','Teatro Municipal de Lima','Gran Teatro Nacional',
              'Arena Perú','Parque de la Exposición','Teatro Segura',
              'Anfiteatro Costa Verde','Centro de Convenciones'])[((x.e - 1) % 8) + 1],
       x.fh,
       500 + (x.e % 8) * 500,
       CASE WHEN x.e % 13 = 0 THEN 'CANCELADO'
            WHEN x.fh < TIMESTAMP '2026-11-29' THEN 'FINALIZADO'
            ELSE 'PROGRAMADO' END
FROM (SELECT e, TIMESTAMP '2026-02-01 20:00' + e * INTERVAL '8 days' AS fh
      FROM generate_series(1, 40) AS e) x
JOIN categoria_evento c ON c.id_categoria = ((x.e - 1) % 6) + 1;

-- 4) Zonas (3 por evento = 120). id_zona = (evento-1)*3 + k
INSERT INTO zona_evento (id_zona, id_evento, nombre, precio, capacidad)
SELECT (ev.id_evento - 1) * 3 + z.k,
       ev.id_evento,
       z.nombre,
       ROUND((40 + (ev.id_evento % 5) * 10) * z.factor, 2),
       ev.aforo * z.pct / 100
FROM evento_cultural ev
CROSS JOIN (VALUES (1,'General',1.0,60),
                   (2,'Preferencial',1.8,30),
                   (3,'VIP',3.0,10)) AS z(k, nombre, factor, pct);

-- 5) Clientes (500)
INSERT INTO cliente (id_cliente, nombres, apellidos, dni, correo, telefono, fecha_registro)
SELECT i,
       (ARRAY['Ana','Luis','María','Carlos','Rosa','José','Lucía','Miguel','Elena','Jorge',
              'Carmen','Pedro','Sofía','Diego','Valeria','Andrés','Camila','Raúl','Paola',
              'Fernando'])[(i % 20) + 1],
       (ARRAY['Quispe','Huamán','Flores','Rojas','Mendoza','Torres','Vargas','Castillo',
              'Ramos','Chávez','Gutiérrez','Salazar','Paredes','Córdova','Ríos'])[(i % 15) + 1]
       || ' ' ||
       (ARRAY['Quispe','Huamán','Flores','Rojas','Mendoza','Torres','Vargas','Castillo',
              'Ramos','Chávez','Gutiérrez','Salazar','Paredes','Córdova','Ríos'])[((i * 7) % 15) + 1],
       lpad((40000000 + i * 13)::text, 8, '0'),
       'cliente' || i || '@mail.pe',
       '9' || lpad(((i * 7919) % 100000000)::text, 8, '0'),
       TIMESTAMP '2025-01-05' + (i % 360) * INTERVAL '1 day'   -- registro durante 2025: antes de cualquier compra
FROM generate_series(1, 500) AS i;

-- 6) Transacciones (600). Monto y comisión se calculan después (paso 8)
INSERT INTO transaccion_compra (id_transaccion, id_cliente, fecha, monto_total, comision,
                                metodo_pago, estado)
SELECT t,
       ((t * 7) % 500) + 1,
       -- La compra ocurre ANTES de su evento: entre 1 y 60 días antes (nunca antes del 05/01/2026),
       -- de 08:00 a 18:00. Evento e = ((t-1) % 40) + 1, que se realiza el 2026-02-01 + 8e días.
       TIMESTAMP '2026-02-01 08:00'
         + (8 * (((t - 1) % 40) + 1) - (1 + (t * 37) % LEAST(60, 27 + 8 * (((t - 1) % 40) + 1)))) * INTERVAL '1 day'
         + ((t * 13) % 600) * INTERVAL '1 minute',
       0, 0,
       (ARRAY['TARJETA','YAPE','PLIN','TRANSFERENCIA'])[(t % 4) + 1],
       CASE WHEN t % 25 = 0 THEN 'ANULADA'
            WHEN t % 20 = 0 THEN 'PENDIENTE'
            ELSE 'PAGADA' END
FROM generate_series(1, 600) AS t;

-- 7) Entradas (800): las transacciones 1..200 tienen 2 entradas, el resto 1
INSERT INTO entrada_digital (id_entrada, id_transaccion, fecha_compra, id_zona,
                             codigo_entrada, estado)
SELECT j,
       tc.id_transaccion,
       tc.fecha,
       ((tc.id_transaccion - 1) % 40) * 3 + (j % 3) + 1,
       'EVP-' || lpad(j::text, 5, '0') || '-' || upper(substr(md5(j::text), 1, 6)),
       CASE WHEN tc.estado = 'ANULADA' THEN 'ANULADA' ELSE 'VALIDA' END
FROM generate_series(1, 800) AS j
JOIN transaccion_compra tc
  ON tc.id_transaccion = CASE WHEN j <= 600 THEN j ELSE j - 600 END;

-- 8) Monto y comisión coherentes (3%, 4% o 5% según la transacción)
UPDATE transaccion_compra tc
SET monto_total = s.total,
    comision    = ROUND(s.total * (0.03 + (tc.id_transaccion % 3) * 0.01), 2)
FROM (SELECT en.id_transaccion, SUM(z.precio) AS total
      FROM entrada_digital en
      JOIN zona_evento z ON z.id_zona = en.id_zona
      GROUP BY en.id_transaccion) s
WHERE tc.id_transaccion = s.id_transaccion;

-- 9) Entradas ya usadas en eventos finalizados (cerca del 80%)
UPDATE entrada_digital en
SET estado = 'USADA'
FROM zona_evento z
JOIN evento_cultural ev ON ev.id_evento = z.id_evento
WHERE en.id_zona = z.id_zona
  AND ev.estado = 'FINALIZADO'
  AND en.estado = 'VALIDA'
  AND en.id_entrada % 5 <> 0;

-- 10) Reajustar los contadores IDENTITY (porque insertamos IDs explícitos)
SELECT setval(pg_get_serial_sequence('eventope.organizador','id_organizador'),        (SELECT MAX(id_organizador)  FROM organizador));
SELECT setval(pg_get_serial_sequence('eventope.categoria_evento','id_categoria'),     (SELECT MAX(id_categoria)    FROM categoria_evento));
SELECT setval(pg_get_serial_sequence('eventope.evento_cultural','id_evento'),         (SELECT MAX(id_evento)       FROM evento_cultural));
SELECT setval(pg_get_serial_sequence('eventope.zona_evento','id_zona'),               (SELECT MAX(id_zona)         FROM zona_evento));
SELECT setval(pg_get_serial_sequence('eventope.cliente','id_cliente'),                (SELECT MAX(id_cliente)      FROM cliente));
SELECT setval(pg_get_serial_sequence('eventope.transaccion_compra','id_transaccion'), (SELECT MAX(id_transaccion)  FROM transaccion_compra));
SELECT setval(pg_get_serial_sequence('eventope.entrada_digital','id_entrada'),        (SELECT MAX(id_entrada)      FROM entrada_digital));