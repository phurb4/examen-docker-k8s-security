# Prueba la base de datos en un contenedor temporal sin root.
# Usa claves de prueba en una carpeta temporal. Al terminar elimina SOLO lo que creo:
# el contenedor vulnreg-test-db-*, su volumen anonimo y la carpeta temporal.
$ErrorActionPreference = 'Continue'
$id = [guid]::NewGuid().ToString('N').Substring(0, 8)
$name = "vulnreg-test-db-$id"
$tmp = Join-Path ([IO.Path]::GetTempPath()) "vulnreg-test-$id"
$dbDir = Join-Path (Join-Path $PSScriptRoot '..') 'db'
$script:fallas = 0
$creado = $false

function Check($nombre, $ok, $detalle) {
    if ($ok) { Write-Host "OK    $nombre" }
    else { Write-Host "FALLA $nombre :: $detalle"; $script:fallas++ }
}

# Ejecuta SQL como el usuario limitado, por la red del contenedor (exige la clave).
function Sql($sql, $clave) {
    if (-not $clave) { $clave = '$(cat /run/secrets/db_app_password)' }
    $cmd = 'PGPASSWORD=' + $clave + ' psql -h $(hostname -i) -U findings_app -d findings -v ON_ERROR_STOP=1 -tA'
    $salida = $sql | docker exec -i $name sh -c $cmd 2>&1
    $codigo = $LASTEXITCODE
    return @{ codigo = $codigo; texto = (($salida | ForEach-Object { "$_" }) -join "`n") }
}
function Permite($nombre, $sql) {
    $r = Sql $sql
    Check $nombre ($r.codigo -eq 0) $r.texto
}
function Rechaza($nombre, $sql, $motivo) {
    $r = Sql $sql
    Check $nombre (($r.codigo -ne 0) -and ($r.texto -match $motivo)) $r.texto
}

try {
    docker build -t vulnreg-db:dev $dbDir
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo construir la imagen' }

    & (Join-Path $PSScriptRoot 'init-secrets.ps1') -Dir $tmp | Out-Null
    $admin = Join-Path $tmp 'db_admin_password.txt'
    $app = Join-Path $tmp 'db_app_password.txt'

    docker run -d --name $name --read-only --cap-drop ALL --security-opt no-new-privileges `
        --tmpfs /tmp --tmpfs /var/run/postgresql `
        -e POSTGRES_PASSWORD_FILE=/run/secrets/db_admin_password `
        --mount "type=bind,source=$admin,target=/run/secrets/db_admin_password,readonly" `
        --mount "type=bind,source=$app,target=/run/secrets/db_app_password,readonly" `
        vulnreg-db:dev | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'No se pudo crear el contenedor de prueba' }
    $creado = $true

    $lista = $false
    foreach ($i in 1..60) {
        docker exec $name sh -c 'pg_isready -h $(hostname -i) -U postgres -d findings' 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { $lista = $true; break }
        Start-Sleep -Seconds 2
    }
    if (-not $lista) {
        docker logs --tail 40 $name
        throw 'La base no quedo lista a tiempo'
    }

    $uid = "$(docker exec $name stat -c %u /proc/1)".Trim()
    Check 'el proceso principal no es root (uid 70)' ($uid -eq '70') "uid=$uid"

    Permite 'hay datos de ejemplo' "SELECT 1 / (count(*) > 0)::int FROM findings;"
    Permite 'puede cargar' "INSERT INTO findings(title,component,severity,description) VALUES ('prueba','api','alta','d');"
    Permite 'puede resolver' "UPDATE findings SET status='resuelto', resolution_note='corregido' WHERE title='prueba';"
    Rechaza 'no permite resuelto sin nota' "INSERT INTO findings(title,component,severity,description,status) VALUES ('x','api','alta','d','resuelto');" 'violates check constraint'
    Rechaza 'no permite gravedad inventada' "INSERT INTO findings(title,component,severity,description) VALUES ('x','api','urgente','d');" 'violates check constraint'
    Rechaza 'no permite titulo de 121' "INSERT INTO findings(title,component,severity,description) VALUES (repeat('a',121),'api','alta','d');" 'value too long'
    Rechaza 'no permite titulo vacio' "INSERT INTO findings(title,component,severity,description) VALUES ('   ','api','alta','d');" 'violates check constraint'
    Rechaza 'no puede borrar' "DELETE FROM findings;" 'permission denied'
    Rechaza 'no puede vaciar' "TRUNCATE findings;" 'permission denied'
    Rechaza 'no puede eliminar la tabla' "DROP TABLE findings;" 'must be owner'
    Rechaza 'no puede crear tablas' "CREATE TABLE t(a int);" 'permission denied'
    Rechaza 'no puede crear temporales' "CREATE TEMP TABLE t(a int);" 'permission denied'

    $r = Sql 'SELECT 1;' 'incorrecta'
    Check 'rechaza una clave incorrecta' (($r.codigo -ne 0) -and ($r.texto -match 'password authentication failed')) $r.texto

    $logs = (docker logs $name 2>&1 | ForEach-Object { "$_" }) -join "`n"
    $clave = [IO.File]::ReadAllText($app)
    Check 'la clave no aparece en los logs' (-not $logs.Contains($clave)) 'aparece en los logs'
}
catch {
    Write-Host "ERROR: $_"
    $script:fallas++
}
finally {
    if ($creado) { docker rm -f -v $name | Out-Null }
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
}

if ($script:fallas -gt 0) { Write-Host "RESULTADO: $($script:fallas) fallas"; exit 1 }
Write-Host 'RESULTADO: todo OK'
exit 0
