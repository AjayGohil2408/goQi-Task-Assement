import express from 'express';
import pg from 'pg';
import crypto from 'node:crypto';

const { Pool } = pg;
const app = express();
const pool = new Pool({
  host: process.env.PGHOST || 'postgres-variant',
  port: Number(process.env.PGPORT || 5432),
  database: process.env.PGDATABASE || 'task_manager_variant',
  user: process.env.PGUSER || 'variant_app',
  password: process.env.PGPASSWORD,
  max: 10,
  idleTimeoutMillis: 30000,
  connectionTimeoutMillis: 5000,
});
const secret = process.env.VARIANT_JWT_SECRET;
app.disable('x-powered-by');
app.use(express.json({ limit: '16kb' }));

function unauthorized(res) { return res.status(401).json({ error: 'Bearer token required' }); }
function authenticate(req, res, next) {
  if (!secret) return res.status(503).json({ error: 'Variant authentication is not configured' });
  const [scheme, token] = (req.get('authorization') || '').split(' ');
  if (scheme !== 'Bearer' || !token) return unauthorized(res);
  const parts = token.split('.');
  if (parts.length !== 3) return unauthorized(res);
  const input = Buffer.from(parts[2]);
  const expected = Buffer.from(crypto.createHmac('sha256', secret).update(`${parts[0]}.${parts[1]}`).digest('base64url'));
  if (input.length !== expected.length || !crypto.timingSafeEqual(input, expected)) return unauthorized(res);
  try {
    const header = JSON.parse(Buffer.from(parts[0], 'base64url').toString());
    const claims = JSON.parse(Buffer.from(parts[1], 'base64url').toString());
    if (header.alg !== 'HS256' || !Number.isInteger(claims.sub) || !['user', 'admin'].includes(claims.role) || !Number.isInteger(claims.exp) || claims.exp <= Math.floor(Date.now() / 1000)) return unauthorized(res);
    req.auth = { id: claims.sub, role: claims.role };
    return next();
  } catch { return unauthorized(res); }
}

app.get('/health', (_req, res) => res.json({ ok: true }));
app.get('/tasks', authenticate, async (req, res) => {
  const allowed = new Set(['todo', 'in-progress', 'done']);
  const status = req.query.status;
  if (status && !allowed.has(status)) return res.status(422).json({ error: 'Invalid status filter' });
  const page = Math.max(1, Number.parseInt(req.query.page || '1', 10) || 1);
  const limit = Math.min(50, Math.max(1, Number.parseInt(req.query.limit || '10', 10) || 10));
  const offset = (page - 1) * limit;
  const where = [];
  const params = [];
  if (req.auth.role !== 'admin') { params.push(req.auth.id); where.push(`t.user_id = $${params.length}`); }
  if (status) { params.push(status); where.push(`t.status = $${params.length}`); }
  const clause = where.length ? `WHERE ${where.join(' AND ')}` : '';
  try {
    const count = await pool.query(`SELECT COUNT(*)::int AS total FROM tasks t ${clause}`, params);
    const listParams = [...params, limit, offset];
    const tasks = await pool.query(
      `SELECT t.id,t.title,t.description,t.status,t.priority,t.due_date,t.user_id,t.created_at,t.updated_at,u.name AS owner_name
       FROM tasks t JOIN users u ON u.id=t.user_id ${clause}
       ORDER BY t.due_date NULLS LAST,t.id LIMIT $${params.length + 1} OFFSET $${params.length + 2}`,
      listParams,
    );
    return res.json({ tasks: tasks.rows, page, limit, total: count.rows[0].total });
  } catch (error) {
    req.log?.error(error);
    return res.status(500).json({ error: 'Could not load tasks from PostgreSQL' });
  }
});

app.listen(Number(process.env.PORT || 3000), '0.0.0.0');
