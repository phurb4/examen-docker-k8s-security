# Prueba la API contra una base real, con las dos imagenes sin root y de solo lectura.
# Usa claves de prueba en una carpeta temporal. Al terminar elimina SOLO lo que creo:
# los contenedores y la red vulnreg-test-*, el volumen anonimo y la carpeta temporal.
$ErrorActionPreference = 'Continue'
$id = [guid]::NewGuid().ToString('N').Substring(0, 8)
$db = "vulnreg-test-db-$id"
$api = "vulnreg-test-api-$id"
$red = "vulnreg-test-net-$id"
$tmp = Join-Path ([IO.Path]::GetTempPath()) "vulnreg-test-$id"
$raiz = Join-Path $PSScriptRoot '..'
$script:fallas = 0
$creados = @()
$redCreada = $false
$protegido = @('--read-only', '--cap-drop', 'ALL', '--security-opt', 'no-new-privileges')

function Check($nombre, $ok, $detalle) {
    if ($ok) { Write-Host "OK    $nombre" }
    else { Write-Host "FALLA $nombre :: $detalle"; $script:fallas++ }
}

# Corre test/e2e.mjs desde otro contenedor, en la misma red que la API.
function Fase($fase) {
    docker run --rm --network $red @protegido -e API_URL=http://api:3000 -e "FASE=$fase" vulnreg-api-test:dev node test/e2e.mjs
    if ($LASTEXITCODE -ne 0) { $script:fallas++ }
}

try {
    docker build -t vulnreg-db:dev (Join-Path $raiz 'db')
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo construir la base' }
    # La construccion ejecuta las pruebas de la API: si fallan, se frena aca.
    docker build --progress=plain --target test -t vulnreg-api-test:dev (Join-Path $raiz 'api')
    if ($LASTEXITCODE -ne 0) { throw 'Fallaron las pruebas o la construccion de la API' }
    docker build -t vulnreg-api:dev (Join-Path $raiz 'api')
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo construir la API' }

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

    Fase 'normal'

    $uid = "$(docker exec $api stat -c %u /proc/1)".Trim()
    Check 'la API no corre como root (uid 1000)' ($uid -eq '1000') "uid=$uid"
    $gestores = "$(docker run --rm @protegido --entrypoint sh vulnreg-api:dev -c 'command -v npm npx yarn corepack || echo ninguno')".Trim()
    Check 'la imagen final no tiene gestores de paquetes' ($gestores -eq 'ninguno') $gestores
    $inicio = "$(docker inspect -f '{{.State.StartedAt}}' $api)"

    docker stop $db | Out-Null
    Fase 'caida'
    docker start $db | Out-Null
    Fase 'recuperada'

    $despues = "$(docker inspect -f '{{.State.StartedAt}}' $api)"
    Check 'la API no se reinicio durante la caida' ($inicio -eq $despues) "$inicio / $despues"

    $logs = (docker logs $api 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $clave = [IO.File]::ReadAllText($app)
    Check 'la clave no aparece en los logs de la API' (-not $logs.Contains($clave)) 'aparece en los logs'

    docker stop $api | Out-Null
    $salida = "$(docker inspect -f '{{.State.ExitCode}}' $api)".Trim()
    Check 'la API se cierra ordenadamente (codigo 0)' ($salida -eq '0') "codigo=$salida"
}
catch {
    Write-Host "ERROR: $_"
    $script:fallas++
}
finally {
    if (($script:fallas -gt 0) -and ($creados -contains $api)) {
        Write-Host '--- ultimas lineas de la API:'
        docker logs --tail 30 $api
    }
    foreach ($c in $creados) { docker rm -f -v $c | Out-Null }
    if ($redCreada) { docker network rm $red | Out-Null }
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
}

if ($script:fallas -gt 0) { Write-Host "RESULTADO: $($script:fallas) fallas"; exit 1 }
Write-Host 'RESULTADO: todo OK'
exit 0
