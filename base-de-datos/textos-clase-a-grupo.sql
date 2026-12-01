-- Textos de "clase" a "grupo" en la base ya desplegada (las bases nuevas ya los traen en esquema.sql).
-- Solo reemplaza tres funciones: cambian los mensajes de error y el detalle que se anota en la bitácora
-- al usar un código QR. No toca tablas ni datos; lo ya anotado en la bitácora queda como estaba.
-- Se corre UNA vez en el editor SQL de Neon (rama de producción). Es seguro repetirlo.

BEGIN;

CREATE OR REPLACE FUNCTION usar_invitacion(p_codigo text, p_cuenta int) RETURNS int LANGUAGE plpgsql AS $$
DECLARE
    v_inv invitaciones%ROWTYPE;
    v_cta cuentas%ROWTYPE;
BEGIN
    SELECT * INTO v_cta FROM cuentas WHERE id = p_cuenta;
    IF v_cta.rol IS DISTINCT FROM 'estudiante' OR NOT v_cta.activa THEN
        RAISE EXCEPTION 'Solo un estudiante activo puede usar un código de invitación';
    END IF;
    SELECT * INTO v_inv FROM invitaciones WHERE codigo = p_codigo FOR UPDATE;   -- bloquea: nadie más lo usa a la vez
    IF NOT FOUND THEN RAISE EXCEPTION 'El código % no existe', p_codigo; END IF;
    IF v_inv.usada_en IS NOT NULL THEN RAISE EXCEPTION 'El código % ya fue usado', p_codigo; END IF;
    IF v_inv.vence_en <= now() THEN RAISE EXCEPTION 'El código % ya venció', p_codigo; END IF;
    IF EXISTS (SELECT 1 FROM inscripciones WHERE estudiante_id = p_cuenta AND clase_id = v_inv.clase_id) THEN
        RAISE EXCEPTION 'Ya está inscrito en ese grupo';
    END IF;
    UPDATE invitaciones SET usada_en = now() WHERE id = v_inv.id;
    INSERT INTO inscripciones (estudiante_id, clase_id) VALUES (p_cuenta, v_inv.clase_id);
    INSERT INTO bitacora (cuenta_id, cif_registrado, accion, detalle)
    VALUES (p_cuenta, v_cta.cif, 'usó código de invitación',
            format('código %s · se inscribió en el grupo %s', p_codigo, v_inv.clase_id));
    RETURN v_inv.clase_id;
END $$;

CREATE OR REPLACE FUNCTION revisar_profesor_del_estudiante() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_est int;
BEGIN
    IF restaurando() THEN RETURN NEW; END IF;
    SELECT estudiante_id INTO v_est FROM citas WHERE id = NEW.cita_id;
    IF NEW.aprobado_por_id IS NOT NULL AND v_est IS NOT NULL AND NOT es_profesor_de(NEW.aprobado_por_id, v_est) THEN
        RAISE EXCEPTION 'El profesor % no tiene en sus grupos al estudiante %', NEW.aprobado_por_id, v_est;
    END IF;
    IF NEW.cita_id IS NOT NULL AND (SELECT estado FROM citas WHERE id = NEW.cita_id) IN ('cancelada', 'no_asistio') THEN
        RAISE EXCEPTION 'La cita % no se realizó', NEW.cita_id;
    END IF;
    RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION revisar_cita() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_rol text;
BEGIN
    IF restaurando() THEN RETURN NEW; END IF;
    SELECT rol INTO v_rol FROM cuentas WHERE id = NEW.creado_por_id;
    IF v_rol = 'estudiante' AND NEW.estudiante_id <> NEW.creado_por_id THEN
        RAISE EXCEPTION 'Un estudiante solo puede agendar sus propias citas';
    END IF;
    IF TG_OP = 'INSERT' AND v_rol = 'profesor' THEN
        IF NOT es_profesor_de(NEW.creado_por_id, NEW.estudiante_id) THEN
            RAISE EXCEPTION 'El profesor % no tiene en sus grupos al estudiante %', NEW.creado_por_id, NEW.estudiante_id;
        END IF;
        NEW.aprobado_por_id := NEW.creado_por_id;                  -- la cita del profesor ya va aprobada
        NEW.aprobado_en := now();
    END IF;
    -- [ajuste 3] la aprobación se revisa cuando se da: si después el estudiante deja la clase, su cita
    --            ya aprobada se puede seguir marcando como confirmada o atendida
    IF NEW.aprobado_por_id IS NOT NULL AND (TG_OP = 'INSERT' OR NEW.aprobado_por_id IS DISTINCT FROM OLD.aprobado_por_id)
       AND NOT es_profesor_de(NEW.aprobado_por_id, NEW.estudiante_id) THEN
        RAISE EXCEPTION 'El profesor % no tiene en sus grupos al estudiante %', NEW.aprobado_por_id, NEW.estudiante_id;
    END IF;
    IF TG_OP = 'UPDATE' AND NEW.aprobado_por_id IS NOT NULL AND OLD.aprobado_por_id IS NULL AND NEW.aprobado_en IS NULL THEN
        NEW.aprobado_en := now();
    END IF;
    RETURN NEW;
END $$;

COMMIT;
