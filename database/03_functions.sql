ALTER TABLE ticket DROP CONSTRAINT IF EXISTS chk_ticket_state_times;

ALTER TABLE ticket
    ADD CONSTRAINT chk_ticket_state_times CHECK (
        (status = 'waiting' AND window_id IS NULL AND called_at IS NULL AND finished_at IS NULL)
        OR
        (status = 'called' AND window_id IS NOT NULL AND called_at IS NOT NULL AND finished_at IS NULL)
        OR
        (status IN ('served', 'no_show') AND window_id IS NOT NULL AND called_at IS NOT NULL AND finished_at IS NOT NULL)
        OR
        (status = 'no_show' AND window_id IS NULL AND called_at IS NULL AND finished_at IS NOT NULL)
    );

CREATE OR REPLACE FUNCTION fn_take_ticket(p_service_id INT, p_national_id TEXT)
RETURNS TABLE (
    id INT,
    service_id INT,
    national_id TEXT,
    ticket_date DATE,
    ticket_number INT,
    status TEXT,
    window_id INT,
    created_at TIMESTAMPTZ,
    called_at TIMESTAMPTZ,
    finished_at TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_national_id TEXT := trim(p_national_id);
    v_today DATE := (NOW() AT TIME ZONE 'Asia/Damascus')::date;
    v_next INT;
    v_ticket ticket%ROWTYPE;
BEGIN
    IF v_national_id IS NULL OR v_national_id = '' THEN
        RAISE EXCEPTION 'national_id cannot be empty' USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM service s
         WHERE s.id = p_service_id
           AND s.is_active
    ) THEN
        RAISE EXCEPTION 'service % is inactive or does not exist', p_service_id
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO daily_service_counter (service_id, queue_date, last_number)
    VALUES (p_service_id, v_today, 0)
    ON CONFLICT DO NOTHING;

    SELECT d.last_number
      INTO v_next
      FROM daily_service_counter d
     WHERE d.service_id = p_service_id
       AND d.queue_date = v_today
     FOR UPDATE;

    v_next := v_next + 1;
    UPDATE daily_service_counter d
       SET last_number = v_next
     WHERE d.service_id = p_service_id
       AND d.queue_date = v_today;

    BEGIN
        INSERT INTO ticket (service_id, national_id, ticket_date, ticket_number, status)
        VALUES (p_service_id, v_national_id, v_today, v_next, 'waiting')
        RETURNING * INTO v_ticket;
    EXCEPTION WHEN unique_violation THEN
        RAISE EXCEPTION 'citizen already has an active ticket or ticket number conflicts'
            USING ERRCODE = '23505';
    END;

    RETURN QUERY
    SELECT v_ticket.id, v_ticket.service_id, v_ticket.national_id, v_ticket.ticket_date,
           v_ticket.ticket_number, v_ticket.status, v_ticket.window_id,
           v_ticket.created_at, v_ticket.called_at, v_ticket.finished_at;
END;
$$;

CREATE OR REPLACE FUNCTION fn_call_next_ticket(p_window_id INT, p_employee_id INT)
RETURNS TABLE (
    ticket_id INT,
    ticket_number INT,
    national_id TEXT,
    status TEXT,
    called_at TIMESTAMPTZ
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_service_id INT;
    v_today DATE := (NOW() AT TIME ZONE 'Asia/Damascus')::date;
    v_ticket_id INT;
    v_now TIMESTAMPTZ := NOW();
BEGIN
    SELECT sw.service_id
      INTO v_service_id
      FROM service_window sw
      JOIN employee e ON e.id = sw.employee_id
      JOIN service s ON s.id = sw.service_id
     WHERE sw.id = p_window_id
       AND sw.employee_id = p_employee_id
       AND sw.from_date <= v_today
       AND (sw.to_date IS NULL OR sw.to_date >= v_today)
       AND e.is_active
       AND e.hire_date <= v_today
       AND (e.end_date IS NULL OR e.end_date >= v_today)
       AND s.is_active
     FOR UPDATE OF sw;

    IF v_service_id IS NULL THEN
        RAISE EXCEPTION 'employee is not assigned to an active window'
            USING ERRCODE = '42501';
    END IF;

    IF EXISTS (
        SELECT 1 FROM ticket t
        WHERE t.window_id = p_window_id
          AND t.ticket_date = v_today
          AND t.status = 'called'
    ) THEN
        RAISE EXCEPTION 'window already has an active called ticket'
            USING ERRCODE = '23505';
    END IF;

    SELECT t.id
      INTO v_ticket_id
      FROM ticket t
     WHERE t.service_id = v_service_id
       AND t.ticket_date = v_today
       AND t.status = 'waiting'
     ORDER BY t.ticket_number ASC, t.id ASC
     FOR UPDATE SKIP LOCKED
     LIMIT 1;

    IF v_ticket_id IS NULL THEN
        RETURN;
    END IF;

    RETURN QUERY
    UPDATE ticket t
       SET status = 'called', window_id = p_window_id, called_at = v_now
     WHERE t.id = v_ticket_id
    RETURNING t.id, t.ticket_number, t.national_id, t.status, t.called_at;
END;
$$;

CREATE OR REPLACE FUNCTION fn_complete_ticket(
    p_ticket_id INT,
    p_window_id INT,
    p_employee_id INT
)
RETURNS TABLE (ticket_id INT, status TEXT, finished_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
DECLARE
    v_row ticket%ROWTYPE;
BEGIN
    PERFORM fn_assert_employee_window(p_employee_id, p_window_id);

    SELECT * INTO v_row
      FROM ticket
     WHERE id = p_ticket_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ticket not found' USING ERRCODE = 'P0002';
    END IF;

    IF v_row.status <> 'called'
       OR v_row.window_id IS DISTINCT FROM p_window_id THEN
        RAISE EXCEPTION 'ticket is not currently called on this window'
            USING ERRCODE = '23505';
    END IF;

    RETURN QUERY
    UPDATE ticket t
       SET status = 'served', finished_at = NOW()
     WHERE t.id = p_ticket_id
       AND t.window_id = p_window_id
       AND t.status = 'called'
    RETURNING t.id, t.status, t.finished_at;
END;
$$;

CREATE OR REPLACE FUNCTION fn_mark_no_show(
    p_ticket_id INT,
    p_window_id INT,
    p_employee_id INT
)
RETURNS TABLE (ticket_id INT, status TEXT, finished_at TIMESTAMPTZ)
LANGUAGE plpgsql
AS $$
DECLARE
    v_row ticket%ROWTYPE;
BEGIN
    PERFORM fn_assert_employee_window(p_employee_id, p_window_id);

    SELECT * INTO v_row
      FROM ticket
     WHERE id = p_ticket_id
     FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ticket not found' USING ERRCODE = 'P0002';
    END IF;

    IF v_row.status <> 'called'
       OR v_row.window_id IS DISTINCT FROM p_window_id THEN
        RAISE EXCEPTION 'ticket is not currently called on this window'
            USING ERRCODE = '23505';
    END IF;

    IF v_row.called_at IS NULL OR NOW() < v_row.called_at + INTERVAL '5 minutes' THEN
        RAISE EXCEPTION 'cannot mark no-show before five minutes from call'
            USING ERRCODE = '23505';
    END IF;

    RETURN QUERY
    UPDATE ticket t
       SET status = 'no_show', finished_at = NOW()
     WHERE t.id = p_ticket_id
       AND t.window_id = p_window_id
       AND t.status = 'called'
    RETURNING t.id, t.status, t.finished_at;
END;
$$;

CREATE OR REPLACE FUNCTION fn_close_day_tickets(
    p_actor_user_id INT,
    p_business_date DATE DEFAULT (NOW() AT TIME ZONE 'Asia/Damascus')::date
)
RETURNS TABLE (closed_count INT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_count INT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM app_user
        WHERE id = p_actor_user_id
          AND role = 'admin'
          AND is_active
    ) THEN
        RAISE EXCEPTION 'only an active admin can close the day'
            USING ERRCODE = '42501';
    END IF;

    WITH closed AS (
        UPDATE ticket
           SET status = 'no_show',
               window_id = CASE WHEN status = 'waiting' THEN NULL ELSE window_id END,
               called_at = CASE WHEN status = 'waiting' THEN NULL ELSE called_at END,
               finished_at = COALESCE(finished_at, NOW())
         WHERE ticket_date < p_business_date
           AND status IN ('waiting', 'called')
        RETURNING id
    )
    SELECT COUNT(*) INTO v_count FROM closed;

    RETURN QUERY SELECT v_count;
END;
$$;

CREATE OR REPLACE FUNCTION fn_assert_employee_window(
    p_employee_id INT,
    p_window_id INT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    v_today DATE := (NOW() AT TIME ZONE 'Asia/Damascus')::date;
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM service_window sw
        JOIN employee e ON e.id = sw.employee_id
        JOIN service s ON s.id = sw.service_id
        WHERE sw.id = p_window_id
          AND sw.employee_id = p_employee_id
          AND sw.from_date <= v_today
          AND (sw.to_date IS NULL OR sw.to_date >= v_today)
          AND e.is_active
          AND e.hire_date <= v_today
          AND (e.end_date IS NULL OR e.end_date >= v_today)
          AND s.is_active
    ) THEN
        RAISE EXCEPTION 'employee is not assigned to an active window'
            USING ERRCODE = '42501';
    END IF;
    RETURN TRUE;
END;
$$;

CREATE OR REPLACE FUNCTION fn_get_user_for_login(p_username TEXT)
RETURNS TABLE (
    id INT,
    username TEXT,
    password_hash TEXT,
    role TEXT,
    employee_id INT,
    is_active BOOLEAN
)
LANGUAGE sql
STABLE
AS $$
    SELECT u.id, u.username, u.password_hash, u.role, u.employee_id, u.is_active
    FROM app_user u
    WHERE lower(u.username) = lower(trim(p_username))
    LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION fn_get_active_user(p_user_id INT)
RETURNS TABLE (
    id INT,
    role TEXT,
    employee_id INT,
    is_active BOOLEAN
)
LANGUAGE sql
STABLE
AS $$
    SELECT u.id, u.role, u.employee_id, u.is_active
    FROM app_user u
    WHERE u.id = p_user_id
      AND u.is_active;
$$;

CREATE OR REPLACE FUNCTION fn_create_employee(
    p_actor_user_id INT,
    p_name TEXT,
    p_username TEXT,
    p_password_hash TEXT,
    p_service_id INT,
    p_hire_date DATE DEFAULT (NOW() AT TIME ZONE 'Asia/Damascus')::date
)
RETURNS TABLE (
    employee_id INT,
    app_user_id INT,
    window_id INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_employee_id INT;
    v_app_user_id INT;
    v_window_id INT;
    v_username TEXT := lower(trim(p_username));
    v_name TEXT := trim(p_name);
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM app_user
        WHERE id = p_actor_user_id
          AND role = 'admin'
          AND is_active
    ) THEN
        RAISE EXCEPTION 'only an active admin can create employees'
            USING ERRCODE = '42501';
    END IF;

    IF v_name = '' OR v_username = '' OR trim(p_password_hash) = '' THEN
        RAISE EXCEPTION 'employee name, username, and password hash are required'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM service
        WHERE id = p_service_id
          AND is_active
    ) THEN
        RAISE EXCEPTION 'service does not exist or is inactive'
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO employee (name, is_active, hire_date)
    VALUES (v_name, TRUE, p_hire_date)
    RETURNING id INTO v_employee_id;

    INSERT INTO app_user (username, password_hash, role, employee_id, is_active)
    VALUES (v_username, p_password_hash, 'employee', v_employee_id, TRUE)
    RETURNING id INTO v_app_user_id;

    INSERT INTO service_window (service_id, employee_id, from_date, to_date)
    VALUES (p_service_id, v_employee_id, p_hire_date, NULL)
    RETURNING id INTO v_window_id;

    RETURN QUERY
    SELECT v_employee_id, v_app_user_id, v_window_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_assign_employee_window(
    p_actor_user_id INT,
    p_employee_id INT,
    p_service_id INT
)
RETURNS TABLE (
    employee_id INT,
    window_id INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_today DATE := (NOW() AT TIME ZONE 'Asia/Damascus')::date;
    v_window_id INT;
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM app_user
        WHERE id = p_actor_user_id
          AND role = 'admin'
          AND is_active
    ) THEN
        RAISE EXCEPTION 'only an active admin can assign employees'
            USING ERRCODE = '42501';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM employee
        WHERE id = p_employee_id
          AND is_active
          AND hire_date <= v_today
          AND (end_date IS NULL OR end_date >= v_today)
    ) THEN
        RAISE EXCEPTION 'employee does not exist or is inactive'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM service
        WHERE id = p_service_id
          AND is_active
    ) THEN
        RAISE EXCEPTION 'service does not exist or is inactive'
            USING ERRCODE = '22023';
    END IF;

    UPDATE service_window sw
       SET to_date = v_today
     WHERE sw.employee_id = p_employee_id
       AND sw.to_date IS NULL
       AND sw.id IS NOT NULL;

    INSERT INTO service_window (service_id, employee_id, from_date, to_date)
    VALUES (p_service_id, p_employee_id, v_today, NULL)
    RETURNING id INTO v_window_id;

    RETURN QUERY
    SELECT p_employee_id, v_window_id;
END;
$$;
