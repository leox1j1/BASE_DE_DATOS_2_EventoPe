# EventoPe — Base de datos distribuida para boletaje digital anti-reventa

Proyecto del curso **Base de Datos 2**. EventoPe es una plataforma de entradas para conciertos, teatro y eventos
culturales en Perú: QR dinámico que rota y caduca (contra capturas de pantalla y reventa), control de acceso en
puerta, liquidación rápida al organizador (comisión de 3 % a 5 %) y analítica para el organizador.

No es una aplicación: es el **diseño e implementación de los datos** en 5 gestores que trabajan juntos.

## Arquitectura

| Gestor | Rol en EventoPe | Distribución implementada | Carpeta |
|---|---|---|---|
| **PostgreSQL 18** | Núcleo transaccional (ACID): eventos, zonas, clientes, compras, entradas. **Origen de los IDs** | Partición por rango (trimestre) + réplica streaming **asíncrona** (5433) | `3. Scripts/3.1 Postgresql` |
| **Oracle 26ai Free** | Dinero y control interno (ACID): comisiones, comprobantes, liquidaciones, reembolsos, auditoría | Partición por rango de `auditoria_operacion` | `3. Scripts/3.2 Oracle` |
| **MongoDB 9.0** | Contenido flexible: ficha del evento, line-up, reseñas, navegación, notificaciones, favoritos, soporte | Replica set de 3 nodos (1 oculto con retraso) + **sharding** hash y por zonas | `3. Scripts/3.3 MongoDB` |
| **Cassandra 5.0** (Docker) | QR dinámico y puerta: 7 tablas, una por consulta; TTL y LWT contra el doble ingreso | Anillo de 2 nodos, RF=2, hash consistente | `3. Scripts/3.4 Cassandra` |
| **Hadoop 3.5 + Spark 3.5** (Docker) | Analítica: modelo estrella en Parquet/Hive y **consulta cruzada de los 4 motores** | HDFS con 2 DataNodes (replicación 2), particiones Hive, YARN | `3. Scripts/3.5 Hadoop` |

**Cómo se conectan los motores:** comparten los mismos IDs (`id_evento`, `id_cliente`, `id_entrada`,
`id_transaccion`, …), que nacen en PostgreSQL; `codigo_qr` nace en Cassandra. Entre motores no hay llaves
foráneas, solo referencias lógicas (en Oracle, columnas `_ref`). Spark los une: lee PostgreSQL y Oracle por
JDBC, MongoDB con su conector y Cassandra por CSV en HDFS, y calcula por evento ventas + asistencia +
calificación + comisión. La integración es por **IDs compartidos + analítica por lotes** (no hay
sincronización en línea porque no hay aplicación).

Flujo de negocio de la demo: compra (PostgreSQL) → comprobante y liquidación (Oracle) → QR e ingreso en
puerta (Cassandra) → reseña (MongoDB) → consolidación y consulta cruzada (Hadoop/Spark).

Diagramas: `2. Anexos/2.3 Diagramas/` (arquitectura con todos los nodos y diagramas lógicos) y el
`DiagramaLogico.png` de cada motor.

Informe final: `1. Informe_Base_Datos.docx` (editable) y `1. Informe_Base_Datos.pdf`.
Presentación de la sustentación: `5. Presentacion_EventoPe.pptx` (con notas del expositor en cada diapositiva).

## Estructura del repositorio

```
2. Anexos/      2.1 Project_Charter.docx · 2.2 Diccionario_datos.xlsx (35 entidades) · 2.3 Diagramas/ (PNG + SVG + generador)
3. Scripts/     una carpeta por motor con: 1. Base_datos · 2. Tablas · 3. Indices · 4. Procedure_Functions ·
                5. Usuario · 6. Data · 7. Backups_Restore · Fragmentacion/ · Replicacion/ · Scripts/ (consultas) ·
                evidencias/ (capturas) · README.md (orden de ejecución y resultados reales)
                3.6 Generador_Datos/: cómo cada motor genera los mismos datos
4. Backups/     copia de los respaldos de PostgreSQL, Oracle, MongoDB y Cassandra (sin contraseñas)
```
El número de cada archivo es su orden en la carpeta, no el de ejecución: el orden está en el README de cada motor
(los datos se cargan antes que los índices para medir el rendimiento antes/después).

## Orden de ejecución de punta a punta

1. **PostgreSQL** (`3.1`): base, tablas, datos, índices, procedimiento, usuarios, fragmentación, respaldo, réplica.
2. **Oracle** (`3.2`): tablespace y usuario, tablas, datos (mismas fórmulas que PostgreSQL), índices, procedimiento,
   usuarios, fragmentación, respaldo `expdp`/`impdp`.
3. **MongoDB** (`3.3`): colecciones con `$jsonSchema`, datos, índices, función y vista, usuarios, consultas,
   respaldo, replica set y sharding.
4. **Cassandra** (`3.4`): `docker compose up -d` (2 nodos + DbGate), keyspace, tablas, datos, índices SAI,
   funciones/LWT, usuarios, snapshot, replicación, fragmentación y consultas.
5. **Hadoop** (`3.5`): exportar Cassandra a CSV y apagarla, `docker compose up -d`, subir el CSV a HDFS y ejecutar el
   notebook `EventoPe_BigData.ipynb`; verificar con comandos HDFS y MapReduce en YARN.

Contraseñas: ningún archivo del repositorio guarda contraseñas reales (marcadores `<PASSWORD_...>` o
`passwordPrompt()` / `getpass`).

## Entorno usado
Windows 10 (16 GB de RAM) · PostgreSQL 18 + pgAdmin 4 · Oracle AI Database 26ai Free + SQL Developer ·
MongoDB 9.0.8 + mongosh 2.14 + Compass · Docker Desktop (WSL2, límite de 6 GB) con Cassandra 5.0.9, DbGate,
Hadoop 3.5.0 y Jupyter PySpark 3.5.0. Con 16 GB **no se levantan los 5 motores a la vez**: Cassandra y Hadoop
se alternan (por eso Cassandra llega a Hadoop como CSV).

## Resultados destacados (reales)
- Coherencia entre motores: 560 entradas USADAS (PostgreSQL) = 560 reseñas (MongoDB) = 560 ingresos PERMITIDOS
  (Cassandra) = 560 en el MapReduce de Hadoop; 552 comprobantes de Oracle con comisión y monto idénticos a
  PostgreSQL (conciliación en Spark).
- Índices: PostgreSQL 52.865 ms → 0.578 ms; Oracle Cost 580 → 3; MongoDB 213 ms → 0 ms (COLLSCAN → IXSCAN);
  Cassandra 1.64 s (ALLOW FILTERING) → 0.126 s (SAI) → 0.006 s (por partición).
- Replicación: PostgreSQL streaming async; MongoDB failover en 5.3 s; Cassandra con un nodo caído sigue
  operando en `ONE` y recibe los hints al volver; HDFS guarda cada bloque en 2 DataNodes y lee con uno caído.
- Fragmentación: poda de particiones en PostgreSQL y Oracle; MongoDB SINGLE_SHARD vs SHARD_MERGE; Cassandra
  282 + 278 particiones por nodo (RF=1); Hive con particiones por mes y fecha.
- Respaldo y recuperación verificados en los 4 motores operacionales.

Detalle, comandos y capturas: README y carpeta `evidencias/` de cada motor.
