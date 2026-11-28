// Rutas de la API. No habilita CORS: solo la usa el Front End por el mismo origen.
import http from 'node:http';
import { validateNewFinding, validateNote, GRAVEDADES, ESTADOS } from './validation.js';

const MAXIMO_CUERPO = 10 * 1024;
const MAXIMO_ID = 2147483647; // mayor numero que admite la columna id

class ErrorHttp extends Error {
  constructor(estado, mensaje) {
    super(mensaje);
    this.estado = estado;
  }
}

function responder(res, estado, datos, extra = {}) {
  const cuerpo = JSON.stringify(datos);
  res.writeHead(estado, {
    'content-type': 'application/json; charset=utf-8',
    'content-length': Buffer.byteLength(cuerpo),
    'cache-control': 'no-store',
    'x-content-type-options': 'nosniff',
    ...extra,
  });
  res.end(cuerpo);
}

function leerCuerpo(req) {
  return new Promise((ok, mal) => {
    const partes = [];
    let total = 0;
    req.on('data', (parte) => {
      total += parte.length;
      // Se cuenta lo que llega de verdad, no lo que el cliente dice que va a mandar.
      if (total > MAXIMO_CUERPO) {
        partes.length = 0;
        mal(new ErrorHttp(413, 'El cuerpo supera los 10 KB'));
      } else {
        partes.push(parte);
      }
    });
    req.on('end', () => ok(Buffer.concat(partes)));
    req.on('error', () => mal(new ErrorHttp(400, 'No se pudo leer el pedido')));
  });
}

// Exigir application/json tambien impide que un formulario de otro sitio cargue datos.
async function leerJson(req) {
  const tipo = (req.headers['content-type'] ?? '').split(';')[0].trim().toLowerCase();
  if (tipo !== 'application/json') throw new ErrorHttp(415, 'El contenido debe ser application/json');
  const bytes = await leerCuerpo(req);
  try {
    return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(bytes));
  } catch {
    throw new ErrorHttp(400, 'El JSON no es valido');
  }
}

function filtro(parametros, nombre, permitidos) {
  const valores = parametros.getAll(nombre);
  if (valores.length === 0 || (valores.length === 1 && valores[0] === '')) return null;
  if (valores.length > 1 || !permitidos.includes(valores[0])) {
    throw new ErrorHttp(400, `${nombre}: valor no permitido`);
  }
  return valores[0];
}

function validar(resultado) {
  if (!resultado.ok) throw new ErrorHttp(400, resultado.error);
  return resultado.value;
}

export function createApp(repo, { log = console.error } = {}) {
  // Si la base falla, se responde un mensaje generico. En el registro va solo el tipo de error.
  async function enLaBase(operacion) {
    try {
      return await operacion();
    } catch (error) {
      log(`Error de base de datos: ${error.code ?? error.message}`);
      throw new ErrorHttp(503, 'Servicio no disponible');
    }
  }

  async function atender(req, res) {
    let direccion;
    try {
      direccion = new URL(req.url, 'http://localhost');
    } catch {
      throw new ErrorHttp(404, 'No existe');
    }
    const ruta = `${req.method} ${direccion.pathname}`;

    if (ruta === 'GET /health/live') return responder(res, 200, { status: 'ok' });

    if (ruta === 'GET /health/ready') {
      await enLaBase(() => repo.ping());
      return responder(res, 200, { status: 'ok' });
    }

    if (ruta === 'GET /api/findings') {
      const filtros = {
        severity: filtro(direccion.searchParams, 'severity', GRAVEDADES),
        status: filtro(direccion.searchParams, 'status', ESTADOS),
      };
      return responder(res, 200, await enLaBase(() => repo.list(filtros)));
    }

    if (ruta === 'POST /api/findings') {
      const valor = validar(validateNewFinding(await leerJson(req)));
      return responder(res, 201, await enLaBase(() => repo.create(valor)));
    }

    const resolver = /^PATCH \/api\/findings\/([^/]+)\/resolve$/.exec(ruta);
    if (resolver) {
      const id = Number(resolver[1]);
      if (!/^[1-9]\d*$/.test(resolver[1]) || id > MAXIMO_ID) throw new ErrorHttp(404, 'No existe ese hallazgo');
      const nota = validar(validateNote(await leerJson(req)));
      const r = await enLaBase(() => repo.resolve(id, nota));
      if (r.result === 'not_found') throw new ErrorHttp(404, 'No existe ese hallazgo');
      if (r.result === 'already_resolved') throw new ErrorHttp(409, 'El hallazgo ya estaba resuelto');
      return responder(res, 200, r.finding);
    }

    throw new ErrorHttp(404, 'No existe');
  }

  const servidor = http.createServer((req, res) => {
    atender(req, res).catch((error) => {
      if (res.headersSent) return res.destroy();
      if (!(error instanceof ErrorHttp)) {
        log(`Error interno: ${error.name}`);
        return responder(res, 500, { error: 'Error interno' });
      }
      const extra = error.estado === 413 ? { connection: 'close' } : {};
      responder(res, error.estado, { error: error.message }, extra);
      req.resume(); // descarta lo que quede sin leer
    });
  });
  // Corta los pedidos que tardan demasiado en llegar.
  servidor.headersTimeout = 8000;
  servidor.requestTimeout = 10000;
  return servidor;
}
