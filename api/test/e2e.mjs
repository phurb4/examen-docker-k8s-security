// Prueba la API encendida contra la base real. La usa scripts/test-api.ps1.
// API_URL: direccion de la API. FASE: normal, caida o recuperada.
const URL_API = process.env.API_URL;
const FASE = process.env.FASE ?? 'normal';
let fallas = 0;

function comprobar(nombre, ok, detalle = '') {
  console.log(ok ? `OK    ${nombre}` : `FALLA ${nombre} :: ${detalle}`);
  if (!ok) fallas++;
}

async function pedir(metodo, ruta, cuerpo) {
  try {
    const r = await fetch(URL_API + ruta, {
      method: metodo,
      headers: cuerpo ? { 'content-type': 'application/json' } : {},
      body: cuerpo ? JSON.stringify(cuerpo) : undefined,
      signal: AbortSignal.timeout(15000),
    });
    const texto = await r.text();
    return { estado: r.status, texto, json: texto ? JSON.parse(texto) : null };
  } catch (error) {
    return { estado: 0, texto: error.message, json: null };
  }
}

async function esperarLista(segundos) {
  const fin = Date.now() + segundos * 1000;
  while (Date.now() < fin) {
    if ((await pedir('GET', '/health/ready')).estado === 200) return true;
    await new Promise((ok) => setTimeout(ok, 1000));
  }
  return false;
}

const ver = (r) => `${r.estado} ${r.texto.slice(0, 200)}`;
const MARCA = "<img src=x>' OR 1=1 --";

if (FASE === 'normal') {
  comprobar('la API llega a la base (ready 200)', await esperarLista(60));
  let r = await pedir('GET', '/api/findings');
  comprobar('lista los datos de ejemplo', r.estado === 200 && r.json?.length >= 4, ver(r));

  r = await pedir('POST', '/api/findings', { title: MARCA, component: 'e2e', severity: 'critica', description: 'dato ficticio' });
  comprobar('carga y guarda el texto hostil tal cual', r.estado === 201 && r.json.title === MARCA && r.json.status === 'abierto', ver(r));
  const id = r.json?.id;

  r = await pedir('GET', '/api/findings?severity=critica&status=abierto');
  comprobar('el filtro lo encuentra', r.estado === 200 && r.json.some((f) => f.id === id) && r.json.every((f) => f.severity === 'critica' && f.status === 'abierto'), ver(r));

  r = await pedir('POST', '/api/findings', { title: '\u{1F512}'.repeat(120), component: 'c'.repeat(80), severity: 'baja', description: 'd'.repeat(500) });
  comprobar('la base acepta los largos maximos', r.estado === 201, ver(r));

  r = await pedir('POST', '/api/findings', { title: 'a\u0000b', component: 'e2e', severity: 'baja', description: 'x' });
  comprobar('rechaza el caracter nulo con 400', r.estado === 400, ver(r));

  r = await pedir('PATCH', `/api/findings/${id}/resolve`, {});
  comprobar('no resuelve sin nota', r.estado === 400, ver(r));

  const dos = await Promise.all([1, 2].map((n) => pedir('PATCH', `/api/findings/${id}/resolve`, { note: `intento ${n}` })));
  comprobar('dos resoluciones a la vez: una 200 y otra 409', dos.map((x) => x.estado).sort().join() === '200,409', dos.map(ver).join(' | '));

  for (const malo of ['999999', '2147483647', '99999999999999999999', 'abc']) {
    r = await pedir('PATCH', `/api/findings/${malo}/resolve`, { note: 'x' });
    comprobar(`id ${malo}: 404`, r.estado === 404, ver(r));
  }
} else if (FASE === 'caida') {
  let r = await pedir('GET', '/health/live');
  comprobar('base caida: la API sigue viva (live 200)', r.estado === 200, ver(r));
  for (const ruta of ['/health/ready', '/api/findings']) {
    r = await pedir('GET', ruta);
    comprobar(`base caida: ${ruta} responde 503 sin detalles`, r.estado === 503 && !/ECONN|ENOTFOUND|EAI_AGAIN|5432|postgres|findings_app/i.test(r.texto), ver(r));
  }
} else if (FASE === 'recuperada') {
  comprobar('base de vuelta: ready 200 sin reiniciar la API', await esperarLista(60));
  const r = await pedir('GET', '/api/findings');
  comprobar('el dato cargado sigue guardado', r.estado === 200 && r.json.some((f) => f.title === MARCA && f.status === 'resuelto'), ver(r));
} else {
  comprobar('FASE conocida', false, FASE);
}

console.log(fallas === 0 ? `FASE ${FASE}: todo OK` : `FASE ${FASE}: ${fallas} fallas`);
process.exit(fallas === 0 ? 0 : 1);
