# Prueba docker-compose.yml en un proyecto aparte (vulnreg-test-compose-*), con claves
# temporales y un volumen nuevo. Al terminar elimina SOLO lo de ese proyecto y su carpeta
# temporal. No toca el proyecto "vulnreg" ni sus datos. Necesita libre el puerto 8080.
$ErrorActionPreference = 'Continue'
$id = [guid]::NewGuid().ToString('N').Substring(0, 8)
$proyecto = "vulnreg-test-compose-$id"
$tmp = Join-Path ([IO.Path]::GetTempPath()) $proyecto
$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dc = @('compose', '-p', $proyecto, '-f', (Join-Path $raiz 'docker-compose.yml'))
$secretosAntes = $env:SECRETS_DIR
$script:fallas = 0
$levantado = $false

function Ver($ok, $texto) {
    if ($ok) { Write-Host "OK    $texto" }
    else { Write-Host "FALLA $texto"; $script:fallas++ }
}
function NodoEnRed($codigo) {
    docker run --rm --network "${proyecto}_front" --read-only --cap-drop ALL --security-opt no-new-privileges `
        vulnreg-api-test:dev node -e $codigo | Out-Null
    return ($LASTEXITCODE -eq 0)
}
function IdDe($servicio) { return "$(docker @dc ps -q $servicio)".Trim() }
function EstadoApi($ruta) {
    $js = "fetch('http://127.0.0.1:3000$ruta').then(r=>console.log(r.status),()=>console.log(0))"
    return "$(docker @dc exec -T api node -e $js)".Trim()
}
function EsperarApi($ruta, $esperado) {
    $limite = (Get-Date).AddSeconds(45)
    do {
        $estado = EstadoApi $ruta
        if ($estado -eq $esperado) { return $true }
        Start-Sleep -Seconds 2
    } while ((Get-Date) -lt $limite)
    return $false
}

try {
    & (Join-Path $PSScriptRoot 'init-secrets.ps1') -Dir $tmp | Out-Null
    $env:SECRETS_DIR = $tmp
    $claves = @('db_admin_password.txt', 'db_app_password.txt') | ForEach-Object { [IO.File]::ReadAllText((Join-Path $tmp $_)) }

    $config = (docker @dc config) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw 'docker compose config fallo' }
    Ver (@($claves | Where-Object { $config.Contains($_) }).Count -eq 0) 'la configuracion no muestra las claves'

    docker build -q --target test -t vulnreg-api-test:dev (Join-Path $raiz 'api') | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo construir la imagen de pruebas' }

    $levantado = $true
    docker @dc up -d --build --wait --wait-timeout 180
    if ($LASTEXITCODE -ne 0) { throw 'Los servicios no quedaron saludables' }
    Ver $true 'los tres servicios arrancaron y estan healthy (volumen nuevo)'

    # Protecciones de cada contenedor
    $usuarios = @{ db = '70'; api = '1000'; frontend = '101' }
    foreach ($s in @('db', 'api', 'frontend')) {
        $c = IdDe $s
        Ver ("$(docker inspect $c --format '{{.HostConfig.ReadonlyRootfs}}')".Trim() -eq 'true') "$s : sistema de archivos de solo lectura"
        Ver ("$(docker inspect $c --format '{{range .HostConfig.CapDrop}}{{.}};{{end}}')".Trim() -eq 'ALL;') "$s : sin capacidades"
        Ver ("$(docker inspect $c --format '{{range .HostConfig.SecurityOpt}}{{.}};{{end}}')" -match 'no-new-privileges') "$s : sin escalada de privilegios"
        $uid = "$(docker exec $c stat -c %u /proc/1)".Trim()
        Ver ($uid -eq $usuarios[$s]) "$s : corre sin root (uid $uid)"
        # Puertos publicados, leidos como JSON
        $enlaces = "$(docker inspect $c --format '{{json .HostConfig.PortBindings}}')" | ConvertFrom-Json
        $puertos = @(if ($enlaces) { foreach ($p in $enlaces.PSObject.Properties) { foreach ($b in $p.Value) { "$($b.HostIp):$($b.HostPort)->$($p.Name)" } } }) -join ' '
        if ($s -eq 'frontend') { Ver ($puertos -eq '127.0.0.1:8080->8080/tcp') "$s : publicado solo en 127.0.0.1:8080" }
        else { Ver ($puertos -eq '') "$s : no publica puertos" }
    }

    # Recorrido completo
    docker run --rm --network "${proyecto}_front" --read-only --cap-drop ALL --security-opt no-new-privileges `
        -e BASE_URL=http://frontend:8080 `
        --mount "type=bind,source=$(Join-Path $raiz 'tests'),target=/tests,readonly" `
        vulnreg-api-test:dev node --test --test-reporter=spec /tests/smoke.test.mjs
    Ver ($LASTEXITCODE -eq 0) 'prueba de punta a punta'

    # Persistencia: se carga una marca, se quitan los contenedores y se vuelven a crear
    $marca = "persistencia-$id"
    $crear = "fetch('http://frontend:8080/api/findings',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({title:'$marca',component:'prueba',severity:'baja',description:'Dato ficticio'})}).then(r=>process.exit(r.status===201?0:1),()=>process.exit(1))"
    Ver (NodoEnRed $crear) 'carga el dato de persistencia'
    docker @dc down
    docker @dc up -d --wait --wait-timeout 180
    if ($LASTEXITCODE -ne 0) { throw 'No volvio a levantar' }
    $buscar = "fetch('http://frontend:8080/api/findings').then(r=>r.json()).then(l=>process.exit(JSON.stringify(l).includes('$marca')?0:1),()=>process.exit(1))"
    Ver (NodoEnRed $buscar) 'el dato sigue despues de recrear los contenedores'

    # Redes. Primero el control positivo: la misma herramienta tiene que llegar a la API.
    $web = IdDe 'frontend'
    docker exec $web nc -z -w 3 api 3000
    Ver ($LASTEXITCODE -eq 0) 'desde el Front End se llega a api:3000 (control positivo)'
    docker exec $web nc -z -w 3 db 5432 2>$null
    Ver ($LASTEXITCODE -ne 0) 'desde el Front End NO se llega a db:5432 por nombre'
    $ipDb = "$(docker inspect (IdDe 'db') --format '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}')".Trim()
    docker exec $web nc -z -w 3 $ipDb 5432 2>$null
    Ver ($ipDb -ne '' -and $LASTEXITCODE -ne 0) 'desde el Front End NO se llega a la base por IP'
    $conectar = "const s=require('net').connect(5432,'db');s.setTimeout(3000);s.on('connect',()=>process.exit(0));s.on('error',()=>process.exit(1));s.on('timeout',()=>process.exit(1))"
    docker @dc exec -T api node -e $conectar
    Ver ($LASTEXITCODE -eq 0) 'desde la API se llega a db:5432'

    # Caida y recuperacion de la base, sin reiniciar la API
    $api = IdDe 'api'
    $inicio = "$(docker inspect $api --format '{{.State.StartedAt}}')"
    docker @dc stop db
    Ver (EsperarApi '/health/ready' '503') 'sin base: ready responde 503'
    Ver ((EstadoApi '/health/live') -eq '200') 'sin base: live responde 200'
    docker @dc start db
    Ver (EsperarApi '/health/ready' '200') 'con la base de vuelta: ready responde 200'
    Ver ("$(docker inspect $api --format '{{.State.StartedAt}}')" -eq $inicio) 'la API no se reinicio'

    $logs = (docker @dc logs --no-color) -join "`n"
    Ver (@($claves | Where-Object { $logs.Contains($_) }).Count -eq 0) 'las claves no aparecen en los logs'
}
catch {
    Write-Host "ERROR: $_"
    $script:fallas++
}
finally {
    if ($levantado) {
        if ($script:fallas -gt 0) { Write-Host '--- ultimas lineas de los servicios:'; docker @dc logs --tail 20 --no-color }
        # -v borra solo el volumen de este proyecto de prueba
        docker @dc down -v
    }
    $env:SECRETS_DIR = $secretosAntes
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
}

if ($script:fallas -gt 0) { Write-Host "RESULTADO: $($script:fallas) fallas"; exit 1 }
Write-Host 'RESULTADO: todo OK'
exit 0
