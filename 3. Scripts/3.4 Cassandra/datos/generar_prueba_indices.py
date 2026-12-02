# generar_prueba_indices.py | EventoPe | Apache Cassandra 5.0.9
# Autor: Williams | Propósito: CSV de 100 000 escaneos de prueba para medir índices
# (script "3. Indices.cql"). Se escribe en /tmp del contenedor, NO en el repo (~3.5 MB).
#   docker exec cass1 python3 /scripts/datos/generar_prueba_indices.py
import csv, random
random.seed(2026)
PUERTAS = ["PUERTA_GENERAL", "PUERTA_PREFERENCIAL", "PUERTA_VIP"]
with open("/tmp/prueba_escaneos.csv", "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["id_escaneo", "id_evento", "id_cliente", "puerta", "resultado"])
    for i in range(1, 100001):
        w.writerow([i, i % 40 + 1, random.randint(1, 50000), PUERTAS[i % 3],
                    "RECHAZADO" if i % 10 == 0 else "PERMITIDO"])
print("/tmp/prueba_escaneos.csv: 100000 filas")
