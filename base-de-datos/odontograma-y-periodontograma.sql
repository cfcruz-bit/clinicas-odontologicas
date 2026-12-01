-- Odontograma por caras y periodontograma. Lo corre crear_tablas en cada despliegue (y restaurar, después de
-- esquema.sql): todo es "si no existe", así que repetirlo no cambia nada ni borra datos.

-- Dos estados más del diente entero: implante y fractura. Se quita la regla vieja, se llame como se llame
DO $$
DECLARE r record;
BEGIN
    FOR r IN SELECT conname FROM pg_constraint WHERE conrelid = 'dientes'::regclass AND contype = 'c'
             AND pg_get_constraintdef(oid) LIKE '%estado%' LOOP
        EXECUTE format('ALTER TABLE dientes DROP CONSTRAINT %I', r.conname);
    END LOOP;
END $$;
ALTER TABLE dientes ADD CONSTRAINT dientes_estado_check CHECK (estado IN
    ('sano', 'caries', 'obturado', 'corona', 'endodoncia', 'ausente', 'extraccion', 'implante', 'fractura'));

-- Lo hallado en cada cara del diente. Cuelga del diente del odontograma: mismo paciente, mismo diente
CREATE TABLE IF NOT EXISTS caras (
    paciente_id  int NOT NULL,
    diente       smallint NOT NULL,
    cara         text NOT NULL CHECK (cara IN ('oclusal', 'mesial', 'distal', 'vestibular', 'lingual')),
    hallazgo     text NOT NULL CHECK (hallazgo IN ('caries', 'obturado', 'sellante')),
    PRIMARY KEY (paciente_id, diente, cara),
    FOREIGN KEY (paciente_id, diente) REFERENCES dientes (paciente_id, diente) ON DELETE CASCADE
);

-- Periodontograma: una fila por diente permanente, con sus 6 sitios en este orden:
--   0-2 vestibular (distal, centro, mesial) y 3-5 lingual o palatino (distal, centro, mesial).
-- margen = de la unión amelocementaria al margen de la encía; negativo si hay recesión.
-- Nivel de inserción clínica (NIC) = sondaje - margen. Un sitio sin medir queda NULL
CREATE TABLE IF NOT EXISTS periodonto (
    paciente_id  int NOT NULL REFERENCES pacientes (id) ON DELETE CASCADE,
    diente       smallint NOT NULL CHECK (diente / 10 BETWEEN 1 AND 4 AND diente % 10 BETWEEN 1 AND 8),
    movilidad    smallint CHECK (movilidad BETWEEN 0 AND 3),
    furca        smallint CHECK (furca BETWEEN 1 AND 3),
    sondaje      smallint[] NOT NULL CHECK (cardinality(sondaje) = 6 AND 0 <= ALL (sondaje) AND 15 >= ALL (sondaje)),
    margen       smallint[] NOT NULL CHECK (cardinality(margen) = 6 AND -15 <= ALL (margen) AND 15 >= ALL (margen)),
    sangrado     boolean[] NOT NULL CHECK (cardinality(sangrado) = 6),
    placa        boolean[] NOT NULL CHECK (cardinality(placa) = 6),
    actualizado_en timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (paciente_id, diente)
);
