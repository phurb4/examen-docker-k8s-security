-- Datos ficticios de ejemplo. No representan fallas reales de ningun sistema.
INSERT INTO findings (title, component, severity, description) VALUES
    ('Ejemplo: libreria desactualizada', 'servicio-demo', 'alta', 'Dato ficticio para probar la lista.'),
    ('Ejemplo: puerto innecesario abierto', 'contenedor-demo', 'media', 'Dato ficticio para probar los filtros.'),
    ('Ejemplo: etiqueta de imagen sin version', 'imagen-demo', 'baja', 'Dato ficticio de gravedad baja.');

INSERT INTO findings (title, component, severity, description, status, resolution_note) VALUES
    ('Ejemplo: clave de prueba en un archivo', 'repo-demo', 'critica', 'Dato ficticio ya resuelto.', 'resuelto', 'Nota ficticia: se quito el archivo y se cambio la clave de prueba.');
