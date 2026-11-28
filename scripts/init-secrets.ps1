# Genera las contrasenas locales de la base. No pisa las que ya existen:
# la base solo toma la clave la primera vez que se crea su volumen.
param([string]$Dir = (Join-Path (Join-Path $PSScriptRoot '..') 'secrets'))

$ErrorActionPreference = 'Stop'
$Dir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Dir)
$abc = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'

function New-Password([int]$largo) {
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    $byte = New-Object byte[] 1
    $texto = New-Object Text.StringBuilder
    try {
        while ($texto.Length -lt $largo) {
            $rng.GetBytes($byte)
            # 248 = 62 * 4: se descarta el resto para que todos los caracteres sean igual de probables
            if ($byte[0] -lt 248) { [void]$texto.Append($abc[$byte[0] % 62]) }
        }
    }
    finally { $rng.Dispose() }
    return $texto.ToString()
}

[void](New-Item -ItemType Directory -Force -Path $Dir)
foreach ($nombre in @('db_admin_password.txt', 'db_app_password.txt')) {
    $ruta = Join-Path $Dir $nombre
    if (Test-Path $ruta) {
        Write-Host "Ya existe, no se cambia: $nombre"
    }
    else {
        # ASCII, sin BOM y sin salto de linea final
        [IO.File]::WriteAllText($ruta, (New-Password 32), [Text.Encoding]::ASCII)
        Write-Host "Creado: $nombre"
    }
}
