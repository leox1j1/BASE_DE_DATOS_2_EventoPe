# 3.4 Cassandra — EventoPe (QR dinámico y control de acceso)

Motor: Apache Cassandra **5.0.9**, 2 nodos (`cass1`, `cass2`) en Docker Desktop, data center `dc_lima`,
keyspace `eventope_qr` con `NetworkTopologyStrategy` RF=2. Cliente gráfico **DbGate** (http://localhost:3000),
como en la guía S14. Todo se levanta con `docker-compose.yml` (esta carpeta se monta en `/scripts`).

Tablas (7, una por consulta): `qr_tokens_activos` (TTL), `accesos_por_evento_dia` (partición `(id_evento, fecha)`),
`accesos_por_entrada`, `alertas_fraude_por_evento`, `escaneos_por_puerta`, `ventas_por_hora_evento`,
`entradas_por_cliente` (con UDT `evento_resumen`). Mismos IDs que PostgreSQL; el `codigo_qr` nace aquí.

## Antes de empezar
- Docker Desktop abierto ("Engine running"). Cerrar Oracle y los clústeres de MongoDB de prueba (RAM).
- PowerShell en esta carpeta: `cd "...\3. Scripts\3.4 Cassandra"`
- `docker compose up -d` y esperar a que `docker compose ps` muestre **cass1 y cass2 "healthy"** (~2–3 min la 1.ª vez).
- Antes del script 1, `docker exec cass1 nodetool status` debe mostrar **2 filas `UN`** (cass2 pasa unos
  2 min en `UJ` = uniéndose). Si cqlsh dice `Bad credentials` recién creado el clúster, esperar 30 s
  y repetir: Cassandra crea el usuario `cassandra` unos segundos después de arrancar.
- Al terminar: `docker compose stop` (no borra datos).

## Orden de ejecución
| # | Archivo | Comando (PowerShell) |
|---|---|---|
| 1 | `1. Base_datos.cql` | `docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/1. Base_datos.cql"` |
| 2 | `2. Tablas.cql` | `docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/2. Tablas.cql"` |
| 3 | `6. Data.cql` | `docker exec -it cass1 cqlsh -u cassandra -p cassandra -f "/scripts/6. Data.cql"` (CSV en `datos/`, generados por `datos/generar_datos.py`) |
| 4 | `3. Indices.cql` | `docker exec cass1 python3 /scripts/datos/generar_prueba_indices.py` y luego el `.cql` igual que arriba |
| 5 | `4. Procedure_Functions.cql` | igual que arriba (+ comando de la parte B5 a los 30 s) |
| 6 | `5. Usuario.cql` | Parte A en cqlsh interactivo (contraseñas propias), parte B con `-f`, partes C y D en PowerShell |
| 7 | `7. Backups_Restore.cql` | desde aquí con `-u u_admin_cass` (pide la contraseña); snapshot, copia a `C:\backups\cassandra`, TRUNCATE + `nodetool import` |
| 8 | `Replicacion/Scripts/1_Estado_Replicas.cql` → `2_Nodo_Caido.cql` → `3_Nodo_Recuperado.cql` | `docker stop/start` de un nodo entre script y script (indicado en cada archivo) |
| 9 | `Fragmentacion/Scripts/1_Fragmentacion_Hash.cql` | keyspace de prueba RF=1 + `nodetool getendpoints/tablestats` |
| 10 | `Scripts/1_Consultas_CQL.cql` | `docker exec -it cass1 cqlsh -u u_analista_cass -f "/scripts/Scripts/1_Consultas_CQL.cql"`: las 7 preguntas Q1–Q7, cada una sobre UNA partición |

DbGate: New connection → Apache Cassandra → Server `cass1`, Port `9042`, Local Data Center `dc_lima`,
usuario `cassandra` (antes del script 5) o `u_admin_cass` (después).

Notas:
- cqlsh muestra las horas en UTC (`+0000`): 23:30 UTC = 18:30 en Lima.
- `qr_tokens_activos` tiene TTL de 30 días: si los tokens expiran, volver a ejecutar `6. Data.cql`.
- El script 4 agrega 1 ingreso y 1 rechazo de la entrada 40 (por eso luego hay 801/802 accesos y 241 alertas).
- Corrección del 02/12/2026: los CSV tenían horas con desfase `-0500` y `cqlsh COPY FROM` lo aplicó al revés
  (horas 10 h antes). El generador ahora escribe en UTC (`+0000`) y los datos se recargaron (TRUNCATE + `6. Data.cql`).
  Las capturas 03–09 tomadas antes muestran esas horas antiguas; conteos e IDs no cambian.
- Recarga del 03/12/2026: además, las fechas de compra ahora son siempre ANTERIORES a su evento (corrección en
  los 4 generadores). Datos recargados con TRUNCATE + `6. Data.cql`; las consultas `10_q1`–`10_q8` ya usan
  estos datos (Q6: ventas del evento 1 entre el 07/01 y el 06/02, total 1980.00 = PostgreSQL).
- Los respaldos (`.tgz`, `schema_eventope_qr.cql`) viven en `C:\backups\cassandra`, fuera del repo.

## Resultados reales (02/12/2026)
- Datos: 800 tokens QR, 800 accesos (560 PERMITIDOS = 560 entradas USADAS en PostgreSQL + 240 rechazados),
  240 alertas, 600 ventas, 800 entradas de clientes; entrada 1 = cliente 8, `EVP-00001-C4CA42` (igual que PG).
- Índices (100 000 filas, TRACING): ALLOW FILTERING 1 637 604 µs (lee 100 000 filas) → SAI 125 856 µs
  (lee 2) → consulta por clave de partición 5 873 µs.
- Funciones: agregado `agg_resumen_puerta` (evento 7, puerta VIP: 46.2 % de rechazo); QR con TTL 30 s
  expirado; LWT `IF usado = false`: 1.er escaneo True, captura de pantalla False.
- Usuarios: 4 usuarios + 3 roles con pruebas permitido/denegado; `cassandra` desactivado.
- Respaldo: snapshot en 2 nodos → TRUNCATE (0 filas) → `nodetool import` → 802 = 802.
- Replicación: con cass2 caído, `ALL` falla (1 réplica viva) y `ONE` funciona; hint guardado para cass2
  y entregado al volver (la fila escrita sin él aparece leyendo solo desde cass2).
- Fragmentación (keyspace RF=1): cass1 282 + cass2 278 = 560 particiones; Owns 48.8 % / 51.2 %;
  con un nodo caído se pierde su fragmento.

Evidencias en `evidencias/` (00 docker, 01 base, 02 tablas, 03 datos, 04 índices, 05 funciones, 06 usuarios,
07 fragmentación, 08 backups, 09 replicación).
