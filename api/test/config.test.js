import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { loadConfig } from '../src/config.js';

function conArchivo(contenido, f) {
  const carpeta = mkdtempSync(join(tmpdir(), 'vulnreg-test-'));
  const archivo = join(carpeta, 'clave');
  writeFileSync(archivo, contenido);
  try { return f(archivo); } finally { rmSync(carpeta, { recursive: true, force: true }); }
}

test('valores por defecto y clave leida del archivo', () => {
  conArchivo('Clave123', (archivo) => {
    assert.deepEqual(loadConfig({ DB_HOST: 'db', DB_PASSWORD_FILE: archivo }), {
      port: 3000,
      db: { host: 'db', port: 5432, database: 'findings', user: 'findings_app', password: 'Clave123' },
    });
  });
});

test('un salto de linea final se ignora, igual que lo hace la base', () => {
  conArchivo('Clave123\n', (archivo) => {
    assert.equal(loadConfig({ DB_HOST: 'db', DB_PASSWORD_FILE: archivo }).db.password, 'Clave123');
  });
});

test('BOM, CRLF, espacios o archivo vacio: error claro y sin mostrar la clave', () => {
  for (const contenido of ['﻿Clave123', 'Clave123\r\n', 'Clave 123', '', '\n']) {
    conArchivo(contenido, (archivo) => {
      assert.throws(() => loadConfig({ DB_HOST: 'db', DB_PASSWORD_FILE: archivo }),
        (e) => /clave/i.test(e.message) && !e.message.includes('Clave123'), JSON.stringify(contenido));
    });
  }
});

test('falta DB_HOST o un puerto es invalido', () => {
  conArchivo('Clave123', (archivo) => {
    assert.throws(() => loadConfig({ DB_PASSWORD_FILE: archivo }), /DB_HOST/);
    assert.throws(() => loadConfig({ DB_HOST: 'db', DB_PASSWORD_FILE: archivo, PORT: 'abc' }), /PORT/);
    assert.throws(() => loadConfig({ DB_HOST: 'db', DB_PASSWORD_FILE: archivo, DB_PORT: '70000' }), /DB_PORT/);
  });
});
