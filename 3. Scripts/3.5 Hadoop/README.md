# 3.5 Hadoop — EventoPe (analítica Big Data)

Hadoop **3.5.0** (HDFS: `namenode` + `datanode`; YARN: `resourcemanager` + `nodemanager`) y **JupyterLab con
PySpark 3.5.0** (Spark SQL + soporte Hive), todo en Docker con `docker-compose.yml`.

Es la capa que **une los 4 motores** por los mismos IDs:

| Motor | Datos | Cómo llega a Spark |
|---|---|---|
| PostgreSQL 18 (Windows) | eventos, clientes, ventas, entradas | JDBC en vivo (`u_auditor`, solo lectura) |
| MongoDB 9.0 (Windows) | reseñas | conector MongoDB Spark en vivo (`u_analista_mongo`) |
| Oracle 26ai (Windows) | comprobantes, liquidaciones | JDBC en vivo (`u_auditor_fin`); plan B: CSV |
| Cassandra 5.0 (Docker) | escaneos en puerta | CSV (`COPY TO`) → `hdfs dfs -put` |

Desde Docker, la PC Windows se llama `host.docker.internal`: Spark lee las bases reales sin copiarlas.

Resultado: base Hive `eventope_dw` con **7 datasets Parquet** en HDFS (`/eventope/dw`):
`dim_evento`, `dim_cliente`, `fact_ventas` (partición `mes_compra`), `fact_accesos` (partición `fecha`),
`fact_comentarios`, `fact_liquidaciones` y `resumen_evento` (la consulta cruzada de los 4 motores).

## Archivos
- `docker-compose.yml`: el clúster. `hdfs-init` arregla los permisos y el NameNode se formatea solo la 1.ª vez,
  así no hacen falta pasos manuales de chown ni de formateo.
- `notebooks/EventoPe_BigData.ipynb`: lectura de las 4 fuentes, modelo estrella, consulta cruzada, preguntas
  de negocio y verificación. Las contraseñas se piden al ejecutarlo (`getpass`), no quedan guardadas.
- `datos_origen/cassandra/`: CSV exportado de Cassandra (se monta en `namenode` para subirlo a HDFS).

## Orden de ejecución (PowerShell)

**Paso 0. Exportar Cassandra** (carpeta `3.4 Cassandra`; con Cassandra encendida):
```
docker compose start
docker exec -it cass1 cqlsh -u u_admin_cass -e "COPY eventope_qr.accesos_por_evento_dia (id_evento, fecha, hora_ingreso, id_entrada, id_cliente, puerta, resultado) TO '/tmp/accesos_por_evento_dia.csv' WITH HEADER = true"
New-Item -ItemType Directory -Force "..\3.5 Hadoop\datos_origen\cassandra"
docker cp cass1:/tmp/accesos_por_evento_dia.csv "..\3.5 Hadoop\datos_origen\cassandra\accesos_por_evento_dia.csv"
docker compose stop
```
en: `00_export_cassandra.png` (debe decir `800 rows exported`; 801 si se ejecutó el script 4 después de cargar). Apagar Cassandra libera RAM para Hadoop.

**Paso 1. Levantar Hadoop + Jupyter** (carpeta `3.5 Hadoop`). PostgreSQL, MongoDB y Oracle deben estar encendidos.
```
docker compose up -d
docker compose ps
```
en: `00_contenedores.png` (5 contenedores `Up`; `hdfs-init` aparece `Exited (0)`: es normal, solo corre al inicio).

**Paso 2. Ingesta a HDFS** (carga por lotes, equivalente a Sqoop/Flume, con `-put`):
```
docker exec namenode hdfs dfs -mkdir -p /eventope/raw/cassandra
docker exec namenode hdfs dfs -put -f /datos_origen/cassandra/accesos_por_evento_dia.csv /eventope/raw/cassandra/
docker exec namenode hdfs dfs -ls -R /eventope/raw
```
en: `00_hdfs_ingesta.png`

**Paso 3. Notebook** — abrir http://localhost:8888/lab?token=eventope → carpeta `work` →
`EventoPe_BigData.ipynb` → ejecutar celda por celda (Shift+Enter). La 1.ª vez la celda 2 descarga los
conectores (~1 min). Capturas `01_` a `09_` indicadas en cada celda.

**Paso 4. Verificación con comandos de Hadoop**
```
docker exec namenode hdfs dfs -ls -R /eventope/dw
docker exec namenode hdfs dfs -du -h /eventope/dw
docker exec namenode hdfs dfs -count /eventope/dw
```
en: `10_hdfs_comandos_a.png` y `10_hdfs_comandos_b.png`
```
docker exec namenode hdfs fsck /eventope/dw -files -blocks | Select-String "Status|Total blocks|Total files|replication"
docker exec namenode hdfs dfsadmin -report | Select-String "Live datanodes|Configured Capacity|DFS Used"
```
en: `10_hdfs_fsck_report.png`

**Paso 4b. Replicación de HDFS (2 DataNodes, `dfs.replication = 2`)**
```
docker exec namenode hdfs dfsadmin -report | Select-String "Live datanodes|^Name:"
docker exec namenode hdfs dfs -setrep -w 2 /eventope
docker exec namenode bash -c "hdfs fsck /eventope/dw/fact_accesos -files -blocks -locations 2>/dev/null | grep -E 'Live_repl|Average block replication|Status' | cut -c1-160 | tail -6"
```
en: `10_hdfs_replicacion.png` (`Live datanodes (2)`, cada bloque con `Live_repl=2` en las 2 IP, `Average block replication: 2.0`).
`-setrep` solo hace falta para archivos escritos antes de tener 2 DataNodes; lo nuevo ya nace con 2 copias.
```
docker stop datanode
docker ps -a --filter "name=datanode" --format "{{.Names}}  {{.Status}}"
docker exec namenode bash -c "hdfs dfs -cat /eventope/raw/cassandra/accesos_por_evento_dia.csv 2>&1 | grep -v -E '^[[:space:]]+at |Unable to write' | head -5 | cut -c1-160"
docker start datanode
```
en: `10_hdfs_nodo_caido.png`: `datanode` aparece `Exited` y aun así salen las filas del CSV, leídas desde la copia
de `datanode2` (a veces antes sale un `WARN ... datanode/<unresolved>`: el cliente intentó primero la copia caída).

**Paso 5. MapReduce en YARN** (procesamiento por lotes): cuenta escaneos PERMITIDO/RECHAZADO del CSV de Cassandra
```
docker exec resourcemanager bash -c "hdfs dfs -rm -r -f /eventope/mapreduce; yarn jar /opt/hadoop/share/hadoop/mapreduce/hadoop-mapreduce-examples-3.5.0.jar grep /eventope/raw/cassandra /eventope/mapreduce/resultado_puerta 'PERMITIDO|RECHAZADO'"
docker exec namenode hdfs dfs -cat /eventope/mapreduce/resultado_puerta/part-r-00000
docker exec resourcemanager yarn application -list -appStates ALL
```
en: `11_mapreduce_yarn.png` (560 PERMITIDO / 240 RECHAZADO) y `11_yarn_aplicaciones.png` (2 trabajos FINISHED / SUCCEEDED)

**Paso 6. Interfaces web** en: `12_web_namenode.png` (http://localhost:9870 → Utilities → Browse the file system →
`/eventope/dw`) y `12_web_yarn.png` (http://localhost:8088, trabajos terminados).

**Al terminar:** `docker compose stop` (no borra HDFS).

## Resultados reales (03/12/2026, datos recargados con las fechas corregidas)
- Fuentes: PostgreSQL 800 entradas (560 USADAS), 600 transacciones · MongoDB 560 reseñas · Oracle 576
  comprobantes (552 EMITIDOS) y 34 liquidaciones · Cassandra 800 accesos (560 PERMITIDO = 560 USADAS de PG, 240 RECHAZADO).
- 7 tablas Hive/Parquet en `/eventope/dw`: dim_evento 40, dim_cliente 500, fact_ventas 800, fact_accesos 800,
  fact_comentarios 560, fact_liquidaciones 40, resumen_evento 40.
- Conciliación PG–Oracle: 552 ventas PAGADAS = 552 comprobantes EMITIDOS, comisión y monto idénticos en las 552,
  0 sin comprobante. (Con la carga anterior aparecían 3 compras de prueba de `sp_comprar_entrada` sin comprobante:
  la consulta sirve para detectar ventas aún no facturadas; se puede repetir en vivo con una compra nueva.)
- Poda de particiones Hive: la consulta de ventas sep–nov lee solo esas 3 particiones (`PartitionFilters`).
- HDFS: `fsck` HEALTHY; 2 DataNodes vivos, cada bloque con `Live_repl=2` (Average block replication 2.0);
  con `datanode` apagado el CSV se sigue leyendo desde `datanode2`.
- MapReduce en YARN (grep): 560 PERMITIDO / 240 RECHAZADO; 2 trabajos FINISHED / SUCCEEDED.

## Plan B para Oracle (si Oracle no está disponible el día de la demo)
En SQL Developer (conexión `eventope_owner`): clic derecho en `COMPROBANTE_PAGO` → Exportar → formato `csv`,
encabezado sí → `datos_origen\oracle\comprobante_pago.csv`; igual para `LIQUIDACION_ORGANIZADOR`.
Subir a `/eventope/raw/oracle/` con `hdfs dfs -put` y, en la 1.ª celda del notebook, cambiar
`ORACLE_MODO = "jdbc"` por `"csv"`.

## Notas
- Hive: Spark usa su soporte Hive integrado (HiveQL, catálogo Derby en un volumen); las tablas de
  `eventope_dw` apuntan a los Parquet de HDFS (`SHOW TABLES IN eventope_dw`, `SHOW PARTITIONS ...`).
- Memoria: con 6 GB para Docker no se levantan Cassandra y Hadoop a la vez (por eso el CSV del paso 0).
- El conector MongoDB usa `SinglePartitionPartitioner` porque `u_analista_mongo` solo tiene permiso `find`
  (el particionador por defecto pide además `collStats`): se respeta el mínimo privilegio.
