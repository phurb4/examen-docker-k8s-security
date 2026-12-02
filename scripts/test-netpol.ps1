# Prueba las reglas de red del cluster: dos conexiones permitidas y diez que deben estar bloqueadas.
# Usa los pods reales y un pod temporal en otro namespace. Solo borra el pod que crea.
$ns = 'findings'
$externo = 'vulnreg-test-netpol-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$script:fallas = 0
$creado = $false

# Codigo para las imagenes con Node (usa solo comillas simples)
$js = "const s=require('net').connect({host:process.argv[1],port:Number(process.argv[2])});" +
      "const fin=r=>{console.log(r);s.destroy();process.exit(0)};s.setTimeout(3000);" +
      "s.on('connect',()=>fin('CONECTA'));s.on('error',()=>fin('BLOQUEADO'));s.on('timeout',()=>fin('BLOQUEADO'));"

function DesdeShell($pod, $destino, $puerto) {
    return "$(kubectl exec -n $ns $pod -- sh -c "nc -z -w 3 $destino $puerto && echo CONECTA || echo BLOQUEADO" 2>$null)".Trim()
}
function DesdeNode($espacio, $pod, $destino, $puerto) {
    return "$(kubectl exec -n $espacio $pod -- node -e $js $destino $puerto 2>$null)".Trim()
}
function Ver($obtenido, $esperado, $texto) {
    if ($obtenido -eq $esperado) { Write-Host "OK    $texto -> $obtenido" }
    else {
        if (-not $obtenido) { $obtenido = 'SIN RESPUESTA (error al ejecutar la prueba)' }
        Write-Host "FALLA $texto -> $obtenido (debe ser $esperado)"
        $script:fallas++
    }
}
function Ip($tipo, $nombre, $campo) {
    $valor = "$(kubectl get $tipo $nombre -n $ns -o "jsonpath={$campo}")".Trim()
    if (-not $valor) { throw "no se pudo leer la IP de $nombre" }
    return $valor
}

try {
    if ("$(kubectl config current-context)".Trim() -ne 'docker-desktop') { throw 'kubectl no apunta a docker-desktop' }

    $ipDb = Ip 'service' 'db' '.spec.clusterIP'
    $ipApi = Ip 'service' 'api' '.spec.clusterIP'
    $ipFront = Ip 'service' 'frontend' '.spec.clusterIP'
    $ipPodDb = Ip 'pod' 'db-0' '.status.podIP'

    $manifiesto = @"
apiVersion: v1
kind: Pod
metadata:
  name: $externo
  namespace: default
spec:
  restartPolicy: Never
  automountServiceAccountToken: false
  enableServiceLinks: false
  securityContext:
    runAsNonRoot: true
    runAsUser: 1000
    runAsGroup: 1000
    seccompProfile:
      type: RuntimeDefault
  containers:
    - name: prueba
      image: ghcr.io/phurb4/examen-docker-k8s-security/api@sha256:9d4aa5bde6bcb141221c8b75adeba4094b5a4ef8a946c1f9147d5271bb3102fb
      imagePullPolicy: IfNotPresent
      command: ["node", "-e", "setTimeout(()=>{},600000)"]
      securityContext:
        allowPrivilegeEscalation: false
        readOnlyRootFilesystem: true
        capabilities:
          drop: ["ALL"]
"@
    $manifiesto | kubectl create -f - | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'no se pudo crear el pod de prueba' }
    $creado = $true
    kubectl wait --for=condition=Ready "pod/$externo" -n default --timeout=90s | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'el pod de prueba no quedo listo' }

    Write-Host '--- Permitido'
    Ver (DesdeShell 'deployment/frontend' 'api' 3000) 'CONECTA' 'Front End a api:3000'
    Ver (DesdeNode $ns 'deployment/api' 'db' 5432) 'CONECTA' 'API a db:5432'

    Write-Host '--- Debe estar bloqueado'
    Ver (DesdeShell 'deployment/frontend' 'db' 5432) 'BLOQUEADO' 'Front End a la base por nombre'
    Ver (DesdeShell 'deployment/frontend' $ipDb 5432) 'BLOQUEADO' 'Front End a la base por IP del servicio'
    Ver (DesdeShell 'deployment/frontend' $ipPodDb 5432) 'BLOQUEADO' 'Front End a la base por IP del pod'
    Ver (DesdeNode $ns 'deployment/api' $ipFront 8080) 'BLOQUEADO' 'API al Front End'
    Ver (DesdeShell 'statefulset/db' $ipApi 3000) 'BLOQUEADO' 'Base a la API'
    Ver (DesdeShell 'deployment/frontend' '1.1.1.1' 443) 'BLOQUEADO' 'Front End a internet'
    Ver (DesdeNode $ns 'deployment/api' '1.1.1.1' 443) 'BLOQUEADO' 'API a internet'
    Ver (DesdeNode 'default' $externo $ipDb 5432) 'BLOQUEADO' 'Otro namespace a la base'
    Ver (DesdeNode 'default' $externo $ipApi 3000) 'BLOQUEADO' 'Otro namespace a la API'
    Ver (DesdeNode 'default' $externo $ipFront 8080) 'BLOQUEADO' 'Otro namespace al Front End'
}
catch {
    Write-Host "ERROR: $($_.Exception.Message)"
    $script:fallas++
}
finally {
    if ($creado) { kubectl delete pod $externo -n default --wait=false | Out-Null }
}

if ($script:fallas -gt 0) { Write-Host "RESULTADO: $($script:fallas) fallas"; exit 1 }
Write-Host 'RESULTADO: todo OK'
exit 0
