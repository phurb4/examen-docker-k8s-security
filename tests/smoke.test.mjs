// Prueba de punta a punta: todo se pide al Front End, como lo hace el navegador.
// BASE_URL: direccion del Front End. Carga un dato ficticio y lo resuelve.
import { test } from 'node:test';
import assert from 'node:assert/strict';

const BASE = (process.env.BASE_URL ?? 'http://127.0.0.1:8080').replace(/\/$/, '');
// Texto que parece HTML y SQL: se tiene que guardar tal cual.
const TITULO = `<img src=x onerror=alert(1)>' OR 1=1 -- ${Date.now()}`;
let id;

async function pedir(ruta, { metodo = 'GET', cuerpo } = {}) {
  const r = await fetch(BASE + ruta, {
    method: metodo,
    headers: cuerpo ? { 'content-type': 'application/json' } : {},
    body: cuerpo ? JSON.stringify(cuerpo) : undefined,
    signal: AbortSignal.timeout(15000),
  });
  const texto = await r.text();
  let json = null;
  try { json = JSON.parse(texto); } catch { /* no es JSON */ }
  return { estado: r.status, tipo: r.headers.get('content-type') ?? '', texto, json };
}

for (const [ruta, tipo, contiene] of [
  ['/', /^text\/html/, 'Registro de vulnerabilidades'],
  ['/app.js', /javascript/, '/api/findings'],
  ['/styles.css', /^text\/css/, '{'],
]) {
  test(`la pagina entrega ${ruta}`, async () => {
    const r = await pedir(ruta);
    assert.equal(r.estado, 200);
    assert.match(r.tipo, tipo);
    assert.ok(r.texto.includes(contiene), `falta "${contiene}"`);
  });
}

test('carga un hallazgo y guarda el texto hostil tal cual', async () => {
  const r = await pedir('/api/findings', {
    metodo: 'POST',
    cuerpo: { title: TITULO, component: 'prueba', severity: 'alta', description: 'Dato ficticio' },
  });
  assert.equal(r.estado, 201, r.texto);
  assert.equal(r.json.title, TITULO);
  assert.equal(r.json.status, 'abierto');
  id = r.json.id;
});

test('el hallazgo aparece al filtrar', async () => {
  const r = await pedir('/api/findings?severity=alta&status=abierto');
  assert.equal(r.estado, 200, r.texto);
  assert.ok(r.json.some((f) => f.id === id));
  assert.ok(r.json.every((f) => f.severity === 'alta' && f.status === 'abierto'));
});

test('no resuelve sin nota', async () => {
  const r = await pedir(`/api/findings/${id}/resolve`, { metodo: 'PATCH', cuerpo: { note: ' ' } });
  assert.equal(r.estado, 400, r.texto);
});

test('resuelve con nota y queda guardado', async () => {
  const r = await pedir(`/api/findings/${id}/resolve`, { metodo: 'PATCH', cuerpo: { note: 'Corregido en la prueba' } });
  assert.equal(r.estado, 200, r.texto);
  const lista = await pedir('/api/findings?status=resuelto');
  assert.ok(lista.json.some((f) => f.id === id && f.resolution_note === 'Corregido en la prueba'));
});

for (const ruta of ['/health', '/health/live', '/health/ready']) {
  test(`${ruta} no se expone por el Front End`, async () => {
    assert.equal((await pedir(ruta)).estado, 404);
  });
}
