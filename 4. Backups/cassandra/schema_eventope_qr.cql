
CREATE KEYSPACE eventope_qr WITH replication = {'class': 'NetworkTopologyStrategy', 'dc_lima': '2'}  AND durable_writes = true;

CREATE TYPE eventope_qr.evento_resumen (
    nombre text,
    lugar text,
    fecha_hora timestamp
);

CREATE FUNCTION eventope_qr.fn_contar_resultado(estado map<text, int>, resultado text)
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

CREATE FUNCTION eventope_qr.fn_texto_rechazo(estado map<text, int>)
    CALLED ON NULL INPUT
    RETURNS text
    LANGUAGE java
    AS $$
    int ok = estado.containsKey("PERMITIDO") ? (Integer) estado.get("PERMITIDO") : 0;
    int no = estado.containsKey("RECHAZADO") ? (Integer) estado.get("RECHAZADO") : 0;
    if (ok + no == 0) return "sin escaneos";
    return ok + " permitidos, " + no + " rechazados (" + Math.round(1000.0 * no / (ok + no)) / 10.0 + "% rechazo)";
  $$;

CREATE AGGREGATE eventope_qr.agg_resumen_puerta(text)
    SFUNC fn_contar_resultado
    STYPE map<text, int>
    FINALFUNC fn_texto_rechazo
    INITCOND {};

CREATE TABLE eventope_qr.accesos_por_entrada (
    id_entrada int,
    fecha_hora timestamp,
    id_evento int,
    puerta text,
    resultado text,
    PRIMARY KEY (id_entrada, fecha_hora)
) WITH CLUSTERING ORDER BY (fecha_hora DESC)
    AND additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 3: escaneos de una entrada'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 0
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';

CREATE TABLE eventope_qr.accesos_por_evento_dia (
    id_evento int,
    fecha date,
    hora_ingreso timestamp,
    id_entrada int,
    id_cliente int,
    puerta text,
    resultado text,
    PRIMARY KEY ((id_evento, fecha), hora_ingreso, id_entrada)
) WITH CLUSTERING ORDER BY (hora_ingreso DESC, id_entrada ASC)
    AND additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 2: ingresos de un evento en un día'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 0
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';

CREATE TABLE eventope_qr.alertas_fraude_por_evento (
    id_evento int,
    fecha_hora timestamp,
    id_entrada int,
    id_cliente int,
    puerta text,
    tipo_alerta text,
    PRIMARY KEY (id_evento, fecha_hora, id_entrada)
) WITH CLUSTERING ORDER BY (fecha_hora DESC, id_entrada ASC)
    AND additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 4: alertas de fraude de un evento'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 0
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';

CREATE CUSTOM INDEX sai_alerta_tipo ON eventope_qr.alertas_fraude_por_evento (tipo_alerta) USING 'sai';

CREATE TABLE eventope_qr.entradas_por_cliente (
    id_cliente int,
    fecha_compra timestamp,
    id_entrada int,
    codigo_entrada text,
    estado text,
    evento frozen<evento_resumen>,
    id_evento int,
    precio decimal,
    zona text,
    PRIMARY KEY (id_cliente, fecha_compra, id_entrada)
) WITH CLUSTERING ORDER BY (fecha_compra DESC, id_entrada ASC)
    AND additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 7: mis entradas'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 0
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';

CREATE CUSTOM INDEX sai_entrada_estado ON eventope_qr.entradas_por_cliente (estado) USING 'sai';

CREATE TABLE eventope_qr.escaneos_por_puerta (
    id_evento int,
    puerta text,
    fecha_hora timestamp,
    id_entrada int,
    resultado text,
    PRIMARY KEY ((id_evento, puerta), fecha_hora, id_entrada)
) WITH CLUSTERING ORDER BY (fecha_hora DESC, id_entrada ASC)
    AND additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 5: carga de una puerta'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 0
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';

CREATE TABLE eventope_qr.qr_tokens_activos (
    codigo_qr uuid PRIMARY KEY,
    emitido timestamp,
    id_cliente int,
    id_entrada int,
    id_evento int,
    usado boolean
) WITH additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 1: validar el QR escaneado en puerta'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 2592000
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';

CREATE TABLE eventope_qr.ventas_por_hora_evento (
    id_evento int,
    hora_venta timestamp,
    id_transaccion int,
    cantidad int,
    estado text,
    fecha timestamp,
    monto decimal,
    PRIMARY KEY (id_evento, hora_venta, id_transaccion)
) WITH CLUSTERING ORDER BY (hora_venta DESC, id_transaccion ASC)
    AND additional_write_policy = '99p'
    AND allow_auto_snapshot = true
    AND bloom_filter_fp_chance = 0.01
    AND caching = {'keys': 'ALL', 'rows_per_partition': 'NONE'}
    AND cdc = false
    AND comment = 'Pregunta 6: curva de ventas de un evento'
    AND compaction = {'class': 'org.apache.cassandra.db.compaction.SizeTieredCompactionStrategy', 'max_threshold': '32', 'min_threshold': '4'}
    AND compression = {'chunk_length_in_kb': '16', 'class': 'org.apache.cassandra.io.compress.LZ4Compressor'}
    AND memtable = 'default'
    AND crc_check_chance = 1.0
    AND default_time_to_live = 0
    AND extensions = {}
    AND gc_grace_seconds = 864000
    AND incremental_backups = true
    AND max_index_interval = 2048
    AND memtable_flush_period_in_ms = 0
    AND min_index_interval = 128
    AND read_repair = 'BLOCKING'
    AND speculative_retry = '99p';
