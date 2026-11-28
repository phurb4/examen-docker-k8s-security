// Punto de entrada: arma la API, escucha y se cierra ordenadamente.
import { loadConfig } from './config.js';
import { createRepo } from './repo.js';
import { createApp } from './app.js';

let config;
try {
  config = loadConfig();
} catch (error) {
  console.error(`No se puede iniciar: ${error.message}`);
  process.exit(1);
}

const repo = createRepo(config.db);
const servidor = createApp(repo);
servidor.listen(config.port, '0.0.0.0', () => console.log(`API escuchando en el puerto ${config.port}`));

// Docker y Kubernetes avisan con SIGTERM antes de detener el contenedor.
let cerrando = false;
for (const senal of ['SIGTERM', 'SIGINT']) {
  process.on(senal, () => {
    if (cerrando) return;
    cerrando = true;
    console.log(`Recibido ${senal}: cerrando`);
    setTimeout(() => process.exit(1), 8000).unref();
    servidor.close(async () => {
      await repo.close();
      process.exit(0);
    });
    servidor.closeIdleConnections();
  });
}
