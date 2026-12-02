# Node.js and PostgreSQL endpoint variant (Task 5)

This service reimplements authenticated `GET /api/tasks` as `GET /variant/tasks` using Express and PostgreSQL. It validates an HS256 bearer token issued by the PHP auth API, enforces user ownership/admin scope, accepts the same status/page/limit filters, and uses a `pg.Pool` with parameterized `$1` placeholders. The token expires after 30 minutes. PHP sessions remain the main app's authentication method; the short-lived JWT is a bridge for this variant endpoint only.

Compose starts a separate PostgreSQL database using `schema.sql`. It is intentionally isolated from MySQL so it demonstrates the PostgreSQL port. To see task rows, copy the user and task rows you want to test into this variant database while preserving IDs and role IDs. Do not copy password hashes; the bearer token is minted only by the main PHP login.

Example request after signing in: copy `variant_token` from the JSON returned by `GET /api/auth/me`, then call `GET /variant/tasks?page=1&limit=10` with `Authorization: Bearer <token>`. Use `/variant/tasks?status=todo` to filter. This service is read-only by design.

Key porting differences: PostgreSQL uses `$n` positional placeholders, `NULLS LAST`, and `BIGINT`/`TIMESTAMPTZ`; the PHP version uses PDO placeholders and MySQL's `IS NULL` ordering. Express middleware separates bearer authentication from route handling, while `pg.Pool` reuses connections.
