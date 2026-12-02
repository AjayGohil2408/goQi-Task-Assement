# GoQI Task Manager

For a first-time local Compose setup, copy `.env.example` to `.env`, start Docker Desktop, and run `powershell -ExecutionPolicy Bypass -File .\configure-local-secrets.ps1`. It generates and saves random MySQL, PostgreSQL, and JWT secrets before the database volumes are created; it refuses to overwrite credentials when an existing database volume is detected.

Task 5 also adds a standalone Node.js/PostgreSQL read-only variant at `/variant/tasks`. Set `PG_VARIANT_PASSWORD` and a distinct long random `VARIANT_JWT_SECRET` in `.env` before starting Compose. The PHP authentication API issues a 30-minute signed token for this endpoint; the regular task app continues using its session cookie.

For Task 7, optionally add a Gemini API key to `GEMINI_API_KEY` in `.env`. The AI priority helper sends the title and description to Gemini only after the signed-in user clicks **Suggest priority**. The response is parsed and checked against `low`, `medium`, and `high`; the app asks before copying the suggestion into a new task. The key stays in the PHP service environment.

Full-stack task manager built for the GoQI interview assessment. Tasks 1-5 and 7 are implemented. Task 6 is a deployment plan only; no cloud deployment has been performed. Local credentials belong in `.env` and are not committed.

## Run with Docker

Requires Docker Desktop with Compose. From this folder:

1. Copy `.env.example` to `.env` and set unique, strong database passwords.
2. Run `docker compose up --build`.
3. Open <http://localhost:8080>. MySQL initializes from `backend/schema.sql` on the first database start.
4. Register an account. Admin accounts are promoted explicitly through the database; see `AUTHORIZATION.md` for the promotion SQL.

Run the available integration checks with `powershell -ExecutionPolicy Bypass -File .\verify-assessment.ps1`. The script creates unique temporary users and tasks, then removes them.

For Gemini, create a key in Google AI Studio and run `powershell -ExecutionPolicy Bypass -File .\configure-gemini-key.ps1`. The key is saved only in local `.env`; run `docker compose up -d --force-recreate api` to load it.

For a clean database reinitialization, stop Compose and remove its `db_data` volume.

## Local development without Docker

- Create a MySQL database and import `backend/schema.sql`.
- Set environment variables from `.env.example` in the PHP server environment. Point `DB_HOST` and credentials at your MySQL instance.
- Serve `backend/public` with PHP 8.2+ and PDO MySQL enabled (for example `php -S localhost:8000 -t backend/public backend/router.php`).
- In `frontend`, run `npm install`, then `npm run dev`. Vite proxies `/api` to `http://localhost:8000`; set `VITE_API_TARGET` to override.

## API and security

All routes use JSON under `/api`. Register/login establish an HttpOnly, SameSite session cookie; the API returns a CSRF token which mutating requests must send as `X-CSRF-Token`. Sessions expire after 30 minutes idle and refresh the account role from MySQL on each request so role changes apply to active sessions. Passwords use `password_hash`/`password_verify`; SQL uses PDO prepared statements. Users can access only their own tasks; admins can access all tasks. The API lets admins list users and assign tasks to an existing user; the React table displays task owners but does not currently include an owner selector. The first account is a regular user; promote admins explicitly through the database. This avoids public self-assigned admin privileges.

Routes: `GET /api/auth/me`, `POST /api/auth/register`, `POST /api/auth/login`, `POST /api/auth/logout`, `GET /api/tasks?status=todo&page=1&limit=10`, `POST /api/tasks`, `GET|PUT|DELETE /api/tasks/{id}`, authenticated `POST /api/ai/suggest-priority`, and admin-only `GET /api/users`.

## Schema and query notes (Task 3)

`backend/schema.sql` defines normalized `roles`, `users`, and `tasks`, with foreign keys, unique email, ENUM status/priority domains, and indexes for `(user_id,status,due_date,id)` and `(status,due_date,id)`. They support owner/status filtering and admin status filtering; the users primary key supports owner joins. Pagination bounds LIMIT/OFFSET and uses stable ordering. The `due_date IS NULL` ordering expression puts dated tasks first and may still require a filesort, so validate query plans with realistic data using `EXPLAIN ANALYZE` (MySQL 8); a tiny fresh database may favor a table scan.

Representative queries used by the API (filter clauses and integer-bounded pagination values vary by request):

```sql
SELECT t.id,t.title,t.description,t.status,t.priority,t.due_date,t.user_id,
       t.created_at,t.updated_at,u.name AS owner_name
FROM tasks t JOIN users u ON u.id=t.user_id
WHERE t.user_id=? AND t.status=?
ORDER BY t.due_date IS NULL,t.due_date,t.id LIMIT 10 OFFSET 0;

SELECT t.id,t.title,t.description,t.status,t.priority,t.due_date,t.user_id,
       t.created_at,t.updated_at,u.name AS owner_name
FROM tasks t JOIN users u ON u.id=t.user_id
WHERE t.status=? ORDER BY t.due_date IS NULL,t.due_date,t.id LIMIT ? OFFSET ?;

SELECT t.id,t.title,t.description,t.status,t.priority,t.due_date,t.user_id,
       t.created_at,t.updated_at,u.name AS owner_name
FROM tasks t JOIN users u ON u.id=t.user_id WHERE t.id=?;
```

## Assessment coverage

- **Task 1:** create/list/update/delete, status filtering and pagination, React Hook Form validation, Ant Design task table with labeled status/priority tags, loading/error UI, and a confirmed account-menu sign-out.
- **Task 2:** registration/login/logout, expiring sessions, CSRF protection, protected frontend, admin/user authorization.
- **Task 3:** DDL, constraints, indexes, representative queries and EXPLAIN rationale above.
- **Task 4:** PHP, MySQL, and frontend Docker services with Compose and environment configuration.
- **Task 5:** implemented authenticated task listing with Express/PostgreSQL at `/variant/tasks`; see `node-variant/README.md`.
- **Task 6 (deployment not executed):** AWS deployment architecture and release steps are in `cloud/README.md`. Cloud account access and provisioning approval are needed before resources can be created.
- **Task 7:** implemented a user-triggered Gemini priority suggestion at `POST /api/ai/suggest-priority`. The prompt treats task text as untrusted input, the structured JSON schema restricts priority values, server validation checks the response, and the UI requires the user to apply it to the task form. Only the task title and description are sent after the user requests a suggestion; see `AI_FEATURE.md` for the prompt and parsing details.

Time spent: record actual time before submission. Review the code and be ready to explain session/CSRF and ownership checks, schema indexes, and tradeoffs during the interview.
