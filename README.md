# Registro de vulnerabilidades

Aplicación de práctica para cargar hallazgos de seguridad, filtrarlos y marcarlos como resueltos.
Los datos de ejemplo son ficticios.

| Parte | Tecnología | Puerto interno |
|---|---|---|
| Front End | Nginx sin root | 8080 |
| API | Node.js | 3000 |
| Base de datos | PostgreSQL | 5432 |

**La aplicación no tiene inicio de sesión.** Se publica solo en la propia PC (`127.0.0.1`).
No la expongas a una red ni a internet.

## Ejecutar con Docker Compose

Requisitos: Git y Docker con Docker Compose. Los comandos son para PowerShell en Windows.

```powershell
git clone https://github.com/phurb4/examen-docker-k8s-security.git
cd examen-docker-k8s-security
powershell -ExecutionPolicy Bypass -File .\scripts\init-secrets.ps1
docker compose up -d --build --wait
```

Después, abrí <http://127.0.0.1:8080>.

| Acción | Comando |
|---|---|
| Ver el estado | `docker compose ps` |
| Ver los registros | `docker compose logs` |
| Detener y conservar los datos | `docker compose down` |

**Cuidado:** `docker compose down -v` también borra el volumen con los datos.

## Contraseñas

`init-secrets.ps1` genera dos contraseñas al azar en la carpeta `secrets/`, que Git ignora.
Si los archivos ya existen, no los cambia. La base usa las contraseñas solo cuando crea el volumen
por primera vez: si cambiás los archivos y conservás el volumen, la API no va a poder conectarse.

## Protecciones

- Los tres servicios corren sin root, con el sistema de archivos de solo lectura, sin capacidades
  de Linux y sin escalada de privilegios.
- Dos redes: el Front End no llega a la base. La red de la base y la API es interna.
- El único puerto publicado es `127.0.0.1:8080`.
- Las contraseñas llegan como archivos en `/run/secrets/`; no están en el repositorio ni en las imágenes.
- La API usa un usuario de base de datos que no puede borrar ni crear tablas.

## Probar

Con el puerto 8080 libre (ejecutá antes `docker compose down` si la aplicación está levantada):

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-compose.ps1
```

La prueba usa un proyecto aparte con contraseñas y volumen temporales, y al terminar los elimina.
