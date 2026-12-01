-- 4. Procedure_Functions.sql | EventoPe | PostgreSQL
-- Autor: Erribarren Moquillaza Williams
-- PARTE A: crear el procedimiento. PARTE B: pruebas.
SET search_path TO eventope;

-- ============================================================
-- PARTE A: PROCEDIMIENTO
-- sp_comprar_entrada: registra la compra y sus entradas en UNA sola transacción.
--  * FOR UPDATE bloquea la fila de la zona: si dos clientes compran el último
--    cupo a la vez, el segundo espera y luego ve que ya no hay cupo (sin doble venta).
--  * Si algo falla, PostgreSQL deshace todo el CALL (no queda nada a medias): ACID.
-- ============================================================
CREATE OR REPLACE PROCEDURE sp_comprar_entrada(
    p_id_cliente           INT,
    p_id_zona              INT,
    p_cantidad             INT,
    p_metodo_pago          VARCHAR,
    INOUT p_id_transaccion INT DEFAULT NULL
)
LANGUAGE plpgsql
SET search_path = eventope, pg_temp
AS $$
DECLARE
    v_precio     NUMERIC(10,2);
    v_capacidad  INT;
    v_estado_ev  VARCHAR(15);
    v_vendidas   INT;
    v_total      NUMERIC(10,2);
    v_comision   NUMERIC(10,2);
    v_fecha      TIMESTAMP := CURRENT_TIMESTAMP;
    i            INT;
BEGIN
    IF p_cantidad IS NULL OR p_cantidad < 1 OR p_cantidad > 6 THEN
        RAISE EXCEPTION 'Cantidad invalida: se permiten de 1 a 6 entradas por compra';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM cliente WHERE id_cliente = p_id_cliente) THEN
        RAISE EXCEPTION 'El cliente % no existe', p_id_cliente;
    END IF;

    -- Bloqueo de la zona: serializa las compras concurrentes sobre la misma zona
    SELECT z.precio, z.capacidad, e.estado
      INTO v_precio, v_capacidad, v_estado_ev
    FROM zona_evento z
    JOIN evento_cultural e ON e.id_evento = z.id_evento
    WHERE z.id_zona = p_id_zona
    FOR UPDATE OF z;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La zona % no existe', p_id_zona;
    END IF;

    IF v_estado_ev <> 'PROGRAMADO' THEN
        RAISE EXCEPTION 'El evento no esta disponible para la venta (estado: %)', v_estado_ev;
    END IF;

    SELECT COUNT(*) INTO v_vendidas
    FROM entrada_digital
    WHERE id_zona = p_id_zona AND estado <> 'ANULADA';

    IF v_capacidad - v_vendidas < p_cantidad THEN
        RAISE EXCEPTION 'Sin cupo: quedan % entradas en la zona', v_capacidad - v_vendidas;
    END IF;

    v_total    := v_precio * p_cantidad;
    v_comision := ROUND(v_total * 0.04, 2);   -- comisión estándar 4% (rango permitido 3%-5%)

    INSERT INTO transaccion_compra (id_cliente, fecha, monto_total, comision, metodo_pago, estado)
    VALUES (p_id_cliente, v_fecha, v_total, v_comision, p_metodo_pago, 'PAGADA')
    RETURNING id_transaccion INTO p_id_transaccion;

    FOR i IN 1..p_cantidad LOOP
        INSERT INTO entrada_digital (id_transaccion, fecha_compra, id_zona, codigo_entrada)
        VALUES (p_id_transaccion, v_fecha, p_id_zona,
                'EVP-' || upper(substr(md5(random()::text || clock_timestamp()::text), 1, 10)));
    END LOOP;
END;
$$;

-- ============================================================
-- PARTE B: PRUEBAS (zona 118 = zona General del evento 40, que está PROGRAMADO)
-- ============================================================

-- B.1 Cupos ANTES de comprar
SELECT z.id_zona, z.nombre, z.capacidad,
       z.capacidad - COUNT(en.id_entrada) FILTER (WHERE en.estado <> 'ANULADA') AS cupos_libres
FROM eventope.zona_evento z
LEFT JOIN eventope.entrada_digital en ON en.id_zona = z.id_zona
WHERE z.id_zona = 118
GROUP BY z.id_zona, z.nombre, z.capacidad;

-- B.2 Compra de 2 entradas (devuelve el id de la nueva transacción)
CALL eventope.sp_comprar_entrada(1, 118, 2, 'YAPE', NULL::INT);

-- B.3 Verificar la compra y sus entradas
SELECT t.id_transaccion, t.monto_total, t.comision, t.estado AS estado_compra,
       e.codigo_entrada, e.estado AS estado_entrada
FROM eventope.transaccion_compra t
JOIN eventope.entrada_digital e
  ON e.id_transaccion = t.id_transaccion AND e.fecha_compra = t.fecha
WHERE t.id_transaccion = (SELECT MAX(id_transaccion) FROM eventope.transaccion_compra);

-- B.4 Cupos DESPUÉS: repetir la consulta B.1

-- B.5 Error controlado: cantidad inválida
CALL eventope.sp_comprar_entrada(1, 118, 7, 'YAPE', NULL::INT);

-- B.6 Error controlado: evento FINALIZADO (zona 1 pertenece al evento 1)
CALL eventope.sp_comprar_entrada(1, 1, 1, 'YAPE', NULL::INT);

-- B.7 (OPCIONAL, para la sustentación) Concurrencia con dos pestañas del Query Tool:
--   Pestaña A:  BEGIN;  CALL eventope.sp_comprar_entrada(2, 118, 1, 'PLIN', NULL::INT);   (sin COMMIT)
--   Pestaña B:  CALL eventope.sp_comprar_entrada(3, 118, 1, 'PLIN', NULL::INT);           (queda esperando)
--   Pestaña A:  COMMIT;   -> la pestaña B termina. Demuestra el bloqueo FOR UPDATE.