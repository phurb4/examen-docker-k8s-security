# Base de datos de la aplicacion
# Version y digest verificados en la PC. La base queda sujeta al escaneo de
# vulnerabilidades de la tarea 5.
FROM postgres:18.7-alpine3.24@sha256:0115267ab5a509022df9319c77be365cef335adb71556c75f60f5360ee247e71

ENV POSTGRES_DB=findings

# Tres correcciones de vulnerabilidades criticas y altas:
# - gosu: solo se usa si la base arranca como root y esta arranca como usuario 70. Se quita
#   porque su biblioteca de Go era vulnerable.
# - libxml2: la base todavia trae la 2.13.9-r2. Cuando haya una base corregida,
#   actualizar el digest y quitar la actualizacion.
# - OpenSSL (libcrypto3 y libssl3): CVE-2026-107494 y CVE-2026-124709 (altas), corregidas en
#   3.5.10-r0. La base trae la 3.5.9-r0. Cuando haya una base corregida, quitar la actualizacion.
# BusyBox (busybox, busybox-binsh y ssl_client): CVE-2026-140044 (alta), corregida en 1.37.0-r32;
# la base trae la 1.37.0-r31. Cuando haya una base corregida, quitar la actualizacion.
RUN rm /usr/local/bin/gosu \
    && apk add --no-cache libxml2=2.13.9-r5 libcrypto3=3.5.10-r0 libssl3=3.5.10-r0 \
    busybox=1.37.0-r32 busybox-binsh=1.37.0-r32 ssl_client=1.37.0-r32

COPY --chmod=0555 initdb/01-schema.sh /docker-entrypoint-initdb.d/01-schema.sh
COPY --chmod=0444 initdb/02-seed.sql /docker-entrypoint-initdb.d/02-seed.sql

# Usuario postgres de la imagen, por numero (nunca root)
USER 70:70

# Usa la red local (127.0.0.1): durante la carga inicial la base todavia no la atiende
HEALTHCHECK --interval=10s --timeout=5s --start-period=30s --retries=3 \
    CMD ["sh", "-c", "pg_isready -h 127.0.0.1 || exit 1"]
