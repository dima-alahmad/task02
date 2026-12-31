BEGIN;

INSERT INTO service (code, name, is_active)
VALUES
    ('REG',  'Civil Record Extract', TRUE),
    ('CERT', 'Document Attestation', TRUE),
    ('PASS', 'Passports', TRUE)
ON CONFLICT (code) DO NOTHING;

INSERT INTO employee (name, is_active, hire_date, end_date)
SELECT v.name, v.is_active, v.hire_date::date, v.end_date::date
FROM (
    VALUES
        ('ahmd', TRUE, '2018-01-10', NULL),
        ('omar', TRUE, '2019-03-15', NULL),
        ('zaid', TRUE, '2020-06-01', NULL),
        ('amal', TRUE, '2022-02-20', NULL),
        ('jana', TRUE, '2024-09-01', NULL),
        ('lara', TRUE, '2024-09-01', NULL)
) AS v(name, is_active, hire_date, end_date)
WHERE NOT EXISTS (
    SELECT 1 FROM employee e WHERE e.name = v.name
);

INSERT INTO service_window (service_id, employee_id, from_date, to_date)
SELECT s.id, e.id, (NOW() AT TIME ZONE 'Asia/Damascus')::date, NULL
FROM service s
JOIN employee e ON (
    (s.code = 'REG'  AND e.name = 'ahmd') OR
    (s.code = 'CERT' AND e.name = 'zaid') OR
    (s.code = 'PASS' AND e.name = 'omar')
)
WHERE NOT EXISTS (
    SELECT 1
    FROM service_window sw
    WHERE sw.employee_id = e.id
      AND sw.to_date IS NULL
);

INSERT INTO app_user (username, password_hash, role, employee_id, is_active)
SELECT v.username, v.password_hash, v.role, e.id, TRUE
FROM (
    VALUES
        ('admin', 'scrypt$M5lxJguCfD01FFMGoQlLPw$BIFlXJfqXM76R3o44X3r-0ShxU-jxfpD4CzdYeku1vLsxqQm_PxsoCOxsWwhdPzOgQW-F1-qAWBGwyPu0MlvHQ', 'admin', NULL::TEXT),
        ('ahmd', 'scrypt$M5lxJguCfD01FFMGoQlLPw$BIFlXJfqXM76R3o44X3r-0ShxU-jxfpD4CzdYeku1vLsxqQm_PxsoCOxsWwhdPzOgQW-F1-qAWBGwyPu0MlvHQ', 'employee', 'ahmd'),
        ('omar', 'scrypt$M5lxJguCfD01FFMGoQlLPw$BIFlXJfqXM76R3o44X3r-0ShxU-jxfpD4CzdYeku1vLsxqQm_PxsoCOxsWwhdPzOgQW-F1-qAWBGwyPu0MlvHQ', 'employee', 'omar'),
        ('zaid', 'scrypt$M5lxJguCfD01FFMGoQlLPw$BIFlXJfqXM76R3o44X3r-0ShxU-jxfpD4CzdYeku1vLsxqQm_PxsoCOxsWwhdPzOgQW-F1-qAWBGwyPu0MlvHQ', 'employee', 'zaid')
) AS v(username, password_hash, role, employee_name)
LEFT JOIN employee e ON e.name = v.employee_name
WHERE NOT EXISTS (
    SELECT 1 FROM app_user u WHERE lower(u.username) = lower(v.username)
);

INSERT INTO ticket (
    service_id, national_id, ticket_date, ticket_number, status, window_id, called_at, finished_at
)
SELECT
    s.id,
    '01000000001',
    ((NOW() AT TIME ZONE 'Asia/Damascus')::date - INTERVAL '1 day')::date,
    1,
    'waiting',
    NULL,
    NULL,
    NULL
FROM service s
WHERE s.code = 'REG'
ON CONFLICT (service_id, ticket_date, ticket_number) DO NOTHING;

COMMIT;