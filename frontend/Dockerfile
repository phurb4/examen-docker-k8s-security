# Front End: imagen oficial de Nginx configurada para correr sin root.
# Version y digest verificados en la PC. La base queda sujeta al escaneo de la tarea 5.
FROM nginx:1.31.10-alpine-slim@sha256:c293b28729906d97fa5302fce3bd79bd27a3ea9a5d9604e21c6ff0ebf14549fc

# OpenSSL (libcrypto3 y libssl3): CVE-2026-107494 y CVE-2026-124709 (altas), corregidas en
# 3.5.10-r0; la base trae la 3.5.9-r1. Cuando haya una base corregida, quitar la actualizacion.
# BusyBox (busybox, busybox-binsh y ssl_client): CVE-2026-140044 (alta), corregida en 1.37.0-r32;
# la base trae la 1.37.0-r31. Cuando haya una base corregida, quitar la actualizacion.
RUN apk add --no-cache libcrypto3=3.5.10-r0 libssl3=3.5.10-r0 \
    busybox=1.37.0-r32 busybox-binsh=1.37.0-r32 ssl_client=1.37.0-r32

COPY --chmod=0444 nginx.conf /etc/nginx/nginx.conf
# Se copian los archivos de a uno para no cambiar los permisos de la carpeta
COPY --chmod=0444 public/index.html /usr/share/nginx/html/index.html
COPY --chmod=0444 public/app.js /usr/share/nginx/html/app.js
COPY --chmod=0444 public/styles.css /usr/share/nginx/html/styles.css

# Usuario nginx de la imagen, por numero (nunca root)
USER 101:101
EXPOSE 8080
# Comprueba que Nginx entregue la pagina; no depende de la API
HEALTHCHECK --interval=10s --timeout=5s --start-period=10s --retries=3 \
    CMD ["wget", "-q", "-O", "/dev/null", "http://127.0.0.1:8080/"]
CMD ["nginx", "-g", "daemon off;"]
