import { test, beforeEach, afterEach } from 'node:test';
import assert from 'node:assert/strict';
import http from 'node:http';
import { createApp } from '../src/app.js';
import { crearRepoSimulado } from './fake-repo.js';

let repo;
let servidor;
let url;
let registro;

beforeEach(async () => {
  repo = crearRepoSimulado();
  registro = [];
  servidor = createApp(repo, { log: (linea) => registro.push(linea) });
  await new Promise((ok) => servidor.listen(0, '127.0.0.1', ok));
  url = `http://127.0.0.1:${servidor.address().port}`;
});

afterEach(async () => {
  servidor.closeAllConnections();
  await new Promise((ok) => servidor.close(ok));
});

const valido = { title: 'Titulo', component: 'api', severity: 'alta', description: 'Detalle' };

async function pedir(metodo, ruta, cuerpo, tipo = 'application/json') {
  const opciones = { method: metodo, headers: {} };
  if (cuerpo !== undefined) {
    opciones.body = typeof cuerpo === 'string' || Buffer.isBuffer(cuerpo) ? cuerpo : JSON.stringify(cuerpo);
    if (tipo) opciones.headers['content-type'] = tipo;
  }
  const r = await fetch(url + ruta, opciones);
  const texto = await r.text();
  return { estado: r.status, cabeceras: r.headers, texto, json: texto ? JSON.parse(texto) : null };
}

test('alta valida: 201 y queda abierto', async () => {
  const r = await pedir('POST', '/api/findings', { ...valido, status: 'resuelto' });
  assert.equal(r.estado, 201);
  assert.equal(r.json.status, 'abierto');
  assert.equal(r.json.title, 'Titulo');
});

test('acepta application/json con charset', async () => {
  const r = await pedir('POST', '/api/findings', valido, 'Application/JSON; charset=utf-8');
  assert.equal(r.estado, 201);
});

test('dato invalido: 400 con el motivo y no se guarda', async () => {
  const r = await pedir('POST', '/api/findings', { ...valido, title: '   ' });
  assert.equal(r.estado, 400);
  assert.match(r.json.error, /title/);
  assert.equal(repo.filas.length, 0);
});

test('lista y filtros', async () => {
  await pedir('POST', '/api/findings', valido);
  await pedir('POST', '/api/findings', { ...valido, severity: 'baja' });
  assert.equal((await pedir('GET', '/api/findings')).json.length, 2);
  assert.equal((await pedir('GET', '/api/findings?severity=baja&status=abierto')).json.length, 1);
  assert.equal((await pedir('GET', '/api/findings?severity=&status=')).json.length, 2);
});

test('filtro no permitido: 400', async () => {
  for (const consulta of ['status=x', 'severity=urgente', 'status=abierto&status=resuelto', "severity=alta'--"]) {
    assert.equal((await pedir('GET', `/api/findings?${consulta}`)).estado, 400, consulta);
  }
});

test('sin application/json: 415, tambien al resolver', async () => {
  for (const tipo of ['text/plain', 'application/x-www-form-urlencoded', 'application/jsonx', null]) {
    const r = await pedir('POST', '/api/findings', Buffer.from(JSON.stringify(valido)), tipo);
    assert.equal(r.estado, 415, String(tipo));
  }
  assert.equal((await pedir('PATCH', '/api/findings/1/resolve', '{"note":"x"}', 'text/plain')).estado, 415);
  assert.equal(repo.filas.length, 0);
});

test('cuerpo de mas de 10 KB: 413', async () => {
  const r = await pedir('POST', '/api/findings', { ...valido, relleno: 'a'.repeat(11 * 1024) });
  assert.equal(r.estado, 413);
  assert.equal(repo.filas.length, 0);
});

test('cuerpo grande enviado por partes, sin declarar el largo: 413', async () => {
  const estado = await new Promise((ok, mal) => {
    const pedido = http.request(`${url}/api/findings`, { method: 'POST', headers: { 'content-type': 'application/json' } },
      (respuesta) => { respuesta.resume(); ok(respuesta.statusCode); });
    pedido.on('error', mal);
    for (let i = 0; i < 64; i++) pedido.write('a'.repeat(1024));
    pedido.end();
  });
  assert.equal(estado, 413);
});

test('JSON roto, vacio o con bytes invalidos: 400', async () => {
  for (const cuerpo of ['{"title":', '', Buffer.from([0x7b, 0x22, 0xff, 0x22, 0x7d])]) {
    assert.equal((await pedir('POST', '/api/findings', cuerpo)).estado, 400);
  }
});

test('texto hostil se guarda literal', async () => {
  const hostil = "<img src=x>' OR 1=1 --";
  const r = await pedir('POST', '/api/findings', { ...valido, title: hostil });
  assert.equal(r.estado, 201);
  assert.equal((await pedir('GET', '/api/findings')).json[0].title, hostil);
});

test('resolver: sin nota 400; con nota 200 y queda resuelto', async () => {
  await pedir('POST', '/api/findings', valido);
  assert.equal((await pedir('PATCH', '/api/findings/1/resolve', {})).estado, 400);
  const r = await pedir('PATCH', '/api/findings/1/resolve', { note: 'corregido' });
  assert.equal(r.estado, 200);
  assert.equal(r.json.status, 'resuelto');
  assert.equal(r.json.resolution_note, 'corregido');
});

test('resolver dos veces: 409', async () => {
  await pedir('POST', '/api/findings', valido);
  await pedir('PATCH', '/api/findings/1/resolve', { note: 'uno' });
  assert.equal((await pedir('PATCH', '/api/findings/1/resolve', { note: 'dos' })).estado, 409);
});

test('id inexistente o invalido: 404, sin consultar la base con ids invalidos', async () => {
  assert.equal((await pedir('PATCH', '/api/findings/999999/resolve', { note: 'x' })).estado, 404);
  repo.llamadas.length = 0;
  for (const id of ['abc', '99999999999999999999', '2147483648', '0', '-1', '1.5', '01', '%31']) {
    assert.equal((await pedir('PATCH', `/api/findings/${id}/resolve`, { note: 'x' })).estado, 404, id);
  }
  assert.deepEqual(repo.llamadas, []);
});

test('rutas y metodos desconocidos: 404', async () => {
  for (const [metodo, ruta] of [['GET', '/'], ['GET', '/api'], ['DELETE', '/api/findings'], ['GET', '/api/findings/1'], ['POST', '/health/live']]) {
    assert.equal((await pedir(metodo, ruta)).estado, 404, `${metodo} ${ruta}`);
  }
});

test('un pedido con direccion rara no tumba la API', async () => {
  const estado = await new Promise((ok, mal) => {
    const pedido = http.request({ host: '127.0.0.1', port: servidor.address().port, path: '//[' }, (r) => { r.resume(); ok(r.statusCode); });
    pedido.on('error', mal);
    pedido.end();
  });
  assert.equal(estado, 404);
  assert.equal((await pedir('GET', '/health/live')).estado, 200);
});

test('base caida: live 200, ready 503 y sin detalles internos', async () => {
  repo.caida = true;
  assert.equal((await pedir('GET', '/health/live')).estado, 200);
  const respuestas = [
    await pedir('GET', '/health/ready'),
    await pedir('GET', '/api/findings'),
    await pedir('POST', '/api/findings', valido),
    await pedir('PATCH', '/api/findings/1/resolve', { note: 'x' }),
  ];
  for (const r of respuestas) {
    assert.equal(r.estado, 503);
    assert.doesNotMatch(r.texto, /ECONNREFUSED|10\.9\.8\.7|detalle-interno|at /);
  }
});

test('base recuperada: ready vuelve a 200 sin reiniciar', async () => {
  repo.caida = true;
  assert.equal((await pedir('GET', '/health/ready')).estado, 503);
  repo.caida = false;
  assert.equal((await pedir('GET', '/health/ready')).estado, 200);
});

test('el registro de errores no incluye lo que mando el usuario', async () => {
  repo.caida = true;
  await pedir('POST', '/api/findings', { ...valido, title: 'dato-del-usuario' });
  assert.ok(registro.length > 0);
  assert.doesNotMatch(registro.join('\n'), /dato-del-usuario/);
});

test('cabeceras: JSON, sin cache, nosniff y sin CORS', async () => {
  const r = await pedir('GET', '/api/findings');
  assert.match(r.cabeceras.get('content-type'), /^application\/json/);
  assert.equal(r.cabeceras.get('cache-control'), 'no-store');
  assert.equal(r.cabeceras.get('x-content-type-options'), 'nosniff');
  assert.equal(r.cabeceras.get('access-control-allow-origin'), null);
});
