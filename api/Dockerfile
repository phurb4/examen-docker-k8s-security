# API del registro de vulnerabilidades, construida en etapas.
# Version y digest verificados en la PC. La base queda sujeta al escaneo de
# vulnerabilidades de la tarea 5.

# 1) Dependencias exactas, segun package-lock.json
FROM node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund

# 2) Pruebas: si una falla, la imagen no se construye
FROM deps AS test
COPY src ./src
COPY test ./test
USER 1000:1000
RUN node --test test/*.test.js

# 3) Imagen final: sin pruebas ni gestores de paquetes de Node.
# OpenSSL (libcrypto3 y libssl3): CVE-2026-107494 y CVE-2026-124709 (altas), corregidas en
# 3.5.10-r0; la base trae la 3.5.9-r0. Cuando haya una base corregida, quitar la actualizacion.
# BusyBox (busybox, busybox-binsh y ssl_client): CVE-2026-140044 (alta), corregida en 1.37.0-r32;
# la base trae la 1.37.0-r31. Cuando haya una base corregida, quitar la actualizacion.
FROM node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS final
RUN rm -rf /usr/local/lib/node_modules/npm /usr/local/lib/node_modules/corepack \
    /usr/local/bin/npm /usr/local/bin/npx /usr/local/bin/corepack \
    /usr/local/bin/yarn /usr/local/bin/yarnpkg /opt/yarn* \
    && apk add --no-cache libcrypto3=3.5.10-r0 libssl3=3.5.10-r0 \
    busybox=1.37.0-r32 busybox-binsh=1.37.0-r32 ssl_client=1.37.0-r32
ENV NODE_ENV=production
WORKDIR /app
COPY package.json ./
COPY --from=deps /app/node_modules ./node_modules
# Se copia desde la etapa de pruebas para obligar a que se ejecuten
COPY --from=test /app/src ./src
# Usuario "node" de la imagen, por numero (nunca root)
USER 1000:1000
EXPOSE 3000
# Comprueba solo que la API responda; no depende de la base
HEALTHCHECK --interval=10s --timeout=5s --start-period=15s --retries=3 \
    CMD ["node", "-e", "fetch('http://127.0.0.1:'+(process.env.PORT||3000)+'/health/live').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"]
CMD ["node", "src/server.js"]
