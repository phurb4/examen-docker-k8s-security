# Base de datos de la aplicacion
# Version y digest verificados en la PC. La base queda sujeta al escaneo de
# vulnerabilidades de la tarea 5.
FROM postgres:18.7-alpine3.24@sha256:0115267ab5a509022df9319c77be365cef335adb71556c75f60f5360ee247e71

ENV POSTGRES_DB=findings

COPY --chmod=0555 initdb/01-schema.sh /docker-entrypoint-initdb.d/01-schema.sh
COPY --chmod=0444 initdb/02-seed.sql /docker-entrypoint-initdb.d/02-seed.sql

# Usuario postgres de la imagen, por numero (nunca root)
USER 70:70
