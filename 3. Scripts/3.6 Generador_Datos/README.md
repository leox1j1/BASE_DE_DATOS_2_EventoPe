# 3.6 Generador_Datos — cómo se generan datos coherentes en los 5 motores

En el diseño inicial se pensó un generador central. En la implementación final **cada motor genera sus
datos con las MISMAS fórmulas** que `3.1 Postgresql/6. Data.sql`, escritas en el lenguaje de cada motor.
Así ningún motor depende de otro para cargarse y no se necesita Python en la PC (Python corre dentro del
contenedor de Cassandra).

| Motor | Generador | Lenguaje |
|---|---|---|
| PostgreSQL (fuente de los IDs) | `3.1 Postgresql/6. Data.sql` | SQL con `generate_series` |
| Oracle | `3.2 Oracle/6. Data.sql` | PL/SQL (bucles con las mismas fórmulas) |
| MongoDB | `3.3 MongoDB/6. Data.js` | JavaScript (mongosh) |
| Cassandra | `3.4 Cassandra/datos/generar_datos.py` → CSV → `6. Data.cql` (`COPY FROM`) | Python estándar (dentro del contenedor) |
| Hadoop | no genera: Spark **lee** los 4 motores (`3.5 Hadoop/notebooks/EventoPe_BigData.ipynb`) | PySpark |

Fórmulas compartidas (transacción `t`, entrada `j`, evento `e`):
- cliente de `t` = `(t*7) % 500 + 1`; evento de `t` = `(t-1) % 40 + 1`
- evento `e` se realiza el 2026-02-01 20:00 + `8e` días
- fecha de `t` = día de su evento 08:00 − `(1 + (t*37) % min(60, 27+8e))` días + `(t*13) % 600` minutos
  (hora de Lima): **siempre entre 1 y 60 días antes del evento** y nunca antes del 05/01/2026
- registro del cliente `i` = 2025-01-05 + `i % 360` días (todo 2025: antes de cualquier compra)
- verificado: las 600 fechas son idénticas en SQL, JavaScript y Python (corrección del 03/12/2026)
- `t` ANULADA si `t % 25 = 0`; PENDIENTE si `t % 20 = 0`; si no PAGADA
- entrada `j` pertenece a la transacción `j` (o `j-600`); zona `j % 3 + 1`
- evento CANCELADO si `e % 13 = 0`; FINALIZADO si su fecha es anterior al 29/11/2026; si no PROGRAMADO
- entrada USADA si el evento está FINALIZADO, la compra no está anulada y `j % 5 ≠ 0`
- comisión 3 %, 4 % o 5 % según `t % 3`

Verificación de que los generadores coinciden (resultados reales): 560 entradas USADAS en PostgreSQL =
560 reseñas en MongoDB = 560 ingresos PERMITIDOS en Cassandra; 552 comprobantes de Oracle con comisión y
monto idénticos a PostgreSQL y 0 ventas pagadas sin comprobante (conciliación en Spark, 03/12/2026).
Una compra nueva hecha con `sp_comprar_entrada` existe solo en PostgreSQL hasta que se emita su comprobante:
la conciliación la muestra como "pendiente de facturar".
