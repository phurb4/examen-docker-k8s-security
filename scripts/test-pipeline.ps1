# Corre en la PC los mismos controles que el pipeline, con las mismas imagenes de herramientas
# (las lee de .github/workflows/devsecops.yml). Deja los reportes en reports/ (Git la ignora).
# Al terminar elimina SOLO lo que creo: las etiquetas vulnreg-ci-* de esta corrida y su carpeta temporal.
$ErrorActionPreference = 'Continue'
$id = [guid]::NewGuid().ToString('N').Substring(0, 8)
$raiz = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$tmp = Join-Path ([IO.Path]::GetTempPath()) "vulnreg-test-pipeline-$id"
$reportes = Join-Path $raiz 'reports'
$script:fallas = 0
$etiquetas = @()

function Ver($texto) {
    if ($LASTEXITCODE -eq 0) { Write-Host "OK    $texto" }
    else { Write-Host "FALLA $texto"; $script:fallas++ }
}

$img = @{}
foreach ($linea in Get-Content (Join-Path $raiz '.github\workflows\devsecops.yml')) {
    if ($linea -match '^\s+(\w+)_IMAGE:\s*(\S+@sha256:[a-f0-9]{64})\s*$') { $img[$Matches[1]] = $Matches[2] }
}
if ($img.Count -ne 4) { Write-Host 'ERROR: no se leyeron las 4 herramientas del workflow'; exit 1 }

try {
    [void](New-Item -ItemType Directory -Force -Path $reportes, "$tmp\cache")

    docker run --rm --network none -v "${raiz}:/repo:ro" $img.GITLEAKS git /repo --redact --no-banner
    Ver 'gitleaks (historial)'
    docker run --rm --network none -v "${raiz}:/repo:ro" -w /repo $img.HADOLINT hadolint db/Dockerfile api/Dockerfile frontend/Dockerfile
    Ver 'hadolint'
    docker run --rm --network none -v "${raiz}\k8s:/k8s:ro" $img.KUBELINTER lint /k8s
    Ver 'kube-linter'

    foreach ($nombre in @('db', 'api', 'frontend')) {
        $etiqueta = "vulnreg-ci-${nombre}:$id"
        $carpeta = "$tmp\$nombre"
        [void](New-Item -ItemType Directory -Force -Path $carpeta)
        docker build -t $etiqueta (Join-Path $raiz $nombre)
        Ver "$nombre - construir"
        if ($LASTEXITCODE -ne 0) { continue }
        $etiquetas += $etiqueta
        docker save -o "$carpeta\imagen.tar" $etiqueta
        Ver "$nombre - guardar en archivo"
        if ($LASTEXITCODE -ne 0) { continue }
        docker run --rm -v "${carpeta}:/imagen:ro" -v "${reportes}:/reports" -v "$tmp\cache:/root/.cache/trivy" $img.TRIVY image --input /imagen/imagen.tar --scanners vuln,secret --ignorefile= --format json --output "/reports/trivy-$nombre.json"
        Ver "$nombre - escaneo"
        if ($LASTEXITCODE -ne 0) { continue }
        docker run --rm --network none -v "${reportes}:/reports" $img.TRIVY convert --ignorefile= --format sarif --output "/reports/trivy-$nombre.sarif" "/reports/trivy-$nombre.json"
        Ver "$nombre - reporte SARIF"
        docker run --rm --network none -v "${reportes}:/reports:ro" $img.TRIVY convert --ignorefile= --severity CRITICAL,HIGH --exit-code 1 --format table "/reports/trivy-$nombre.json"
        Ver "$nombre - sin CRITICAL ni HIGH"
    }
}
finally {
    foreach ($e in $etiquetas) { docker image rm $e | Out-Null }
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp }
}

if ($script:fallas -eq 0) { Write-Host 'RESULTADO: todo OK' }
else { Write-Host "RESULTADO: $($script:fallas) fallas"; exit 1 }
