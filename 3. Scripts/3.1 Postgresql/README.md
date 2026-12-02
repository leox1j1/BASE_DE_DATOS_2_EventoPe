# 3.1 PostgreSQL — EventoPe (núcleo transaccional, ACID)

Motor: PostgreSQL **18** en Windows (puerto 5432) · cliente pgAdmin 4 · binarios en
`C:\Program Files\PostgreSQL\18\bin`. Base `eventope`, esquema `eventope`.
PostgreSQL es la **fuente de los IDs** que usan los otros 4 motores (`id_evento`, `id_cliente`,
`id_entrada`, `id_transaccion`, …).

Tablas (7): `organizador`, `categoria_evento`, `evento_cultural`, `zona_evento`, `cliente`,
`transaccion_compra` (**particionada por trimestre**: `compras_2026_q1..q4` + `compras_default`) y
`entrada_digital`. Diagrama: `DiagramaLogico.png` (ERD de pgAdmin).

## Orden de ejecución (pgAdmin, Query Tool)
| # | Archivo | Dónde / cómo |
|---|---|---|
| 1 | `1. Base_datos.sql` | `CREATE DATABASE` sola, conectado a la base `postgres`; luego `CREATE SCHEMA` en `eventope` |
| 2 | `2. Tablas.sql` | base `eventope` |
| 3 | `6. Data.sql` | base `eventope` (antes que los índices, para medir rendimiento). Para recargar: bloque `TRUNCATE` del inicio |
| 4 | `3. Indices.sql` | parte A (prueba de 500 000 filas, antes/después) y parte B (6 índices reales) |
| 5 | `4. Procedure_Functions.sql` | parte A crea `sp_comprar_entrada`; parte B, pruebas una por una |
| 6 | `5. Usuario.sql` | como `postgres`; reemplazar cada `<PASSWORD_...>` **sin guardar el archivo**; pruebas con `SET ROLE` |
| 7 | `Fragmentacion/Scripts/1_Fragmentacion_Horizontal.sql` | predicados, distribución y poda de particiones |
| 8 | `7. Backups_Restore.sql` | comandos `pg_dump` / `pg_restore` en PowerShell + verificación en pgAdmin |
| 9 | `Replicacion/Scripts/1_Replicacion_Asincrona.sql` | réplica Hot Standby en el puerto 5433 (pasos A/B/C del archivo) |
| 10 | `Scripts/1_Consultas_SQL.sql` | 7 consultas de negocio (JOIN, CTE, ventanas, ROLLUP, EXPLAIN ANALYZE) |

Antes de la demo, la réplica **no arranca sola con Windows**:
`pg_ctl -D "C:\pgreplica\data" -l "C:\pgreplica\replica.log" start` y comprobar con `pg_isready -p 5433`.

## Diseño
- **Integridad (ACID):** `sp_comprar_entrada` registra la compra y sus entradas en una sola transacción y
  bloquea la zona con `FOR UPDATE` (dos clientes no pueden comprar el último cupo a la vez); valida cantidad
  1–6, cliente, evento PROGRAMADO y cupo; comisión 4 %.
- **Fragmentación horizontal por rango:** `transaccion_compra` por trimestre (`PARTITION BY RANGE (fecha)`);
  la PK `(id_transaccion, fecha)` incluye la clave de partición; consultas por fecha leen solo su trimestre.
- **Replicación asíncrona:** streaming de WAL al standby de 5433 con el slot `replica_slot` (`sync_state = async`).
- **Seguridad:** roles de grupo NOLOGIN (`rol_admin_app`, `rol_organizador`, `rol_taquilla`, `rol_auditor`) y
  usuarios `u_admin`, `u_organiza`, `u_puerta`, `u_auditor` con `CREATE ROLE ... LOGIN`, límite de
  conexiones y mínimo privilegio (`GRANT USAGE ON SCHEMA` antes de los permisos de tablas).
  `u_auditor` (solo lectura) es el usuario con el que Spark lee PostgreSQL por JDBC.
- **Respaldo:** `pg_dump -Fc` diario + `pg_dumpall --globals-only` + `pg_basebackup` semanal, en
  `C:\backups\pg` (copia sin globals en `4. Backups/postgresql`).

## Resultados reales
- Datos: 10 organizadores, 6 categorías, 40 eventos, 120 zonas, 500 clientes, 600 compras, 800 entradas
  (560 USADAS). Eventos PROGRAMADOS: 38 y 40; CANCELADOS: 13, 26 y 39.
- Índices: tabla de 500 000 filas, Parallel Seq Scan **52.865 ms → Index Only Scan 0.578 ms** (~90×).
- Replicación: `pg_stat_replication` con `state = streaming` y `sync_state = async`; `pg_is_in_recovery() = true`
  en 5433; INSERT rechazado en la réplica y dato del primario visible en ella.
- Respaldo: restauración en `eventope_restore` con conteos idénticos al origen.
- Corrección del 03/12/2026: las compras ahora ocurren 1–60 días **antes** de su evento y cada cliente se
  registró en 2025 (antes había compras posteriores al evento). Conteos e IDs no cambian; cambia el reparto
  por trimestre.

Evidencias en `evidencias/` (01 base, 02 tablas, 03 datos, 04 índices, 05 procedimiento, 06 usuarios,
07 fragmentación, 08 backups, 09 replicación, 10 consultas).
