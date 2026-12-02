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

## Documentación de la entrega

| Qué | Dónde |
|---|---|
| Reporte del escaneo de vulnerabilidades (PDF) | [`docs/escaneo/escaneo-1.0.0-8d5cf1a.pdf`](docs/escaneo/escaneo-1.0.0-8d5cf1a.pdf) |
| Reportes reproducibles de Trivy, JSON y SARIF, generados por el pipeline (run 46802374421) | [`docs/escaneo/`](docs/escaneo/) |
| Bonus: manifiestos del agente en sandbox y evidencia de la prueba | [`k8s/agente-sandbox/`](k8s/agente-sandbox/) y [`docs/bonus/`](docs/bonus/) |
| Bitácora de uso de IA (PDF) | [`docs/bitacora-ia.pdf`](docs/bitacora-ia.pdf) |
| SBOM de cada imagen (SPDX) y clave pública para verificar firmas | [`sbom/`](sbom/) y [`cosign.pub`](cosign.pub) |
| Workflow del pipeline | [`.github/workflows/devsecops.yml`](.github/workflows/devsecops.yml) |

Los reportes de `docs/escaneo/` son copias de los artefactos del run
<https://github.com/phurb4/examen-docker-k8s-security/actions/runs/46802374421>, que GitHub conserva hasta 2027.

## Imágenes publicadas

Las tres imágenes están en GHCR (versión `1.0.0-8d5cf1a`). Los paquetes son públicos: se descargan sin iniciar sesión.
Para reproducibilidad se usan **por digest**, que identifica una imagen exacta.

| Parte | Imagen | Digest |
|---|---|---|
| Base de datos | `ghcr.io/phurb4/examen-docker-k8s-security/db:1.0.0-8d5cf1a` | `sha256:d1df4eb414de16597aa299717a86575de616a1cd2cf12addcae04346c04fe9c5` |
| API | `ghcr.io/phurb4/examen-docker-k8s-security/api:1.0.0-8d5cf1a` | `sha256:c4f20d9f80d7589c422e1c20b148409428b2dd3406193217940d9ab2f951e7d9` |
| Front End | `ghcr.io/phurb4/examen-docker-k8s-security/frontend:1.0.0-8d5cf1a` | `sha256:a5f809dd2bb80e74704e0f1a4c28a3b1908dbb75740c7d96b2a039fe8d022bd6` |

Para descargar una: `docker pull ghcr.io/phurb4/examen-docker-k8s-security/api@sha256:c4f20d9f80d7589c422e1c20b148409428b2dd3406193217940d9ab2f951e7d9`
(cambiá `api` y el digest por los de la parte que quieras). Docker Compose construye las imágenes desde las carpetas `db`, `api` y `frontend`;
Kubernetes usa las publicadas.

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
- Las imágenes se descargan de GHCR **por digest** (las tres firmadas, etiqueta `1.0.0-8d5cf1a`, ver la sección de firma);
  no hace falta construir nada en tu PC. Los digest están en `k8s/20-db.yaml`, `k8s/30-api.yaml` y `k8s/40-frontend.yaml`.
- **Cuidado:** `kubectl delete namespace findings` borra la aplicación y también sus datos.
- Al crear todo de una vez, en los primeros segundos la API puede registrar `Connection terminated due to connection timeout`:
  arrancó antes de que la base estuviera lista. Se recupera sola; comprobá con `kubectl logs -n findings deployment/api` que no
  aparezcan errores nuevos y que los pods sigan en `Running`.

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
y lo borra al terminar. Usa la imagen de la API publicada, por digest.

## Bonus: agente de IA de prueba en un sandbox

Manifiestos en [`k8s/agente-sandbox/`](k8s/agente-sandbox/). Es un espacio aparte (`agente-sandbox`) para un agente de IA de prueba,
aislado del resto del cluster. **El "agente" es un contenedor de prueba que se queda esperando**: no usa ninguna clave ni ningún servicio de IA.
Sirve para demostrar el aislamiento, que es lo que se pide. Usa la imagen firmada de la API, por digest, con otro comando.

| Archivo | Contenido |
|---|---|
| `00-namespace.yaml` | Espacio `agente-sandbox` con Pod Security `restricted` |
| `10-herramienta.yaml` | Único destino permitido del agente: un servicio de prueba en el puerto 8080 |
| `20-agente.yaml` | El agente: sin root, sin privilegios, sin capacidades, sistema de archivos de solo lectura, sin token del cluster y **sin ningún volumen del nodo** (por lo tanto sin `docker.sock`) |
| `30-networkpolicy.yaml` | Se niega todo y se permite solo agente a DNS del cluster y agente a herramienta (puerto 8080) |

Para crearlo, con la aplicación de `findings` ya desplegada (la prueba también usa sus pods):

```powershell
kubectl apply -f k8s/agente-sandbox/00-namespace.yaml
kubectl apply -f k8s/agente-sandbox/
kubectl rollout status deployment/herramienta -n agente-sandbox --timeout=120s
kubectl rollout status deployment/agente -n agente-sandbox --timeout=120s
powershell -ExecutionPolicy Bypass -File .\scripts\test-agente.ps1
```

La prueba (`scripts/test-agente.ps1`) revisa tres cosas y termina con `RESULTADO: todo OK`:

1. **Permisos del agente (10 comprobaciones):** sin root (uid 1000), sin privilegios, sin capacidades, sin volúmenes del nodo, `docker.sock` inexistente, escritura denegada y token del cluster no montado.
2. **Rechazo del cluster:** un pod privilegiado que monta `docker.sock` es rechazado por Pod Security `restricted`.
3. **Red:** 1 conexión permitida (agente a la herramienta) y 9 bloqueadas: internet por IP y por nombre, la API del cluster, el kubelet del nodo, la metadata de la nube, la API y la base de la aplicación en `findings`, y la entrada a la herramienta desde otro namespace y desde `findings`.
   Incluye un **control**: un pod sin NetworkPolicy en `default` sí llega a la API del cluster y a internet, lo que demuestra que el bloqueo lo causa la NetworkPolicy y no la falta de conexión.

Evidencia de la ejecución del 02/12/2026: [`docs/bonus/`](docs/bonus/).

Límites: el agente puede consultar el DNS del cluster, y CoreDNS reenvía nombres externos; esta prueba demuestra que las conexiones salientes quedan bloqueadas,
pero no evita ni prueba la filtración de datos mediante consultas DNS. Tampoco se probó un agente de IA real. Se probó en el cluster kind de Docker Desktop;
otro cluster tiene que usar una red que aplique NetworkPolicy. Para borrar todo: `kubectl delete namespace agente-sandbox`.

## Pipeline DevSecOps

El workflow `.github/workflows/devsecops.yml` (GitHub Actions) corre en cada `push`, en cada `pull_request` y a mano
(*Run workflow*, `workflow_dispatch`). Permisos por defecto: solo lectura del código. Tiene tres partes:

1. **Secretos y linters** (`controles`): busca secretos en todo el historial con gitleaks, revisa los Dockerfile con hadolint
   y los manifiestos de `k8s/` con kube-linter. Si algo falla, no sigue.
2. **Imágenes** (`imagenes`, una por cada servicio): construye la imagen, la escanea con Trivy y guarda los reportes JSON y SARIF
   como artefactos del run (se bajan desde la pestaña *Actions*). El paso de control **falla si hay vulnerabilidades o secretos
   CRITICAL o HIGH**, sin listas para ignorar hallazgos.
3. **Publicar en GHCR** (`publicar`): solo corre en un `push` a `main`, después de que todo lo anterior pasó. Es el único trabajo con
   permiso para escribir paquetes. Las herramientas y acciones externas están fijadas por versión o digest.

La firma con cosign y el SBOM no los hace el pipeline: se hicieron a mano en la PC del autor (ver la sección siguiente).

## SBOM y firma de las imágenes

Las imágenes firmadas son las que el pipeline publicó desde el commit `8d5cf1a` (etiqueta `1.0.0-8d5cf1a`).
La firma corresponde a cada **digest**, no a la etiqueta. Otras versiones publicadas no quedan cubiertas por estas firmas.

| Imagen | SBOM (SPDX 2.3, generado con Syft 1.57.2) |
|---|---|
| `ghcr.io/phurb4/examen-docker-k8s-security/db@sha256:d1df4eb414de16597aa299717a86575de616a1cd2cf12addcae04346c04fe9c5` | [`sbom/db.spdx.json`](sbom/db.spdx.json) |
| `ghcr.io/phurb4/examen-docker-k8s-security/api@sha256:c4f20d9f80d7589c422e1c20b148409428b2dd3406193217940d9ab2f951e7d9` | [`sbom/api.spdx.json`](sbom/api.spdx.json) |
| `ghcr.io/phurb4/examen-docker-k8s-security/frontend@sha256:a5f809dd2bb80e74704e0f1a4c28a3b1908dbb75740c7d96b2a039fe8d022bd6` | [`sbom/frontend.spdx.json`](sbom/frontend.spdx.json) |

Cada imagen está firmada con cosign y tiene su SBOM como atestación firmada. Se firmó con una clave propia,
desde la PC del autor y no desde el pipeline. La clave pública es [`cosign.pub`](cosign.pub); la privada no está en el repositorio.

### Verificar

Requisito: cosign (probado con la versión 3.1.6). Ejecutá los comandos desde la carpeta del repositorio.
Los tres paquetes de imágenes son públicos: no hace falta iniciar sesión en `ghcr.io`.

Firma:

```shell
cosign verify --key cosign.pub --insecure-ignore-tlog=true ghcr.io/phurb4/examen-docker-k8s-security/db@sha256:d1df4eb414de16597aa299717a86575de616a1cd2cf12addcae04346c04fe9c5
cosign verify --key cosign.pub --insecure-ignore-tlog=true ghcr.io/phurb4/examen-docker-k8s-security/api@sha256:c4f20d9f80d7589c422e1c20b148409428b2dd3406193217940d9ab2f951e7d9
cosign verify --key cosign.pub --insecure-ignore-tlog=true ghcr.io/phurb4/examen-docker-k8s-security/frontend@sha256:a5f809dd2bb80e74704e0f1a4c28a3b1908dbb75740c7d96b2a039fe8d022bd6
```

Atestación del SBOM (la salida es larga porque incluye el SBOM codificado):

```shell
cosign verify-attestation --key cosign.pub --type spdxjson --insecure-ignore-tlog=true ghcr.io/phurb4/examen-docker-k8s-security/db@sha256:d1df4eb414de16597aa299717a86575de616a1cd2cf12addcae04346c04fe9c5
cosign verify-attestation --key cosign.pub --type spdxjson --insecure-ignore-tlog=true ghcr.io/phurb4/examen-docker-k8s-security/api@sha256:c4f20d9f80d7589c422e1c20b148409428b2dd3406193217940d9ab2f951e7d9
cosign verify-attestation --key cosign.pub --type spdxjson --insecure-ignore-tlog=true ghcr.io/phurb4/examen-docker-k8s-security/frontend@sha256:a5f809dd2bb80e74704e0f1a4c28a3b1908dbb75740c7d96b2a039fe8d022bd6
```

Una verificación correcta termina con código `0`. Con otra clave pública tiene que fallar.

**Por qué `--insecure-ignore-tlog=true`:** las firmas no se registraron en el registro público de transparencia (Rekor),
para no publicar ahí datos mientras el repositorio y los paquetes eran privados. Esa opción omite la búsqueda en el registro;
la firma se sigue comprobando contra `cosign.pub`. cosign muestra una advertencia porque se pierde algo: no hay un registro público
e independiente de cuándo se firmó. La verificación demuestra que firmó quien tiene la clave privada que corresponde a `cosign.pub`;
por sí sola no demuestra con qué pipeline se construyó la imagen.
