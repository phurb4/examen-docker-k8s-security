# Crea el Secret de Kubernetes a partir de las claves locales. No imprime los valores y no pisa uno existente.
$secretos = Join-Path (Join-Path $PSScriptRoot '..') 'secrets'
$admin = Join-Path $secretos 'db_admin_password.txt'
$app = Join-Path $secretos 'db_app_password.txt'

if (-not (Test-Path $admin) -or -not (Test-Path $app)) {
    Write-Host 'ERROR: faltan las claves. Ejecuta antes scripts/init-secrets.ps1'
    exit 1
}

$existe = kubectl get secret db-credentials -n findings --ignore-not-found -o name
if ($LASTEXITCODE -ne 0) { Write-Host 'ERROR: no se pudo consultar el cluster'; exit 1 }
if ($existe) {
    Write-Host 'Ya existe, no se cambia: db-credentials'
    exit 0
}

kubectl create secret generic db-credentials -n findings "--from-file=db_admin_password=$admin" "--from-file=db_app_password=$app"
exit $LASTEXITCODE
