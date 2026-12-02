-- 4. Procedure_Functions.cql | EventoPe | Apache Cassandra 5.0.9
-- Autor: Leo | Propósito: lógica en el servidor. Cassandra no tiene procedimientos
-- almacenados; sus equivalentes son:
--   (A) FUNCIÓN y AGREGADO definidos por el usuario (UDF/UDA, en Java dentro de Cassandra):
--       agg_resumen_puerta(resultado) -> "N permitidos, M rechazados (x% rechazo)"
--   (B) FLUJO DE VALIDACIÓN EN PUERTA (el "procedimiento" del negocio):
--       QR dinámico con TTL + transacción ligera (LWT, IF ...) que impide el doble ingreso
--       + BATCH que registra el ingreso en las 3 tablas de accesos a la vez.
-- (UDF habilitadas en docker-compose.yml: user_defined_functions_enabled: true)
--
-- DÓNDE EJECUTAR (PowerShell, carpeta "3.4 Cassandra"):
--   docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/4. Procedure_Functions.cql"

USE eventope_qr;

-- ===========================================================================
-- (A) Agregado propio: resumen de una partición de accesos
-- ===========================================================================
-- Función de estado: va contando cuántas filas hay de cada resultado
CREATE OR REPLACE FUNCTION fn_contar_resultado(estado map<text, int>, resultado text)
  CALLED ON NULL INPUT
  RETURNS map<text, int>
  LANGUAGE java
  AS $$
    if (resultado != null) {
      Integer n = (Integer) estado.get(resultado);
      estado.put(resultado, n == null ? 1 : n + 1);
    }
    return estado;
  $$;

-- Función final: arma el texto con el porcentaje de rechazo
CREATE OR REPLACE FUNCTION fn_texto_rechazo(estado map<text, int>)
  CALLED ON NULL INPUT
  RETURNS text
  LANGUAGE java
  AS $$
    int ok = estado.containsKey("PERMITIDO") ? (Integer) estado.get("PERMITIDO") : 0;
    int no = estado.containsKey("RECHAZADO") ? (Integer) estado.get("RECHAZADO") : 0;
    if (ok + no == 0) return "sin escaneos";
    return ok + " permitidos, " + no + " rechazados (" + Math.round(1000.0 * no / (ok + no)) / 10.0 + "% rechazo)";
  $$;

CREATE OR REPLACE AGGREGATE agg_resumen_puerta(text)
  SFUNC fn_contar_resultado
  STYPE map<text, int>
  FINALFUNC fn_texto_rechazo
  INITCOND {};

-- Uso: ¿cómo le fue a cada puerta del evento 7? (una partición por puerta)
SELECT puerta, agg_resumen_puerta(resultado) AS resumen FROM escaneos_por_puerta
 WHERE id_evento = 7 AND puerta = 'PUERTA_GENERAL';
SELECT puerta, agg_resumen_puerta(resultado) AS resumen FROM escaneos_por_puerta
 WHERE id_evento = 7 AND puerta = 'PUERTA_PREFERENCIAL';
SELECT puerta, agg_resumen_puerta(resultado) AS resumen FROM escaneos_por_puerta
 WHERE id_evento = 7 AND puerta = 'PUERTA_VIP';
-- >>> CAPTURA: 05_agregado_puerta.png
SELECT function_name, argument_types, return_type FROM system_schema.functions WHERE keyspace_name = 'eventope_qr';
SELECT aggregate_name, state_func, final_func FROM system_schema.aggregates WHERE keyspace_name = 'eventope_qr';
-- >>> CAPTURA: 05_funciones_creadas.png

-- ===========================================================================
-- (B) Validación en puerta del evento 40 (PROGRAMADO), entrada 40 del cliente 281
-- ===========================================================================
-- B1. La app del asistente emite un QR NUEVO que vive solo 30 s (rotación anti-captura):
--     cada 30 s aparece otro codigo_qr y el anterior caduca solo (TTL), sin DELETE.
INSERT INTO qr_tokens_activos (codigo_qr, id_entrada, id_evento, id_cliente, emitido, usado)
VALUES (a0e0b0c0-0040-4000-8000-000000000040, 40, 40, 281, toTimestamp(now()), false)
USING TTL 30;
SELECT codigo_qr, id_entrada, usado, TTL(usado) AS segundos_de_vida, WRITETIME(usado) AS escrito_microseg
  FROM qr_tokens_activos WHERE codigo_qr = a0e0b0c0-0040-4000-8000-000000000040;
-- >>> CAPTURA: 05_qr_ttl.png

-- B2. Puerta GENERAL escanea el QR: transacción ligera (LWT, Paxos entre los nodos).
--     Solo se aplica SI el token todavía no fue usado -> [applied] = True
UPDATE qr_tokens_activos USING TTL 30 SET usado = true
 WHERE codigo_qr = a0e0b0c0-0040-4000-8000-000000000040 IF usado = false;

-- B3. Alguien pasó una captura de pantalla del mismo QR a otra puerta:
--     mismo UPDATE -> [applied] = False y Cassandra muestra que ya estaba usado
UPDATE qr_tokens_activos USING TTL 30 SET usado = true
 WHERE codigo_qr = a0e0b0c0-0040-4000-8000-000000000040 IF usado = false;
-- >>> CAPTURA: 05_lwt_doble_ingreso.png

-- B4. El ingreso válido se registra en las 3 tablas de accesos A LA VEZ (BATCH "logged":
--     o se escriben todas o ninguna) y el intento rechazado va a alertas de fraude.
BEGIN BATCH
  INSERT INTO accesos_por_evento_dia (id_evento, fecha, hora_ingreso, id_entrada, id_cliente, puerta, resultado)
  VALUES (40, '2026-12-18', '2026-12-18 18:30:00-0500', 40, 281, 'PUERTA_GENERAL', 'PERMITIDO');
  INSERT INTO accesos_por_entrada (id_entrada, fecha_hora, id_evento, puerta, resultado)
  VALUES (40, '2026-12-18 18:30:00-0500', 40, 'PUERTA_GENERAL', 'PERMITIDO');
  INSERT INTO escaneos_por_puerta (id_evento, puerta, fecha_hora, id_entrada, resultado)
  VALUES (40, 'PUERTA_GENERAL', '2026-12-18 18:30:00-0500', 40, 'PERMITIDO');
  INSERT INTO accesos_por_entrada (id_entrada, fecha_hora, id_evento, puerta, resultado)
  VALUES (40, '2026-12-18 18:31:00-0500', 40, 'PUERTA_VIP', 'RECHAZADO');
  INSERT INTO escaneos_por_puerta (id_evento, puerta, fecha_hora, id_entrada, resultado)
  VALUES (40, 'PUERTA_VIP', '2026-12-18 18:31:00-0500', 40, 'RECHAZADO');
  INSERT INTO alertas_fraude_por_evento (id_evento, fecha_hora, id_entrada, tipo_alerta, puerta, id_cliente)
  VALUES (40, '2026-12-18 18:31:00-0500', 40, 'QR_DUPLICADO', 'PUERTA_VIP', 281);
APPLY BATCH;

SELECT fecha_hora, puerta, resultado FROM accesos_por_entrada WHERE id_entrada = 40;
SELECT fecha_hora, tipo_alerta, puerta FROM alertas_fraude_por_evento WHERE id_evento = 40;
-- >>> CAPTURA: 05_ingreso_registrado.png

-- B5. Pasados 30 s el QR ya no existe (expiró solo). En PowerShell:
--   Start-Sleep 31; docker exec cass1 cqlsh -u cassandra -p cassandra -e "SELECT * FROM eventope_qr.qr_tokens_activos WHERE codigo_qr = a0e0b0c0-0040-4000-8000-000000000040"
-- Esperado: (0 rows)
-- >>> CAPTURA: 05_qr_expirado.png
