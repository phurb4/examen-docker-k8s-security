#!/bin/sh
# Crea la tabla y el usuario limitado de la aplicacion.
# La imagen de PostgreSQL lo ejecuta una sola vez: cuando el volumen esta vacio.
set -eu

APP_PASSWORD_FILE="${APP_PASSWORD_FILE:-/run/secrets/db_app_password}"
if [ ! -s "$APP_PASSWORD_FILE" ]; then
  echo "Falta el archivo con la clave del usuario de la aplicacion" >&2
  exit 1
fi
export APP_PASSWORD_FILE

# La clave la lee psql desde el archivo: no se escribe en el SQL ni en la linea de comandos.
psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<'SQL'
\set app_password `cat "$APP_PASSWORD_FILE"`

CREATE TABLE findings (
    id              integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    title           varchar(120) NOT NULL CHECK (length(btrim(title)) > 0),
    component       varchar(80)  NOT NULL CHECK (length(btrim(component)) > 0),
    severity        text         NOT NULL CHECK (severity IN ('critica', 'alta', 'media', 'baja')),
    description     varchar(500) NOT NULL CHECK (length(btrim(description)) > 0),
    status          text         NOT NULL DEFAULT 'abierto' CHECK (status IN ('abierto', 'resuelto')),
    resolution_note varchar(500),
    created_at      timestamptz  NOT NULL DEFAULT now(),
    -- abierto: sin nota; resuelto: con nota obligatoria
    CHECK (
        (status = 'abierto' AND resolution_note IS NULL)
        OR (status = 'resuelto' AND resolution_note IS NOT NULL AND length(btrim(resolution_note)) > 0)
    )
);

CREATE ROLE findings_app LOGIN PASSWORD :'app_password';

-- Minimo privilegio: conectarse, leer, cargar y modificar. No puede borrar ni crear nada.
SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database()) \gexec
SELECT format('GRANT CONNECT ON DATABASE %I TO findings_app', current_database()) \gexec
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO findings_app;
GRANT SELECT, INSERT, UPDATE ON TABLE findings TO findings_app;
SQL
