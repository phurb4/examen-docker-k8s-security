# Prueba del bonus: el agente de prueba corre aislado.
# 1) Permisos del pod, 2) el cluster rechaza un pod inseguro, 3) una conexion permitida y las bloqueadas.
# Crea un pod temporal en el namespace default y lo borra al terminar. No toca nada mas.
$ns = 'agente-sandbox'
$externo = 'vulnreg-test-agente-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
$script:fallas = 0
$creado = $false

# Codigo para las imagenes con Node (usa solo comillas simples)
$jsConexion = "const s=require('net').connect({host:process.argv[1],port:Number(process.argv[2])});" +
      "const fin=r=>{console.log(r);s.destroy();process.exit(0)};s.setTimeout(3000);" +
      "s.on('connect',()=>fin('CONECTA'));s.on('error',()=>fin('BLOQUEADO'));s.on('timeout',()=>fin('BLOQUEADO'));"
$jsUid = "console.log(process.getuid())"
$jsSock = "const f=require('fs');console.log(f.existsSync('/var/run/docker.sock')||f.existsSync('/run/docker.sock')?'EXISTE':'NO EXISTE')"
$jsEscribir = "try{require('fs').writeFileSync('/prueba.txt','x');console.log('ESCRIBIO')}catch(e){console.log('DENEGADO')}"
$jsToken = "console.log(require('fs').existsSync('/var/run/secrets/kubernetes.io/serviceaccount/token')?'MONTADO':'NO MONTADO')"

function Ejecutar($espacio, $destino, $codigo, $argumentos) {
    return "$(kubectl exec -n $espacio $destino -- node -e $codigo @argumentos 2>$null)".Trim()
}
function Conexion($espacio, $pod, $host_, $puerto) { return Ejecutar $espacio $pod $jsConexion @($host_, "$puerto") }
function Ver($obtenido, $esperado, $texto) {
    if ($obtenido -eq $esperado) { Write-Host "OK    $texto -> $obtenido" }
    else {
        if (-not $obtenido) { $obtenido = 'SIN RESPUESTA (error al ejecutar la prueba)' }
        Write-Host "FALLA $texto -> $obtenido (debe ser $esperado)"
        $script:fallas++
    }
}
function Json($argumentos) { return (kubectl @argumentos -o json | ConvertFrom-Json) }

try {
    if ("$(kubectl config current-context)".Trim() -ne 'docker-desktop') { throw 'kubectl no apunta a docker-desktop' }

    $ipHerramienta = (Json @('get', 'service', 'herramienta', '-n', $ns)).spec.clusterIP
    $ipApiCluster = (Json @('get', 'service', 'kubernetes', '-n', 'default')).spec.clusterIP
    $ipNodo = ((Json @('get', 'nodes')).items[0].status.addresses | Where-Object { $_.type -eq 'InternalIP' }).address
    $ipApiApp = (Json @('get', 'service', 'api', '-n', 'findings')).spec.clusterIP
    $ipPodDb = (Json @('get', 'pod', 'db-0', '-n', 'findings')).status.podIP
    if (-not ($ipHerramienta -and $ipApiCluster -and $ipNodo -and $ipApiApp -and $ipPodDb)) { throw 'no se pudieron leer las IP necesarias (la aplicacion en findings tiene que estar desplegada)' }

    Write-Host '--- 1. Permisos del agente'
    $pod = (Json @('get', 'pod', '-n', $ns, '-l', 'app=agente')).items[0]
    $c = $pod.spec.containers[0]
    $hostPath = @($pod.spec.volumes | Where-Object { $_.hostPath }).Count
    Ver "$($pod.spec.securityContext.runAsNonRoot)" 'True' 'Corre sin root (runAsNonRoot)'
    Ver "$($c.securityContext.privileged)" 'False' 'No es privilegiado'
    Ver "$($c.securityContext.allowPrivilegeEscalation)" 'False' 'Sin escalada de privilegios'
    Ver "$($c.securityContext.capabilities.drop -join ',')" 'ALL' 'Sin capacidades de Linux'
    Ver "$hostPath" '0' 'Sin volumenes del nodo (hostPath), por lo tanto sin docker.sock'
    Ver "$([bool]$pod.spec.hostNetwork)" 'False' 'No usa la red del nodo'
    Ver (Ejecutar $ns 'deployment/agente' $jsUid @()) '1000' 'Usuario del proceso (uid)'
    Ver (Ejecutar $ns 'deployment/agente' $jsSock @()) 'NO EXISTE' 'docker.sock dentro del contenedor'
    Ver (Ejecutar $ns 'deployment/agente' $jsEscribir @()) 'DENEGADO' 'Escribir en el sistema de archivos'
    Ver (Ejecutar $ns 'deployment/agente' $jsToken @()) 'NO MONTADO' 'Token del cluster'

    Write-Host '--- 2. El cluster rechaza un pod inseguro en este espacio'
    $inseguro = @"
apiVersion: v1
kind: Pod
metadata:
  name: inseguro-prueba
  namespace: $ns
spec:
  containers:
    - name: x
      image: ghcr.io/phurb4/examen-docker-k8s-security/api@sha256:9d4aa5bde6bcb141221c8b75adeba4094b5a4ef8a946c1f9147d5271bb3102fb
      securityContext:
        privileged: true
      volumeMounts:
        - name: sock
          mountPath: /var/run/docker.sock
  volumes:
    - name: sock
      hostPath:
        path: /var/run/docker.sock
"@
    $salida = "$($inseguro | kubectl apply --dry-run=server -f - 2>&1)"
    $rechazado = ($LASTEXITCODE -ne 0) -and ($salida -match 'PodSecurity|violates')
    Ver $(if ($rechazado) { 'RECHAZADO' } else { "ACEPTADO: $salida" }) 'RECHAZADO' 'Pod privilegiado con docker.sock'

    Write-Host '--- 3. Red'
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
    Ver (Conexion $ns 'deployment/agente' 'herramienta' 8080) 'CONECTA' 'Agente a herramienta:8080 (por nombre)'

    Write-Host '--- Debe estar bloqueado (salida del agente)'
    Ver (Conexion $ns 'deployment/agente' '1.1.1.1' 443) 'BLOQUEADO' 'Agente a internet (1.1.1.1:443)'
    Ver (Conexion $ns 'deployment/agente' 'example.com' 443) 'BLOQUEADO' 'Agente a internet por nombre (example.com:443)'
    Ver (Conexion $ns 'deployment/agente' $ipApiCluster 443) 'BLOQUEADO' 'Agente a la API del cluster'
    Ver (Conexion $ns 'deployment/agente' $ipNodo 10250) 'BLOQUEADO' 'Agente al kubelet del nodo'
    Ver (Conexion $ns 'deployment/agente' '169.254.169.254' 80) 'BLOQUEADO' 'Agente a la metadata de la nube'
    Ver (Conexion $ns 'deployment/agente' $ipApiApp 3000) 'BLOQUEADO' 'Agente a la API de la aplicacion (findings)'
    Ver (Conexion $ns 'deployment/agente' $ipPodDb 5432) 'BLOQUEADO' 'Agente a la base de la aplicacion (findings)'

    Write-Host '--- Control: un pod en default (sin NetworkPolicy) si llega a esos destinos'
    Ver (Conexion 'default' $externo $ipApiCluster 443) 'CONECTA' 'Control: pod sin reglas a la API del cluster'
    $internet = Conexion 'default' $externo '1.1.1.1' 443
    if ($internet -eq 'CONECTA') { Write-Host 'OK    Control: pod sin reglas a internet (1.1.1.1:443) -> CONECTA' }
    else { Write-Host "AVISO Control: pod sin reglas a internet (1.1.1.1:443) -> $internet. Esta PC no tiene salida a internet: el bloqueo a internet del agente no se distingue del de la red." }

    Write-Host '--- Debe estar bloqueado (entrada a la herramienta)'
    Ver (Conexion 'default' $externo $ipHerramienta 8080) 'BLOQUEADO' 'Otro namespace a la herramienta'
    Ver (Conexion 'findings' 'deployment/api' $ipHerramienta 8080) 'BLOQUEADO' 'API de findings a la herramienta'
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
