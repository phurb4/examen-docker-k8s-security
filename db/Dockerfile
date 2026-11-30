# Base de datos de la aplicacion
# Version y digest verificados en la PC. La base queda sujeta al escaneo de
# vulnerabilidades de la tarea 5.
FROM postgres:18.7-alpine3.24@sha256:0115267ab5a509022df9319c77be365cef335adb71556c75f60f5360ee247e71

ENV POSTGRES_DB=findings

# RAMA DE PRUEBA, NO UNIR A main: se quitaron a proposito las correcciones de gosu y libxml2
# para comprobar que el control de Trivy frena el pipeline.

COPY --chmod=0555 initdb/01-schema.sh /docker-entrypoint-initdb.d/01-schema.sh
COPY --chmod=0444 initdb/02-seed.sql /docker-entrypoint-initdb.d/02-seed.sql

# Usuario postgres de la imagen, por numero (nunca root)
USER 70:70

# Usa la red local (127.0.0.1): durante la carga inicial la base todavia no la atiende
HEALTHCHECK --interval=10s --timeout=5s --start-period=30s --retries=3 \
    CMD ["sh", "-c", "pg_isready -h 127.0.0.1 || exit 1"]
