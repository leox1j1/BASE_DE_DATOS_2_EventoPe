# 4. Backups — copias de los respaldos reales de EventoPe

Copia de los respaldos generados por los scripts `7. Backups_Restore` de cada motor. Los originales viven en
`C:\backups\<motor>` (fuera del repositorio). **No se incluye `globals_*.sql` de PostgreSQL**: contiene los
hashes de las contraseñas de los roles.

| Carpeta | Archivo | Herramienta | Cómo restaurar (resumen; detalle en el script 7 del motor) |
|---|---|---|---|
| `postgresql/` | `eventope_20261130.dump` | `pg_dump -Fc` | `createdb eventope_restore` → `pg_restore -d eventope_restore eventope_20261130.dump` |
| `oracle/` | `EVENTOPE_20261201.DMP` (+ logs de expdp/impdp) | Data Pump `expdp` | copiar a la carpeta del directorio Oracle `backup_dir` (`C:\backups\oracle`) → `impdp ... REMAP_SCHEMA=eventope:eventope_restore` |
| `mongodb/` | `eventope_nosql_20261201.archive.gz` | `mongodump --gzip --archive` | `mongorestore --gzip --archive=... --nsFrom="eventope_nosql.*" --nsTo="eventope_restore.*"` |
| `cassandra/` | `snapshot_cass1/2_20261201.tgz`, `schema_eventope_qr.cql` | `nodetool snapshot` | crear el esquema con `schema_eventope_qr.cql` → copiar los SSTables al contenedor → `nodetool import` |

Notas:
- Hadoop no tiene archivo de respaldo: sus 7 datasets se regeneran desde los 4 motores ejecutando el notebook
  `3.5 Hadoop/notebooks/EventoPe_BigData.ipynb`, y HDFS guarda sus bloques en volúmenes de Docker.
- Todos estos respaldos se tomaron ANTES de la recarga del 03/12/2026 que corrigió las fechas de compra
  (ahora siempre anteriores a su evento): los conteos e IDs son los mismos; cambian las fechas de compra.
  Demuestran el procedimiento de respaldo y restauración verificado en cada motor.
- Los snapshots de Cassandra son del 02/12/2026 00:36, **antes** de la recarga que corrigió las horas
  (ver `3.4 Cassandra/README.md`): los conteos e IDs son los mismos, las horas tienen el desfase antiguo.
