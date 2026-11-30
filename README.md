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

## Ejecutar en Kubernetes

Probado en Docker Desktop con un cluster **kind** de un nodo, Kubernetes 1.36.1.
Requisitos: Docker Desktop con el almacén de imágenes containerd, el cluster creado desde la sección
Kubernetes y `kubectl` apuntando a `docker-desktop`. El puerto 8080 tiene que estar libre.

Desde la carpeta del repositorio:

```powershell
kubectl config current-context
powershell -ExecutionPolicy Bypass -File .\scripts\init-secrets.ps1
docker compose build
kubectl apply -f k8s/00-namespace.yaml
powershell -ExecutionPolicy Bypass -File .\scripts\k8s-secret.ps1
kubectl apply -f k8s/
kubectl rollout status statefulset/db -n findings --timeout=180s
kubectl rollout status deployment/api -n findings --timeout=120s
kubectl rollout status deployment/frontend -n findings --timeout=120s
kubectl port-forward -n findings service/frontend 8080:8080 --address 127.0.0.1
```

El primer comando tiene que responder `docker-desktop`. El último queda abierto: mientras tanto,
la aplicación está en <http://127.0.0.1:8080>. Se cierra con `Ctrl+C`.

- Las contraseñas llegan al cluster como el Secret `db-credentials`, creado desde tus archivos locales.
  No está en el repositorio. Si ya existe, el script no lo cambia.
- Las imágenes se usan desde tu PC. Si reconstruís una con la misma etiqueta `:dev`, el cluster puede
  seguir usando la copia anterior.
- **Cuidado:** `kubectl delete namespace findings` borra la aplicación y también sus datos.

| Archivo en `k8s/` | Contenido |
|---|---|
| `00-namespace.yaml` | Espacio `findings` con las reglas Pod Security `restricted` |
| `10-config.yaml` | Configuración sin claves |
| `20-db.yaml` | Base de datos con disco persistente |
| `30-api.yaml` | API |
| `40-frontend.yaml` | Front End |
| `50-networkpolicy.yaml` | Reglas de red |

Todos los servicios son internos (`ClusterIP`). Los pods corren sin root, sin token del cluster,
con el sistema de archivos de solo lectura, sin capacidades y con límites de recursos y controles de salud.

### Reglas de red

`50-networkpolicy.yaml` niega todo y permite solo:

| Desde | Hacia |
|---|---|
| Front End | API, puerto 3000 |
| API | Base de datos, puerto 5432 |
| Front End y API | DNS del cluster, puerto 53 |

Las reglas no le permiten a la base iniciar conexiones. La prueba confirma que el Front End y la API no salen a internet. Se probó en el cluster kind de Docker Desktop;
otro cluster tiene que usar una red que aplique NetworkPolicy. Para comprobarlo, con la aplicación desplegada:

```powershell
powershell -ExecutionPolicy Bypass -File .\scripts\test-netpol.ps1
```

La prueba revisa 2 conexiones permitidas y 10 bloqueadas. Crea un pod temporal en el namespace `default`
y lo borra al terminar. Usa la imagen local `vulnreg-api:dev`.
