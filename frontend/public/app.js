// Todo dato se muestra con textContent: nunca se interpreta como HTML.
const RUTA = '/api/findings';
const GRAVEDAD = { critica: 'Crítica', alta: 'Alta', media: 'Media', baja: 'Baja' };
const ESTADO = { abierto: 'Abierto', resuelto: 'Resuelto' };

const alta = document.getElementById('alta');
const filtros = document.getElementById('filtros');
const lista = document.getElementById('lista');
const mensaje = document.getElementById('mensaje');
let ultimoPedido = 0;

function avisar(texto, esError = false) {
  mensaje.textContent = texto;
  mensaje.className = esError ? 'error' : '';
}

async function pedir(ruta, metodo = 'GET', cuerpo) {
  let r;
  try {
    r = await fetch(ruta, {
      method: metodo,
      headers: cuerpo ? { 'content-type': 'application/json' } : {},
      body: cuerpo ? JSON.stringify(cuerpo) : undefined,
    });
  } catch {
    throw new Error('No se pudo conectar con el servidor');
  }
  const datos = await r.json().catch(() => null);
  if (!r.ok || datos === null) throw new Error(datos?.error ?? `El servidor respondió ${r.status}`);
  return datos;
}

function crear(etiqueta, texto, clase) {
  const nodo = document.createElement(etiqueta);
  if (texto !== undefined) nodo.textContent = texto;
  if (clase) nodo.className = clase;
  return nodo;
}

// Mientras se envia, el boton queda deshabilitado para no mandar dos veces.
async function enviar(boton, accion) {
  boton.disabled = true;
  try {
    await accion();
  } catch (error) {
    avisar(error.message, true);
  } finally {
    boton.disabled = false;
  }
}

function formularioResolver(id) {
  const formulario = crear('form', undefined, 'resolver');
  const etiqueta = crear('label', 'Nota de resolución ');
  const nota = crear('input');
  nota.required = true;
  nota.maxLength = 500;
  etiqueta.append(nota);
  const boton = crear('button', 'Marcar como resuelto');
  formulario.append(etiqueta, boton);
  formulario.addEventListener('submit', (evento) => {
    evento.preventDefault();
    enviar(boton, async () => {
      await pedir(`${RUTA}/${encodeURIComponent(id)}/resolve`, 'PATCH', { note: nota.value });
      avisar('Hallazgo resuelto');
      await cargar();
    });
  });
  return formulario;
}

function tarjeta(h) {
  const item = crear('li');
  item.append(
    crear('h3', h.title),
    crear('p', `${GRAVEDAD[h.severity] ?? h.severity} · ${ESTADO[h.status] ?? h.status} · ${h.component} · ${new Date(h.created_at).toLocaleDateString('es-AR')}`, `datos ${Object.hasOwn(GRAVEDAD, h.severity) ? h.severity : ''}`),
    crear('p', h.description),
  );
  if (h.status === 'resuelto') item.append(crear('p', `Resolución: ${h.resolution_note}`));
  else item.append(formularioResolver(h.id));
  return item;
}

async function cargar() {
  const numero = ++ultimoPedido;
  const parametros = new URLSearchParams(new FormData(filtros));
  try {
    const hallazgos = await pedir(`${RUTA}?${parametros}`);
    if (numero !== ultimoPedido) return; // llego tarde: ya hay un filtro mas nuevo
    lista.replaceChildren(...hallazgos.map(tarjeta));
    if (hallazgos.length === 0) lista.append(crear('li', 'No hay hallazgos con ese filtro.'));
  } catch (error) {
    if (numero !== ultimoPedido) return;
    lista.replaceChildren();
    avisar(error.message, true);
  }
}

alta.addEventListener('submit', (evento) => {
  evento.preventDefault();
  enviar(alta.querySelector('button'), async () => {
    await pedir(RUTA, 'POST', Object.fromEntries(new FormData(alta)));
    alta.reset();
    avisar('Hallazgo cargado');
    await cargar();
  });
});
filtros.addEventListener('submit', (evento) => evento.preventDefault());
filtros.addEventListener('change', () => { avisar(''); cargar(); });
cargar();
