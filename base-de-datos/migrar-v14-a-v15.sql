-- Paso del modelo v14 al v15: la clase del estudiante deja de ser una columna de cuentas (cuentas.clase_id,
-- una sola clase) y pasa a la tabla intermedia inscripciones (varias clases por estudiante).
-- No se pierde nada: cada estudiante que tenía clase queda inscrito en esa misma clase.
-- El programa lo corre solo, dentro de una transacción, si la base todavía tiene cuentas.clase_id
-- (ver crear_tablas en prototipo.py). Si algo falla no cambia nada y el despliegue se detiene.

CREATE TABLE inscripciones (
    estudiante_id  int NOT NULL REFERENCES cuentas (id) ON DELETE CASCADE,
    clase_id       int NOT NULL REFERENCES clases (id) ON DELETE CASCADE,
    inscrito_en    timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (estudiante_id, clase_id)
);
CREATE INDEX ON inscripciones (clase_id);

-- Estos datos ya cumplían las reglas en la v14 (una cuenta desactivada también conserva su clase)
SET LOCAL clinicas.restaurando = 'si';
INSERT INTO inscripciones (estudiante_id, clase_id)
SELECT id, clase_id FROM cuentas WHERE clase_id IS NOT NULL;

SET LOCAL clinicas.restaurando = '';

CREATE TRIGGER rol_estudiante BEFORE INSERT OR UPDATE ON inscripciones
    FOR EACH ROW EXECUTE FUNCTION revisar_rol('estudiante_id', 'estudiante');

CREATE OR REPLACE FUNCTION usar_invitacion(p_codigo text, p_cuenta int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE
    v_inv invitaciones%ROWTYPE;
    v_cta cuentas%ROWTYPE;
BEGIN
    SELECT * INTO v_cta FROM cuentas WHERE id = p_cuenta;
    IF v_cta.rol IS DISTINCT FROM 'estudiante' OR NOT v_cta.activa THEN
        RAISE EXCEPTION 'Solo un estudiante activo puede usar un código de invitación';
    END IF;
    SELECT * INTO v_inv FROM invitaciones WHERE codigo = p_codigo FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'El código % no existe', p_codigo; END IF;
    IF v_inv.usada_en IS NOT NULL THEN RAISE EXCEPTION 'El código % ya fue usado', p_codigo; END IF;
    IF v_inv.vence_en <= now() THEN RAISE EXCEPTION 'El código % ya venció', p_codigo; END IF;
    IF EXISTS (SELECT 1 FROM inscripciones WHERE estudiante_id = p_cuenta AND clase_id = v_inv.clase_id) THEN
        RAISE EXCEPTION 'Ya está inscrito en esa clase';
    END IF;
    UPDATE invitaciones SET usada_en = now() WHERE id = v_inv.id;
    INSERT INTO inscripciones (estudiante_id, clase_id) VALUES (p_cuenta, v_inv.clase_id);
    INSERT INTO bitacora (cuenta_id, cif_registrado, accion, detalle)
    VALUES (p_cuenta, v_cta.cif, 'usó código de invitación',
            format('código %s · se inscribió en la clase %s', p_codigo, v_inv.clase_id));
    RETURN v_inv.clase_id;
END $$;

CREATE OR REPLACE FUNCTION es_profesor_de(p_profesor int, p_estudiante int) RETURNS boolean LANGUAGE sql STABLE AS $$
    SELECT EXISTS (SELECT 1 FROM inscripciones i JOIN clases c ON c.id = i.clase_id
                   WHERE i.estudiante_id = p_estudiante AND c.profesor_id = p_profesor)
$$;

-- La columna se va con su llave, su índice y su CHECK
ALTER TABLE cuentas DROP COLUMN clase_id;

INSERT INTO bitacora (cif_registrado, accion, detalle)
SELECT 'sistema', 'cambió el modelo de datos', format('v14 → v15: %s estudiantes pasados a inscripciones', count(*))
FROM inscripciones;
