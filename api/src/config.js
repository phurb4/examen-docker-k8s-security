// Lee la configuracion de las variables de entorno. La clave llega en un archivo.
import { readFileSync } from 'node:fs';

function puerto(env, nombre, porDefecto) {
  const texto = env[nombre] ?? String(porDefecto);
  const numero = Number(texto);
  if (!/^\d+$/.test(texto) || numero < 1 || numero > 65535) {
    throw new Error(`${nombre} no es un puerto valido`);
  }
  return numero;
}

function leerClave(archivo) {
  // Se quita solo un salto de linea final: es lo mismo que hace la base al leer el archivo.
  const clave = readFileSync(archivo, 'utf8').replace(/\n$/, '');
  // \s incluye espacios, \r y la marca BOM que agregan algunos editores de Windows.
  if (clave === '' || /[\s\u0000]/.test(clave)) {
    throw new Error('El archivo de la clave esta vacio o tiene caracteres invisibles. Generalo con scripts/init-secrets.ps1');
  }
  return clave;
}

export function loadConfig(env = process.env) {
  if (!env.DB_HOST) throw new Error('Falta la variable DB_HOST');
  return {
    port: puerto(env, 'PORT', 3000),
    db: {
      host: env.DB_HOST,
      port: puerto(env, 'DB_PORT', 5432),
      database: env.DB_NAME ?? 'findings',
      user: env.DB_USER ?? 'findings_app',
      password: leerClave(env.DB_PASSWORD_FILE ?? '/run/secrets/db_app_password'),
    },
  };
}
