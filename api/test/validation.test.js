import { test } from 'node:test';
import assert from 'node:assert/strict';
import { validateNewFinding, validateNote } from '../src/validation.js';

const base = { title: 'Titulo', component: 'api', severity: 'alta', description: 'Detalle' };

test('alta valida: devuelve solo los campos esperados y sin espacios sobrantes', () => {
  const r = validateNewFinding({ ...base, title: '  Titulo  ', status: 'resuelto', id: 99 });
  assert.deepEqual(r, { ok: true, value: base });
});

test('cuerpo que no es un objeto se rechaza', () => {
  for (const cuerpo of [null, [], 'texto', 7, true, undefined]) {
    assert.equal(validateNewFinding(cuerpo).ok, false, String(cuerpo));
    assert.equal(validateNote(cuerpo).ok, false, String(cuerpo));
  }
});

test('campo faltante, vacio o que no es texto', () => {
  for (const campo of ['title', 'component', 'severity', 'description']) {
    for (const valor of [undefined, '', '   ', '\n\t', 5, null, ['x'], { a: 1 }]) {
      const r = validateNewFinding({ ...base, [campo]: valor });
      assert.equal(r.ok, false, `${campo}=${JSON.stringify(valor)}`);
      assert.match(r.error, new RegExp(campo));
    }
  }
});

test('limites de largo: 120, 80 y 500 pasan; uno mas se rechaza', () => {
  for (const [campo, max] of [['title', 120], ['component', 80], ['description', 500]]) {
    assert.equal(validateNewFinding({ ...base, [campo]: 'a'.repeat(max) }).ok, true, campo);
    assert.equal(validateNewFinding({ ...base, [campo]: 'a'.repeat(max + 1) }).ok, false, campo);
  }
});

test('el largo se cuenta en caracteres, igual que en la base', () => {
  assert.equal(validateNewFinding({ ...base, title: '\u{1F512}'.repeat(120) }).ok, true);
  assert.equal(validateNewFinding({ ...base, title: '\u{1F512}'.repeat(121) }).ok, false);
});

test('caracteres que la base no puede guardar se rechazan', () => {
  assert.equal(validateNewFinding({ ...base, title: 'a\u0000b' }).ok, false);
  assert.equal(validateNewFinding({ ...base, description: 'a\ud800b' }).ok, false);
  assert.equal(validateNote({ note: 'a\u0000b' }).ok, false);
});

test('severidad no permitida', () => {
  for (const severity of ['urgente', 'ALTA', 'crítica']) {
    assert.equal(validateNewFinding({ ...base, severity }).ok, false, severity);
  }
});

test('nota: obligatoria, hasta 500 caracteres', () => {
  assert.deepEqual(validateNote({ note: ' arreglado ' }), { ok: true, value: 'arreglado' });
  assert.equal(validateNote({}).ok, false);
  assert.equal(validateNote({ note: '  ' }).ok, false);
  assert.equal(validateNote({ note: 'a'.repeat(500) }).ok, true);
  assert.equal(validateNote({ note: 'a'.repeat(501) }).ok, false);
});
