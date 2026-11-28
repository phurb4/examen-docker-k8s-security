// Revisa los datos que llegan. Las mismas reglas estan repetidas en la base.
export const GRAVEDADES = ['critica', 'alta', 'media', 'baja'];
export const ESTADOS = ['abierto', 'resuelto'];

const esObjeto = (v) => typeof v === 'object' && v !== null && !Array.isArray(v);
const mal = (error) => ({ ok: false, error });

function texto(valor, campo, maximo) {
  if (typeof valor !== 'string') return mal(`${campo}: es obligatorio y debe ser texto`);
  const limpio = valor.trim();
  if (limpio === '') return mal(`${campo}: no puede estar vacio`);
  // PostgreSQL no guarda el caracter nulo ni texto Unicode mal formado.
  if (limpio.includes('\u0000') || !limpio.isWellFormed()) return mal(`${campo}: tiene caracteres no permitidos`);
  // [...texto] cuenta caracteres, igual que la base.
  if ([...limpio].length > maximo) return mal(`${campo}: admite hasta ${maximo} caracteres`);
  return { ok: true, value: limpio };
}

export function validateNewFinding(body) {
  if (!esObjeto(body)) return mal('El cuerpo debe ser un objeto JSON');
  const value = {};
  for (const [campo, maximo] of [['title', 120], ['component', 80], ['description', 500]]) {
    const r = texto(body[campo], campo, maximo);
    if (!r.ok) return r;
    value[campo] = r.value;
  }
  if (!GRAVEDADES.includes(body.severity)) return mal(`severity: debe ser ${GRAVEDADES.join(', ')}`);
  return { ok: true, value: { title: value.title, component: value.component, severity: body.severity, description: value.description } };
}

export function validateNote(body) {
  if (!esObjeto(body)) return mal('El cuerpo debe ser un objeto JSON');
  return texto(body.note, 'note', 500);
}
