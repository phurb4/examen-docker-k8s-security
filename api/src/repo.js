// Consultas a la base. Los datos viajan aparte del comando SQL ($1, $2...).
import pg from 'pg';

const COLUMNAS = 'id, title, component, severity, description, status, resolution_note, created_at';

export function createRepo(configBase, { log = console.error } = {}) {
  const pool = new pg.Pool({
    ...configBase,
    max: 5,
    connectionTimeoutMillis: 3000,
    query_timeout: 5000,
    statement_timeout: 5000,
  });
  // Si la base se cae, las conexiones en espera avisan por aca. Sin esto la API se cerraria.
  pool.on('error', (error) => log(`Se perdio una conexion con la base: ${error.code ?? error.message}`));

  return {
    async list({ severity, status }) {
      const r = await pool.query(
        `SELECT ${COLUMNAS} FROM findings
         WHERE ($1::text IS NULL OR severity = $1) AND ($2::text IS NULL OR status = $2)
         ORDER BY created_at DESC, id DESC`,
        [severity, status],
      );
      return r.rows;
    },
    async create({ title, component, severity, description }) {
      const r = await pool.query(
        `INSERT INTO findings (title, component, severity, description) VALUES ($1, $2, $3, $4) RETURNING ${COLUMNAS}`,
        [title, component, severity, description],
      );
      return r.rows[0];
    },
    async resolve(id, nota) {
      // La condicion status = 'abierto' evita que dos pedidos simultaneos resuelvan lo mismo.
      const r = await pool.query(
        `UPDATE findings SET status = 'resuelto', resolution_note = $2
         WHERE id = $1 AND status = 'abierto' RETURNING ${COLUMNAS}`,
        [id, nota],
      );
      if (r.rowCount === 1) return { result: 'ok', finding: r.rows[0] };
      const existe = await pool.query('SELECT 1 FROM findings WHERE id = $1', [id]);
      return { result: existe.rowCount === 1 ? 'already_resolved' : 'not_found' };
    },
    async ping() {
      await pool.query('SELECT 1 FROM findings LIMIT 1');
    },
    close() {
      return pool.end();
    },
  };
}
