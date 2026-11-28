# Levanta base, API y Front End temporales y ejecuta tests/smoke.test.mjs.
# Usa claves de prueba en una carpeta temporal. Al terminar elimina SOLO lo que creo:
# los contenedores y la red vulnreg-test-*, los volumenes anonimos y la carpeta temporal.
# Con -Revisar deja la app abierta en http://127.0.0.1:8080 hasta que presiones Enter.
param([switch]$Revisar)
$ErrorActionPreference = 'Continue'
$id = [guid]::NewGuid().ToString('N').Substring(0, 8)
$red = "vulnreg-test-net-$id"
$db = "vulnreg-test-db-$id"
$api = "vulnreg-test-api-$id"
$web = "vulnreg-test-web-$id"
$tmp = Join-Path ([IO.Path]::GetTempPath()) "vulnreg-test-$id"
$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$fallas = 0
$creados = @()
$redCreada = $false
$protegido = @('--read-only', '--cap-drop', 'ALL', '--security-opt', 'no-new-privileges')

try {
    foreach ($parte in @(@('db', 'vulnreg-db:dev'), @('api', 'vulnreg-api:dev'), @('frontend', 'vulnreg-frontend:dev'))) {
        docker build -t $parte[1] (Join-Path $raiz $parte[0])
        if ($LASTEXITCODE -ne 0) { throw "No se pudo construir $($parte[0])" }
    }
    # La etapa de pruebas de la API tiene Node: se usa para correr la prueba de punta a punta.
    docker build --target test -t vulnreg-api-test:dev (Join-Path $raiz 'api')
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo construir la imagen de pruebas' }

    & (Join-Path $PSScriptRoot 'init-secrets.ps1') -Dir $tmp | Out-Null
    $admin = Join-Path $tmp 'db_admin_password.txt'
    $app = Join-Path $tmp 'db_app_password.txt'

    docker network create $red | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la red de prueba' }
    $redCreada = $true

    docker run -d --name $db --network $red --network-alias db @protegido `
        --tmpfs /tmp --tmpfs /var/run/postgresql `
        -e POSTGRES_PASSWORD_FILE=/run/secrets/db_admin_password `
        --mount "type=bind,source=$admin,target=/run/secrets/db_admin_password,readonly" `
        --mount "type=bind,source=$app,target=/run/secrets/db_app_password,readonly" `
        vulnreg-db:dev | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la base de prueba' }
    $creados += $db

    docker run -d --name $api --network $red --network-alias api @protegido `
        -e DB_HOST=db `
        --mount "type=bind,source=$app,target=/run/secrets/db_app_password,readonly" `
        vulnreg-api:dev | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear la API de prueba' }
    $creados += $api

    $puerto = @()
    if ($Revisar) { $puerto = @('-p', '127.0.0.1:8080:8080') }
    docker run -d --name $web --network $red --network-alias web @protegido @puerto `
        --tmpfs /tmp vulnreg-frontend:dev | Out-Null
    $codigo = $LASTEXITCODE
    $creados += $web
    if ($codigo -ne 0) { throw 'No se pudo crear el Front End de prueba' }

    # Espera a que el recorrido completo responda (la base tarda en arrancar).
    $espera = "const f=Date.now()+60000;(async()=>{while(Date.now()<f){try{if((await fetch('http://web:8080/api/findings')).ok)process.exit(0)}catch{}await new Promise(r=>setTimeout(r,1000))}process.exit(1)})()"
    docker run --rm --network $red @protegido vulnreg-api-test:dev node -e $espera
    if ($LASTEXITCODE -ne 0) { throw 'La app no respondio en 60 segundos' }

    docker run --rm --network $red @protegido -e BASE_URL=http://web:8080 `
        --mount "type=bind,source=$(Join-Path $raiz 'tests'),target=/tests,readonly" `
        vulnreg-api-test:dev node --test --test-reporter=spec /tests/smoke.test.mjs
    if ($LASTEXITCODE -ne 0) { $fallas++ }

    $uid = "$(docker exec $web stat -c %u /proc/1)".Trim()
    if ($uid -eq '101') { Write-Host 'OK    el Front End no corre como root (uid 101)' }
    else { Write-Host "FALLA usuario del Front End :: uid=$uid"; $fallas++ }

    # Los tres contenedores deben llegar a estado healthy.
    $formato = '{{if .State.Health}}{{.State.Health.Status}}{{else}}ninguno{{end}}'
    foreach ($c in @($db, $api, $web)) {
        $limite = (Get-Date).AddSeconds(60)
        do {
            $salud = "$(docker inspect $c --format $formato)".Trim()
            if ($salud -ne 'starting') { break }
            Start-Sleep -Seconds 2
        } while ((Get-Date) -lt $limite)
        if ($salud -eq 'healthy') { Write-Host "OK    $c esta healthy" }
        else { Write-Host "FALLA salud de $c :: $salud"; $fallas++ }
    }

    if ($Revisar) { Read-Host 'Abri http://127.0.0.1:8080 y, cuando termines, presiona Enter aca' | Out-Null }
}
catch {
    Write-Host "ERROR: $_"
    $fallas++
}
finally {
    if (($fallas -gt 0) -and ($creados -contains $web)) {
        Write-Host '--- ultimas lineas del Front End:'
        docker logs --tail 30 $web
    }
    foreach ($c in $creados) { docker rm -f -v $c | Out-Null }
    if ($redCreada) { docker network rm $red | Out-Null }
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
}

if ($fallas -gt 0) { Write-Host "RESULTADO: $fallas fallas"; exit 1 }
Write-Host 'RESULTADO: todo OK'
exit 0
