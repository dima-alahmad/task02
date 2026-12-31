
CREATE OR REPLACE FUNCTION fn_prevent_terminal_ticket_mutation()
RETURNS TRIGGER 
LANGUAGE plpgsql
AS $$
BEGIN
IF OLD.status IN ('served','no_show') AND (NEW.status IS DISTINCT from OLD.status 
OR NEW.window_id IS DISTINCT FROM OLD.window_id
OR NEW.called_at IS DISTINCT FROM OLD.called_at
OR NEW.finished_at IS DISTINCT FROM OLD.finished_at
OR NEW.ticket_number IS DISTINCT FROM OLD.ticket_number
OR NEW.service_id IS DISTINCT FROM OLD.service_id
OR NEW.ticket_date IS DISTINCT FROM OLD.ticket_date
OR NEW.national_id IS DISTINCT FROM OLD.national_id)
THEN
RAISE EXCEPTION 'Ticket % is already in terminal status % and cannot be  reopened',
OLD.id,OLD.status
USING ERRCODE='check_violation';
END IF;
RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS trg_queue_tickets_lock_terminal ON ticket;
CREATE TRIGGER trg_queue_tickets_lock_terminal
BEFORE UPDATE ON ticket
FOR EACH ROW
EXECUTE FUNCTION fn_prevent_terminal_ticket_mutation();

CREATE OR REPLACE FUNCTION fn_set_updated_at()
RETURNS TRIGGER 
LANGUAGE plpgsql
AS $$
BEGIN
NEW.updated_at:= NOW();
RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_employee_set_updated_at ON employee;
CREATE TRIGGER trg_employee_set_updated_at
BEFORE UPDATE ON employee 
FOR EACH ROW
EXECUTE FUNCTION fn_set_updated_at();

DROP TRIGGER IF EXISTS trg_service_window_set_updated_at ON service_window;
CREATE TRIGGER trg_service_window_set_updated_at
BEFORE UPDATE ON service_window
FOR EACH ROW
EXECUTE FUNCTION fn_set_updated_at();


CREATE OR REPLACE FUNCTION fn_validate_service_window_employee()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_emp employee%ROWTYPE;
BEGIN
    SELECT *
      INTO v_emp
      FROM employee
     WHERE id = NEW.employee_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Employee % does not exist', NEW.employee_id
            USING ERRCODE = 'foreign_key_violation';
    END IF;

    IF NOT v_emp.is_active
       AND (TG_OP = 'INSERT' OR NEW.to_date IS NULL) THEN
        RAISE EXCEPTION 'Cannot assign inactive employee % to service_window', NEW.employee_id
            USING ERRCODE = 'P0006';
    END IF;

    IF v_emp.hire_date > NEW.from_date THEN
        RAISE EXCEPTION 'Employee % hire_date (%) is after window from_date (%)',
            NEW.employee_id, v_emp.hire_date, NEW.from_date
            USING ERRCODE = 'check_violation';
    END IF;

    IF v_emp.end_date IS NOT NULL AND (NEW.to_date IS NULL OR NEW.to_date > v_emp.end_date) THEN
        RAISE EXCEPTION 'Employee % end_date (%) conflicts with window to_date (%)',
            NEW.employee_id, v_emp.end_date, NEW.to_date
            USING ERRCODE = 'check_violation';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_service_window_employee ON service_window;

CREATE TRIGGER trg_validate_service_window_employee
BEFORE INSERT OR UPDATE OF employee_id, from_date, to_date
ON service_window
FOR EACH ROW
EXECUTE FUNCTION fn_validate_service_window_employee();

CREATE OR REPLACE FUNCTION fn_validate_ticket_window_service()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF NEW.window_id IS NOT NULL THEN
        IF NOT EXISTS (
            SELECT 1
            FROM service_window sw
            WHERE sw.id = NEW.window_id
              AND sw.service_id = NEW.service_id
        ) THEN
            RAISE EXCEPTION 'ticket service does not match window service'
                USING ERRCODE = '23514';
        END IF;
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_validate_ticket_window_service ON ticket;
CREATE TRIGGER trg_validate_ticket_window_service
BEFORE INSERT OR UPDATE OF service_id, window_id
ON ticket
FOR EACH ROW
EXECUTE FUNCTION fn_validate_ticket_window_service();















