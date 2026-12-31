# Queue App

NestJS API for an electronic citizen queue, backed by Prisma raw SQL and PostgreSQL functions.

## Setup

1. Create `queue_app_db`.
2. Copy `.env.example` to `.env` and configure `DATABASE_URL` and `JWT_ACCESS_SECRET`.
3. Apply the SQL scripts:

```sh
psql -d queue_app_db -v ON_ERROR_STOP=1 -f database/01_schema.sql
psql -d queue_app_db -v ON_ERROR_STOP=1 -f database/02_triggers.sql
psql -d queue_app_db -v ON_ERROR_STOP=1 -f database/03_functions.sql
psql -d queue_app_db -v ON_ERROR_STOP=1 -f database/04_seed.sql
```

4. Install and run:

```sh
npm install
npm run prisma:generate
npm run start:dev
```

The seed password for `admin`, `ahmd`, `omar`, and `zaid` is `Employee@123456`. Change it outside seed data before production use.

## API

- `POST /queue/tickets` — public; body `{ "serviceId": 1, "nationalId": "..." }`.
- `POST /auth/login` — public; body `{ "username": "ahmd", "password": "Employee@123456" }`.
- `POST /queue/windows/:windowId/call-next` — employee JWT.
- `POST /queue/tickets/:ticketId/complete` — employee JWT; body `{ "windowId": 1 }`.
- `POST /queue/tickets/:ticketId/no-show` — employee JWT; body `{ "windowId": 1 }`.
- `POST /queue/close-day` — admin JWT; optional `{ "date": "2026-12-30" }`.

All queue operations are implemented as PostgreSQL functions. NestJS performs validation and authentication, but PostgreSQL owns numbering, duplicate-ticket rules, queue locking, state transitions, and five-minute no-show enforcement.
