-- 6. Data.sql | EventoPe | Oracle AI Database 26ai Free
-- Autor: Leo | Propósito: poblar las 7 tablas con datos COHERENTES con PostgreSQL.
--
-- Cómo se logra la coherencia sin conectar los motores: los datos de PostgreSQL
-- se generaron con fórmulas fijas (ver 3.1 Postgresql/6. Data.sql). Aquí se usan
-- las MISMAS fórmulas, así la transacción 1 / cliente 1 / evento 1 coinciden:
--   evento de la transacción t   = MOD(t-1, 40) + 1
--   cliente de la transacción t  = MOD(t*7, 500) + 1
--   zona (k) de sus entradas     = MOD(t, 3) + 1  (1 General, 2 Preferencial, 3 VIP)
--   n.º de entradas              = 2 si t <= 200, si no 1
--   precio de la zona            = ROUND((40 + MOD(evento,5)*10) * {1.0 | 1.8 | 3.0}, 2)
--   comisión                     = 3%, 4% o 5% según MOD(t,3) -> plan 1, 2 o 3
--   estado PG                    = ANULADA si MOD(t,25)=0; PENDIENTE si MOD(t,20)=0; si no PAGADA
--   eventos CANCELADOS: 13, 26, 39 | PROGRAMADOS: 38, 40 | FINALIZADOS: el resto
--   fecha de la compra/emisión   = día del evento (2026-02-01 + 8e) 08:00 − (1 + MOD(t*37, LEAST(60, 27+8e))) días
--                                  + MOD(t*13, 600) minutos  -> siempre ANTES del evento (corregido 03/12/2026)
-- Las transacciones PENDIENTES (24) no generan comprobante -> 576 comprobantes.
--
-- PARA VOLVER A CARGAR (esquema con datos), como eventope_owner, antes de este archivo:
--   DELETE FROM auditoria_operacion; DELETE FROM reembolso; DELETE FROM liquidacion_organizador;
--   DELETE FROM comprobante_pago; DELETE FROM comision_config; DELETE FROM usuario_interno;
--   DELETE FROM rol; COMMIT;
-- (DELETE y no TRUNCATE: TRUNCATE falla en tablas padre con llaves foráneas habilitadas)
-- Después, para la liquidación 34 (evento 37), volver a ejecutar la prueba exitosa de
-- "4. Procedure_Functions.sql".
--
-- DÓNDE EJECUTAR: SQL Developer, conexión "eventope_owner", F5 (script completo).
-- Volúmenes esperados: rol 5, usuario_interno 12, comision_config 3,
--   comprobante_pago 576, reembolso 69, liquidacion_organizador 33,
--   auditoria_operacion 771 (resultado real del 01/12/2026; principales >= 500).
-- El evento 20 no se liquida: todas sus transacciones en PG (20, 60, 100, ...)
-- son múltiplos de 20 -> PENDIENTES o ANULADAS, no tiene ventas emitidas.

-- 6.1 Roles internos (5)
INSERT INTO rol (id_rol, nombre, descripcion) VALUES (1, 'ADMIN_FINANZAS',    'Aprueba liquidaciones y configura comisiones');
INSERT INTO rol (id_rol, nombre, descripcion) VALUES (2, 'ANALISTA_FINANZAS', 'Emite y anula comprobantes');
INSERT INTO rol (id_rol, nombre, descripcion) VALUES (3, 'TESORERIA',         'Aprueba y paga reembolsos');
INSERT INTO rol (id_rol, nombre, descripcion) VALUES (4, 'AUDITOR',           'Solo lectura de operaciones y bitácora');
INSERT INTO rol (id_rol, nombre, descripcion) VALUES (5, 'SOPORTE',           'Atiende consultas de clientes y organizadores');

-- 6.2 Usuarios internos (12): 1-2 admin, 3-5 analistas, 6-7 tesorería, 8-9 auditores, 10-12 soporte
INSERT INTO usuario_interno (id_usuario, id_rol, nombres, correo, fecha_alta)
SELECT LEVEL,
       CASE WHEN LEVEL <= 2 THEN 1 WHEN LEVEL <= 5 THEN 2 WHEN LEVEL <= 7 THEN 3
            WHEN LEVEL <= 9 THEN 4 ELSE 5 END,
       CASE LEVEL WHEN 1 THEN 'Patricia Salazar' WHEN 2 THEN 'Ricardo Montes'
                  WHEN 3 THEN 'Daniela Ccori'    WHEN 4 THEN 'Hugo Palacios'
                  WHEN 5 THEN 'Milagros Tello'   WHEN 6 THEN 'Óscar Ventura'
                  WHEN 7 THEN 'Gabriela Núñez'   WHEN 8 THEN 'Renato Cárdenas'
                  WHEN 9 THEN 'Lorena Apaza'     WHEN 10 THEN 'Javier Poma'
                  WHEN 11 THEN 'Fiorella Luna'   ELSE 'Kevin Ayala' END,
       'interno' || LEVEL || '@eventope.pe',
       DATE '2025-10-01' + LEVEL * 7
FROM dual CONNECT BY LEVEL <= 12;

-- 6.3 Planes de comisión (3): coinciden con el 3% / 4% / 5% usado en PostgreSQL
INSERT INTO comision_config (id_comision, nombre_plan, porcentaje, vigente_desde) VALUES (1, 'BASICO',   3, DATE '2026-01-01');
INSERT INTO comision_config (id_comision, nombre_plan, porcentaje, vigente_desde) VALUES (2, 'ESTANDAR', 4, DATE '2026-01-01');
INSERT INTO comision_config (id_comision, nombre_plan, porcentaje, vigente_desde) VALUES (3, 'PREMIUM',  5, DATE '2026-01-01');
COMMIT;

-- 6.4 Comprobantes de pago (576): uno por transacción PAGADA o ANULADA de PostgreSQL
DECLARE
  v_id      NUMBER := 0;
  v_ev      NUMBER;
  v_k       NUMBER;
  v_precio  NUMBER(12,2);
  v_total   NUMBER(12,2);
  v_estado  VARCHAR2(10);
BEGIN
  FOR t IN 1 .. 600 LOOP
    IF MOD(t, 25) = 0 THEN
      v_estado := 'ANULADO';
    ELSIF MOD(t, 20) = 0 THEN
      CONTINUE;                       -- PENDIENTE en PG: aún no se emite comprobante
    ELSE
      v_estado := 'EMITIDO';
    END IF;

    v_ev     := MOD(t - 1, 40) + 1;
    v_k      := MOD(t, 3) + 1;
    v_precio := ROUND((40 + MOD(v_ev, 5) * 10) *
                      CASE v_k WHEN 1 THEN 1.0 WHEN 2 THEN 1.8 ELSE 3.0 END, 2);
    v_total  := v_precio * CASE WHEN t <= 200 THEN 2 ELSE 1 END;
    v_id     := v_id + 1;

    INSERT INTO comprobante_pago (id_comprobante, id_transaccion_ref, id_cliente_ref,
                                  id_evento_ref, id_comision, tipo, serie, numero,
                                  monto_total, igv, monto_comision, fecha_emision, estado)
    VALUES (v_id, t, MOD(t * 7, 500) + 1, v_ev, MOD(t, 3) + 1,
            CASE WHEN MOD(t, 10) = 0 THEN 'FACTURA' ELSE 'BOLETA' END,
            CASE WHEN MOD(t, 10) = 0 THEN 'F001' ELSE 'B001' END,
            t,
            v_total,
            ROUND(v_total * 18 / 118, 2),                       -- IGV incluido en el precio
            ROUND(v_total * (3 + MOD(t, 3)) / 100, 2),          -- misma fórmula que PG
            -- = fecha de la compra en PG: 1 a 60 días ANTES del evento (nunca antes del 05/01/2026)
            DATE '2026-02-01' + 8/24 + (8 * v_ev - (1 + MOD(t * 37, LEAST(60, 27 + 8 * v_ev))))
                 + MOD(t * 13, 600) / 1440,
            v_estado);
  END LOOP;
  COMMIT;
END;
/

-- 6.5 Reembolsos: compras anuladas + compras de eventos cancelados (13, 26, 39)
INSERT INTO reembolso (id_reembolso, id_comprobante, monto, motivo, fecha_solicitud,
                       estado, id_usuario_aprueba)
SELECT ROW_NUMBER() OVER (ORDER BY c.id_comprobante),
       c.id_comprobante,
       c.monto_total,
       CASE WHEN c.estado = 'ANULADO' THEN 'COMPRA_ANULADA' ELSE 'EVENTO_CANCELADO' END,
       CASE WHEN c.estado = 'ANULADO' THEN TRUNC(c.fecha_emision) + 1
            ELSE GREATEST(TRUNC(c.fecha_emision) + 1, DATE '2026-02-01' + c.id_evento_ref * 8 - 5) END,
       CASE WHEN c.id_evento_ref = 39 AND c.estado = 'EMITIDO' THEN 'APROBADO' ELSE 'PAGADO' END,
       MOD(c.id_comprobante, 2) + 6                       -- tesorería (usuarios 6 y 7)
FROM comprobante_pago c
WHERE c.estado = 'ANULADO'
   OR c.id_evento_ref IN (13, 26, 39);
COMMIT;

-- 6.6 Liquidaciones (33): eventos FINALIZADOS 1..36 con ventas emitidas
-- (sin los cancelados 13 y 26, y sin el 20, que no tiene ventas emitidas).
-- El evento 37 (finalizado) se deja SIN liquidar para la demo del procedimiento (4.).
INSERT INTO liquidacion_organizador (id_liquidacion, id_organizador_ref, id_evento_ref,
                                     monto_bruto, monto_comision, monto_neto,
                                     fecha_liquidacion, estado, id_usuario_aprueba)
SELECT ROW_NUMBER() OVER (ORDER BY c.id_evento_ref),
       MOD(c.id_evento_ref - 1, 10) + 1,                  -- organizador del evento (fórmula PG)
       c.id_evento_ref,
       SUM(c.monto_total),
       SUM(c.monto_comision),
       SUM(c.monto_total) - SUM(c.monto_comision),
       DATE '2026-02-01' + c.id_evento_ref * 8 + 3,       -- 3 días después del evento
       CASE WHEN c.id_evento_ref <= 30 THEN 'PAGADA' ELSE 'APROBADA' END,
       MOD(c.id_evento_ref, 2) + 1                        -- admin de finanzas (usuarios 1 y 2)
FROM comprobante_pago c
WHERE c.estado = 'EMITIDO'
  AND c.id_evento_ref BETWEEN 1 AND 36
  AND c.id_evento_ref NOT IN (13, 26)
GROUP BY c.id_evento_ref;
COMMIT;

-- 6.7 Bitácora de auditoría (771): se deriva de las operaciones anteriores,
-- por eso cae en los 4 fragmentos trimestrales de forma natural.
INSERT INTO auditoria_operacion (id_auditoria, id_usuario, operacion, tabla_afectada,
                                 id_registro, fecha_operacion, detalle)
SELECT ROW_NUMBER() OVER (ORDER BY fecha, tabla, id_reg, op), usr, op, tabla, id_reg, fecha, det
FROM (
  -- emisión automática de cada comprobante (usuario NULL = sistema)
  SELECT CAST(NULL AS NUMBER) AS usr, 'INSERT' AS op, 'COMPROBANTE_PAGO' AS tabla, id_comprobante AS id_reg,
         fecha_emision AS fecha, 'Emisión ' || serie || '-' || numero AS det
  FROM comprobante_pago
  UNION ALL
  -- anulación hecha por un analista
  SELECT MOD(id_comprobante, 3) + 3, 'ANULAR', 'COMPROBANTE_PAGO', id_comprobante,
         fecha_emision + 2/24, 'Anulación por compra anulada en PG'
  FROM comprobante_pago WHERE estado = 'ANULADO'
  UNION ALL
  -- solicitud de reembolso
  SELECT NULL, 'INSERT', 'REEMBOLSO', id_reembolso, fecha_solicitud + 9/24,
         'Solicitud ' || motivo || ' S/ ' || TO_CHAR(monto, 'FM99990.00')
  FROM reembolso
  UNION ALL
  -- aprobación del reembolso por tesorería
  SELECT id_usuario_aprueba, 'APROBAR', 'REEMBOLSO', id_reembolso, fecha_solicitud + 1 + 11/24,
         'Reembolso ' || estado
  FROM reembolso WHERE estado IN ('APROBADO','PAGADO')
  UNION ALL
  -- aprobación de liquidaciones
  SELECT id_usuario_aprueba, 'APROBAR', 'LIQUIDACION_ORGANIZADOR', id_liquidacion,
         fecha_liquidacion + 10/24, 'Liquidación evento ' || id_evento_ref || ' neto S/ ' ||
         TO_CHAR(monto_neto, 'FM9999990.00')
  FROM liquidacion_organizador
);
COMMIT;

-- 6.8 Reajustar los contadores IDENTITY (se insertaron IDs explícitos)
ALTER TABLE rol                     MODIFY id_rol         GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE usuario_interno         MODIFY id_usuario     GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE comision_config         MODIFY id_comision    GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE comprobante_pago        MODIFY id_comprobante GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE reembolso               MODIFY id_reembolso   GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE liquidacion_organizador MODIFY id_liquidacion GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);
ALTER TABLE auditoria_operacion     MODIFY id_auditoria   GENERATED BY DEFAULT ON NULL AS IDENTITY (START WITH LIMIT VALUE);

-- =====================================================================
-- 6.9 Verificación
-- =====================================================================
SELECT 'rol' AS tabla, COUNT(*) AS filas FROM rol
UNION ALL SELECT 'usuario_interno',         COUNT(*) FROM usuario_interno
UNION ALL SELECT 'comision_config',         COUNT(*) FROM comision_config
UNION ALL SELECT 'comprobante_pago',        COUNT(*) FROM comprobante_pago
UNION ALL SELECT 'reembolso',               COUNT(*) FROM reembolso
UNION ALL SELECT 'liquidacion_organizador', COUNT(*) FROM liquidacion_organizador
UNION ALL SELECT 'auditoria_operacion',     COUNT(*) FROM auditoria_operacion;
-- >>> CAPTURA: 03_data_conteos.png

-- Filas por fragmento (partición) de auditoria_operacion
SELECT 'audit_2026_q1' AS particion, COUNT(*) AS filas FROM auditoria_operacion PARTITION (audit_2026_q1)
UNION ALL SELECT 'audit_2026_q2', COUNT(*) FROM auditoria_operacion PARTITION (audit_2026_q2)
UNION ALL SELECT 'audit_2026_q3', COUNT(*) FROM auditoria_operacion PARTITION (audit_2026_q3)
UNION ALL SELECT 'audit_2026_q4', COUNT(*) FROM auditoria_operacion PARTITION (audit_2026_q4)
UNION ALL SELECT 'audit_max',     COUNT(*) FROM auditoria_operacion PARTITION (audit_max);
-- >>> CAPTURA: 03_data_particiones.png

-- Coherencia con PostgreSQL: estos 3 números deben ser IGUALES a los de pgAdmin
SELECT COUNT(*) AS comprobantes, SUM(monto_total) AS total_ventas, SUM(monto_comision) AS total_comision
FROM comprobante_pago;
-- >>> CAPTURA: 03_coherencia_oracle.png
--
-- En pgAdmin (base eventope), ejecutar:
--   SELECT COUNT(*) AS transacciones, SUM(monto_total) AS total_ventas, SUM(comision) AS total_comision
--   FROM eventope.transaccion_compra
--   WHERE id_transaccion <= 600 AND estado <> 'PENDIENTE';
-- >>> CAPTURA: 03_coherencia_pg.png
