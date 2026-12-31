CREATE TABLE IF NOT EXISTS employee (
    id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name TEXT NOT NULL CHECK (trim(name) <> ''),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    hire_date DATE NOT NULL,
    end_date DATE DEFAULT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_emp_dates CHECK (end_date IS NULL OR end_date >= hire_date)
);

CREATE TABLE IF NOT EXISTS service (
    id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code TEXT NOT NULL  UNIQUE check (trim(code) <> ''),
    name TEXT NOT NULL UNIQUE check (trim(name) <> ''),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT  NOW()
       
);

CREATE TABLE IF NOT EXISTS service_window (
    id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id INT NOT NULL REFERENCES service(id) ON DELETE RESTRICT,
    employee_id INT NOT NULL REFERENCES employee(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    from_date DATE NOT NULL DEFAULT CURRENT_DATE,
    to_date DATE DEFAULT NULL,
    CONSTRAINT chk_dates CHECK (to_date IS NULL OR to_date >= from_date)
);

CREATE TABLE IF NOT EXISTS daily_service_counter (
    service_id INT NOT NULL REFERENCES service(id) ON DELETE RESTRICT,
    queue_date DATE NOT NULL,
    last_number INT NOT NULL DEFAULT 0 check (last_number >= 0 ),
    PRIMARY KEY(service_id,queue_date)
    );


CREATE TABLE IF NOT EXISTS ticket (
    id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    service_id INT NOT NULL REFERENCES service(id) ON DELETE RESTRICT,
    national_id TEXT NOT NULL check (trim(national_id) <> ''),
    ticket_date DATE NOT NULL DEFAULT (NOW() AT TIME ZONE 'Asia/Damascus')::date,
    ticket_number INT NOT NULL check (ticket_number >= 1 ),
    status TEXT NOT NULL DEFAULT 'waiting' check (status IN ('waiting', 'called', 'served', 'no_show')),
    window_id INT REFERENCES service_window(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    called_at TIMESTAMPTZ,
    finished_at TIMESTAMPTZ,
    UNIQUE (service_id, ticket_date, ticket_number),
    CONSTRAINT chk_ticket_state_times CHECK (
        (status = 'waiting' AND window_id IS NULL AND called_at IS NULL AND finished_at IS NULL)
        OR
        (status = 'called' AND window_id IS NOT NULL AND called_at IS NOT NULL AND finished_at IS NULL)
        OR
        (status IN ('served', 'no_show') AND window_id IS NOT NULL AND called_at IS NOT NULL AND finished_at IS NOT NULL)
        OR
        (status = 'no_show' AND window_id IS NULL AND called_at IS NULL AND finished_at IS NOT NULL)
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_active_ticket_per_citizen_day
    ON ticket (service_id, national_id, ticket_date )
    WHERE status IN ('waiting', 'called');


CREATE INDEX IF NOT EXISTS idx_ticket_next_call
    ON ticket (service_id, ticket_date, ticket_number )
    WHERE status= 'waiting';


CREATE UNIQUE INDEX IF NOT EXISTS uq_active_window_per_employee
    ON service_window (employee_id)
    WHERE to_date IS NULL;

CREATE UNIQUE INDEX IF NOT EXISTS uq_called_ticket_per_window
    ON ticket (window_id)
    WHERE status = 'called';





CREATE TABLE IF NOT EXISTS app_user (
    id            INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    username      TEXT NOT NULL UNIQUE CHECK (trim(username) <> ''),
    password_hash TEXT NOT NULL,
    role          TEXT NOT NULL CHECK (role IN ('employee', 'admin')),
    employee_id   INT UNIQUE REFERENCES employee(id) ON DELETE RESTRICT,
    is_active     BOOLEAN NOT NULL DEFAULT TRUE,
    created_at    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_employee_role_link CHECK (
        (role = 'employee' AND employee_id IS NOT NULL)
        OR
        (role = 'admin')
    )
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_app_user_username_normalized
    ON app_user (lower(username));
