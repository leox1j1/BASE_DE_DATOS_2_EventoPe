# 3.2 Oracle — EventoPe (dinero y control interno)

Motor: Oracle AI Database 26ai Free 23.26.3 · PDB `FREEPDB1` · puerto 1521 · cliente SQL Developer.
Esquema propietario: `eventope` (tablespace `ts_eventope`).

Tablas (7): `rol`, `usuario_interno`, `comision_config`, `liquidacion_organizador`,
`comprobante_pago`, `reembolso`, `auditoria_operacion` (particionada por rango de fecha).
Las columnas `*_ref` apuntan a IDs de PostgreSQL (referencia lógica, sin FK entre motores).

## Orden de ejecución
| # | Archivo | Conexión |
|---|---|---|
| 1 | `1. Base_datos.sql` | `Oracle_Local` (SYSTEM) |
| 2 | `2. Tablas.sql` | 2.0 con SYSTEM; resto con `eventope_owner` |
| 3 | `6. Data.sql` | `eventope_owner` (antes que los índices, para medir rendimiento) |
| 4 | `3. Indices.sql` | `eventope_owner`, bloque por bloque |
| 5 | `4. Procedure_Functions.sql` | `eventope_owner`: crear `sp_liquidar_evento`, luego pruebas una por una |
| 6 | `5. Usuario.sql` | Parte A con SYSTEM; parte B con la conexión de cada usuario |
| 7 | `Fragmentacion/Scripts/1_Fragmentacion_Horizontal.sql` | `eventope_owner`, bloque por bloque |
| 8 | `7. Backups_Restore.sql` | SYSTEM en SQL Developer + `expdp`/`impdp` en PowerShell |
| 9 | `Scripts/1_Consultas_SQL.sql` | `eventope_owner`: 6 consultas de negocio (ROLLUP, PIVOT, RANK, LISTAGG, EXPLAIN PLAN) |

Para volver a cargar los datos (p. ej. tras la corrección de fechas del 03/12/2026): bloque
"PARA VOLVER A CARGAR" al inicio de `6. Data.sql` y luego la prueba exitosa de `4. Procedure_Functions.sql`.

Los respaldos (`.dmp`, `.log`, RMAN) se guardan en `C:\backups\oracle`, fuera del repo.

## Resultados reales (01/12/2026)
- Datos: comprobante_pago 576, auditoria_operacion 772, reembolso 69, liquidaciones 34; totales de ventas y comisión idénticos a PostgreSQL.
- Índice: Cost 580 (TABLE ACCESS FULL) → 3 (INDEX RANGE SCAN); 0.008 s → 0.001 s.
- Fragmentación: poda a un solo fragmento (PARTITION RANGE SINGLE) en consultas por trimestre.
- Respaldo: `expdp` + `impdp` a `eventope_restore`; conteos idénticos, 0 diferencias en montos, objetos VALID.

Los datos usan las mismas fórmulas que `3.1 Postgresql/6. Data.sql`, así que los IDs y montos
coinciden con PostgreSQL (comprobante ↔ transacción, comisión 3/4/5 % ↔ `comision_config`).

Evidencias en `evidencias/` (01 base, 02 tablas, ...).
