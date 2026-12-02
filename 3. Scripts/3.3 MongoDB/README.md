# 3.3 MongoDB — EventoPe (contenido flexible)

Motor: MongoDB Community 9.0.8 (servicio Windows `MongoDB`, puerto 27017) · mongosh 2.14.3 ·
Database Tools 100.20.1 · cliente gráfico MongoDB Compass. Base: `eventope_nosql`.

Colecciones (7): `eventos_detalle`, `artistas_lineup`, `comentarios_asistentes`,
`historial_navegacion`, `notificaciones`, `favoritos`, `tickets_soporte`.
Se enlazan con PostgreSQL por los mismos IDs (`id_evento`, `id_cliente`, `id_entrada`, `id_transaccion`).

## Orden de ejecución
| # | Archivo | Dónde |
|---|---|---|
| 1 | `1. Base_datos.js` | Compass → pestaña MONGOSH |
| 2 | `2. Colecciones.js` | Compass → pestaña MONGOSH |
| 3 | `6. Data.js` | PowerShell: `mongosh "mongodb://localhost:27017/eventope_nosql" --file "6. Data.js"` |
| 4 | `3. Indices.js` | PowerShell: `mongosh "mongodb://localhost:27017/eventope_nosql" --file "3. Indices.js"` |
| 5 | `4. Procedure_Functions.js` | PowerShell: `mongosh "mongodb://localhost:27017/eventope_nosql" --file "4. Procedure_Functions.js"` |

| 6 | `5. Usuario.js` | Parte A: `mongosh "mongodb://localhost:27017/admin" --file "5. Usuario.js"`; parte B (activar auth) y C (pruebas) en PowerShell, comandos dentro del archivo |

| 7 | `Scripts/1_Consultas_NoSQL.js` | PowerShell con `-u u_admin_mongo -p --authenticationDatabase admin --file "Scripts/1_Consultas_NoSQL.js"` |

| 8 | `7. Backups_Restore.js` | `mongodump`/`mongorestore` en PowerShell (comandos dentro del archivo) y verificación con `mongosh ... --file "7. Backups_Restore.js"` |

Los respaldos (`.archive.gz`) se guardan en `C:\backups\mongo`, fuera del repo.

**Después de la parte B la autenticación está activa**: todo script posterior se ejecuta con
`-u u_admin_mongo -p --authenticationDatabase admin`, y Compass con
`mongodb://u_admin_mongo@localhost:27017/?authSource=admin`.

## Resultados reales (01/12/2026)
- Datos: 3100 documentos; 560 reseñas = 560 entradas USADAS en PostgreSQL.
- Índices: COLLSCAN 500 000 docs, 213 ms → IXSCAN 10 docs, 0 ms.
- Seguridad: autenticación activada; 5 usuarios y 3 roles propios con pruebas de permitido/denegado.
- Respaldo: `mongodump` (96 KB) → `mongorestore` a `eventope_restore`: 3100 restaurados, 0 fallidos;
  conteos, índices, validación, vista y contenido idénticos.

Los datos usan las mismas fórmulas que `3.1 Postgresql/6. Data.sql` (reseñas solo de entradas USADAS).
Evidencias en `evidencias/` (01 base, 02 colecciones, 03 datos, ...).
