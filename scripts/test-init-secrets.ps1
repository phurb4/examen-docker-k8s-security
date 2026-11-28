# Prueba de init-secrets.ps1. Trabaja solo en una carpeta temporal propia (vulnreg-test-*).
# No toca la carpeta secrets del proyecto.
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('vulnreg-test-' + [guid]::NewGuid().ToString('N'))
$script = Join-Path $PSScriptRoot 'init-secrets.ps1'
$script:fallas = 0

function Check($nombre, $ok) {
    if ($ok) { Write-Host "OK    $nombre" } else { Write-Host "FALLA $nombre"; $script:fallas++ }
}

try {
    $admin = Join-Path $tmp 'db_admin_password.txt'
    $app = Join-Path $tmp 'db_app_password.txt'

    try { & $script -Dir $tmp | Out-Null } catch { Write-Host "Error al ejecutar init-secrets.ps1: $_" }
    Check 'crea los dos archivos' ((Test-Path $admin) -and (Test-Path $app))

    if ((Test-Path $admin) -and (Test-Path $app)) {
        foreach ($f in @($admin, $app)) {
            $nombre = Split-Path $f -Leaf
            $bytes = [IO.File]::ReadAllBytes($f)
            Check "$nombre tiene 32 bytes (sin BOM ni salto final)" ($bytes.Length -eq 32)
            $texto = [Text.Encoding]::ASCII.GetString($bytes)
            Check "$nombre usa solo letras y numeros" ($texto -cmatch '\A[A-Za-z0-9]{32}\z')
        }
        $h1 = (Get-FileHash $admin).Hash
        $h2 = (Get-FileHash $app).Hash
        Check 'las dos claves son distintas' ($h1 -ne $h2)

        & $script -Dir $tmp | Out-Null
        Check 'una segunda ejecucion no cambia las claves' (((Get-FileHash $admin).Hash -eq $h1) -and ((Get-FileHash $app).Hash -eq $h2))

        Remove-Item $app
        & $script -Dir $tmp | Out-Null
        Check 'si falta una, crea solo esa' ((Test-Path $app) -and ((Get-FileHash $admin).Hash -eq $h1))
    }
}
finally {
    if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
}

if ($script:fallas -gt 0) { Write-Host "RESULTADO: $($script:fallas) fallas"; exit 1 }
Write-Host 'RESULTADO: todo OK'
exit 0
