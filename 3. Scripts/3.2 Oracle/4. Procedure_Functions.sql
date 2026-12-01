-- 4. Procedure_Functions.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Leo | Propósito: procedimiento transaccional sp_liquidar_evento.
--
-- Qué hace: liquida un evento ya realizado. Suma los comprobantes EMITIDOS del
-- evento (bruto), su comisión (3/4/5 % según el plan de cada venta) y registra
-- en UNA sola transacción la liquidación + su línea de auditoría.
-- Reglas de negocio:
--   1) Solo un usuario ACTIVO con rol ADMIN_FINANZAS puede liquidar.
--   2) Un evento se liquida una sola vez (uk_liquidacion_evento).
--   3) El evento debe tener ventas emitidas.
--   4) Si el evento tiene reembolsos (p. ej. fue cancelado) NO se liquida.
--   5) Bloquea (FOR UPDATE) los comprobantes del evento: nadie puede anularlos
--      mientras se calcula, así el monto liquidado no cambia a mitad del proceso.
-- El estado del evento (FINALIZADO) vive en PostgreSQL: quien llama al
-- procedimiento lo verifica allí y envía el id del organizador del evento.
--
-- DÓNDE EJECUTAR: SQL Developer, conexión "eventope_owner".
-- Paso 1: crear el procedimiento (seleccionar desde CREATE hasta la "/" y F5).
-- Paso 2: ejecutar las pruebas UNA POR UNA (cada bloque BEGIN ... END; /).

SET SERVEROUTPUT ON

CREATE OR REPLACE PROCEDURE sp_liquidar_evento (
    p_id_evento       IN  NUMBER,
    p_id_organizador  IN  NUMBER,
    p_id_usuario      IN  NUMBER,
    p_id_liquidacion  OUT NUMBER
) AS
    v_rol           rol.nombre%TYPE;
    v_estado_usr    usuario_interno.estado%TYPE;
    v_existe        NUMBER;
    v_ventas        NUMBER;
    v_bruto         NUMBER(12,2);
    v_comision      NUMBER(12,2);
    v_reembolsos    NUMBER;

    CURSOR c_comprobantes IS
        SELECT id_comprobante
        FROM comprobante_pago
        WHERE id_evento_ref = p_id_evento
          AND estado = 'EMITIDO'
        FOR UPDATE;
BEGIN
    -- Regla 1: usuario válido y con rol de administrador de finanzas
    BEGIN
        SELECT r.nombre, u.estado
        INTO v_rol, v_estado_usr
        FROM usuario_interno u
        JOIN rol r ON r.id_rol = u.id_rol
        WHERE u.id_usuario = p_id_usuario;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RAISE_APPLICATION_ERROR(-20001, 'El usuario ' || p_id_usuario || ' no existe.');
    END;

    IF v_estado_usr <> 'ACTIVO' OR v_rol <> 'ADMIN_FINANZAS' THEN
        RAISE_APPLICATION_ERROR(-20001,
            'El usuario ' || p_id_usuario || ' (' || v_rol || ') no puede liquidar eventos.');
    END IF;

    -- Regla 2: no liquidar dos veces
    SELECT COUNT(*) INTO v_existe
    FROM liquidacion_organizador
    WHERE id_evento_ref = p_id_evento;

    IF v_existe > 0 THEN
        RAISE_APPLICATION_ERROR(-20002, 'El evento ' || p_id_evento || ' ya fue liquidado.');
    END IF;

    -- Regla 5: bloquear los comprobantes del evento hasta el COMMIT
    OPEN c_comprobantes;
    CLOSE c_comprobantes;

    -- Regla 4: evento con reembolsos (cancelado o en disputa) no se liquida
    SELECT COUNT(*) INTO v_reembolsos
    FROM reembolso r
    JOIN comprobante_pago c ON c.id_comprobante = r.id_comprobante
    WHERE c.id_evento_ref = p_id_evento
      AND c.estado = 'EMITIDO'
      AND r.estado <> 'RECHAZADO';

    IF v_reembolsos > 0 THEN
        RAISE_APPLICATION_ERROR(-20004,
            'El evento ' || p_id_evento || ' tiene ' || v_reembolsos || ' reembolso(s): no se liquida.');
    END IF;

    -- Regla 3: cálculo del bruto y la comisión
    SELECT COUNT(*), NVL(SUM(monto_total), 0), NVL(SUM(monto_comision), 0)
    INTO v_ventas, v_bruto, v_comision
    FROM comprobante_pago
    WHERE id_evento_ref = p_id_evento
      AND estado = 'EMITIDO';

    IF v_ventas = 0 THEN
        RAISE_APPLICATION_ERROR(-20003, 'El evento ' || p_id_evento || ' no tiene ventas emitidas.');
    END IF;

    -- Registro de la liquidación
    INSERT INTO liquidacion_organizador (id_organizador_ref, id_evento_ref, monto_bruto,
                                         monto_comision, monto_neto, fecha_liquidacion,
                                         estado, id_usuario_aprueba)
    VALUES (p_id_organizador, p_id_evento, v_bruto, v_comision, v_bruto - v_comision,
            SYSDATE, 'APROBADA', p_id_usuario)
    RETURNING id_liquidacion INTO p_id_liquidacion;

    -- Línea de auditoría (misma transacción)
    INSERT INTO auditoria_operacion (id_usuario, operacion, tabla_afectada, id_registro,
                                     fecha_operacion, detalle)
    VALUES (p_id_usuario, 'APROBAR', 'LIQUIDACION_ORGANIZADOR', p_id_liquidacion, SYSDATE,
            'Liquidación evento ' || p_id_evento || ' neto S/ ' ||
            TO_CHAR(v_bruto - v_comision, 'FM9999990.00'));

    COMMIT;

    DBMS_OUTPUT.PUT_LINE('Liquidación ' || p_id_liquidacion || ' | evento ' || p_id_evento ||
                         ' | ventas ' || v_ventas || ' | bruto S/ ' || v_bruto ||
                         ' | comisión S/ ' || v_comision ||
                         ' | neto S/ ' || (v_bruto - v_comision));
EXCEPTION
    WHEN DUP_VAL_ON_INDEX THEN          -- otra sesión liquidó el mismo evento a la vez
        ROLLBACK;
        RAISE_APPLICATION_ERROR(-20002, 'El evento ' || p_id_evento || ' ya fue liquidado.');
    WHEN OTHERS THEN                    -- cualquier error: deshacer todo
        ROLLBACK;
        RAISE;
END sp_liquidar_evento;
/

-- Verificar que compiló sin errores (STATUS = VALID)
SELECT object_name, object_type, status FROM user_objects WHERE object_name = 'SP_LIQUIDAR_EVENTO';
-- >>> CAPTURA: 05_procedimiento_creado.png

-- =====================================================================
-- PRUEBAS (ejecutar una por una)
-- =====================================================================

-- P0. Estado antes: el evento 37 no tiene liquidación y suma sus comprobantes
SELECT COUNT(*) AS liquidaciones_ev37 FROM liquidacion_organizador WHERE id_evento_ref = 37;
SELECT COUNT(*) AS ventas, SUM(monto_total) AS bruto, SUM(monto_comision) AS comision
FROM comprobante_pago WHERE id_evento_ref = 37 AND estado = 'EMITIDO';
-- >>> CAPTURA: 05_antes.png

-- P1. Caso correcto: evento 37 (organizador 7), aprobado por usuario 1 (ADMIN_FINANZAS)
DECLARE
    v_id NUMBER;
BEGIN
    sp_liquidar_evento(p_id_evento => 37, p_id_organizador => 7,
                       p_id_usuario => 1, p_id_liquidacion => v_id);
END;
/
-- >>> CAPTURA: 05_liquidacion_ok.png

-- P2. Verificación: liquidación creada (neto = bruto - comisión) y su auditoría
SELECT id_liquidacion, id_evento_ref, monto_bruto, monto_comision, monto_neto, estado
FROM liquidacion_organizador WHERE id_evento_ref = 37;
SELECT id_auditoria, id_usuario, operacion, tabla_afectada, fecha_operacion, detalle
FROM auditoria_operacion
WHERE tabla_afectada = 'LIQUIDACION_ORGANIZADOR'
ORDER BY id_auditoria DESC FETCH FIRST 1 ROWS ONLY;
-- >>> CAPTURA: 05_verificacion.png

-- P3. Error: liquidar otra vez el evento 37 (regla 2 -> ORA-20002)
DECLARE
    v_id NUMBER;
BEGIN
    sp_liquidar_evento(37, 7, 1, v_id);
END;
/
-- >>> CAPTURA: 05_error_duplicado.png

-- P4. Error: un auditor (usuario 8) intenta liquidar (regla 1 -> ORA-20001)
DECLARE
    v_id NUMBER;
BEGIN
    sp_liquidar_evento(38, 8, 8, v_id);
END;
/
-- >>> CAPTURA: 05_error_permiso.png

-- P5. Error: evento 39 fue cancelado y tiene reembolsos (regla 4 -> ORA-20004)
DECLARE
    v_id NUMBER;
BEGIN
    sp_liquidar_evento(39, 9, 1, v_id);
END;
/
-- >>> CAPTURA: 05_error_reembolsos.png

-- P6. Error: evento inexistente (regla 3 -> ORA-20003)
DECLARE
    v_id NUMBER;
BEGIN
    sp_liquidar_evento(999, 1, 1, v_id);
END;
/
-- >>> CAPTURA: 05_error_sin_ventas.png
