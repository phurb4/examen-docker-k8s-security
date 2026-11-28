// Base de datos simulada en memoria: permite probar la API sin PostgreSQL.
// La prueba contra la base real esta en e2e.mjs.
export function crearRepoSimulado() {
  const filas = [];
  const revisar = () => {
    if (repo.caida) throw new Error('connect ECONNREFUSED 10.9.8.7:5432 detalle-interno');
  };
  const repo = {
    filas,
    caida: false,
    llamadas: [],
    async list(filtros) {
      revisar();
      this.llamadas.push(['list', filtros]);
      return filas.filter((f) => (!filtros.severity || f.severity === filtros.severity)
        && (!filtros.status || f.status === filtros.status));
    },
    async create(valor) {
      revisar();
      const fila = { id: filas.length + 1, ...valor, status: 'abierto', resolution_note: null, created_at: new Date().toISOString() };
      filas.push(fila);
      return fila;
    },
    async resolve(id, nota) {
      revisar();
      this.llamadas.push(['resolve', id]);
      const fila = filas.find((f) => f.id === id);
      if (!fila) return { result: 'not_found' };
      if (fila.status === 'resuelto') return { result: 'already_resolved' };
      fila.status = 'resuelto';
      fila.resolution_note = nota;
      return { result: 'ok', finding: fila };
    },
    async ping() { revisar(); },
  };
  return repo;
}
