import React, { useCallback, useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import { useForm } from 'react-hook-form';
import { Button, Select, Space, Table, Tag } from 'antd';
import 'antd/dist/reset.css';
import './style.css';
import './forms.css';
import './links.css';
import './feedback.css';
import './table.css';

async function api(path, options = {}) {
  const response = await fetch(`/api${path}`, {
    credentials: 'same-origin',
    ...options,
    headers: { 'Content-Type': 'application/json', ...(options.headers || {}) },
  });
  if (response.status === 204) return null;
  const payload = await response.json().catch(() => ({ error: 'Unexpected server response' }));
  if (response.status === 401) window.dispatchEvent(new Event('auth-expired'));
  if (!response.ok) throw new Error(payload.error || 'Request failed');
  return payload;
}

const STATUS_OPTIONS = [
  { value: 'todo', label: 'To do' },
  { value: 'in-progress', label: 'In progress' },
  { value: 'done', label: 'Done' },
];
const STATUS_LABELS = { todo: 'To do', 'in-progress': 'In progress', done: 'Done' };
const STATUS_TAG_COLORS = { todo: 'default', 'in-progress': 'processing', done: 'success' };
const PRIORITY_TAG_COLORS = { low: 'green', medium: 'gold', high: 'red' };

function RequiredMark() {
  return <span className="required-mark" aria-hidden="true">*</span>;
}

function FieldError({ id, children }) {
  return children ? <span id={id} className="field-error" role="alert">{children}</span> : null;
}

function FieldLabel({ htmlFor, label, required = false, children, error }) {
  return (
    <label className={`field-label${error ? ' has-error' : ''}`} htmlFor={htmlFor}>
      <span className="field-caption">{label}{required && <RequiredMark />}</span>
      {children}
      <FieldError id={`${htmlFor}-error`}>{error}</FieldError>
    </label>
  );
}

function AuthScreen({ onAuthenticated }) {
  const [mode, setMode] = useState('login');
  const [error, setError] = useState('');
  const [submitting, setSubmitting] = useState(false);
  const { register, handleSubmit, clearErrors, reset, formState: { errors } } = useForm({ mode: 'onBlur' });

  async function submit(values) {
    setSubmitting(true);
    setError('');
    try {
      const result = await api(`/auth/${mode === 'login' ? 'login' : 'register'}`, {
        method: 'POST', body: JSON.stringify(values),
      });
      onAuthenticated(result);
    } catch (requestError) {
      setError(requestError.message);
    } finally {
      setSubmitting(false);
    }
  }

  function switchMode(nextMode) {
    clearErrors();
    reset({ name: '', email: '', password: '' });
    setMode(nextMode);
    setError('');
  }

  return (
    <main className="auth-shell">
      <section className="auth-card" aria-labelledby="auth-title">
        <div className="brand-mark">G</div>
        <p className="eyebrow">GOQI · TASK MANAGER</p>
        <h1 id="auth-title">{mode === 'login' ? 'Welcome back' : 'Create your account'}</h1>
        <p className="muted">Keep your work clear, focused, and moving.</p>
        {error && <div className="alert" role="alert">{error}</div>}
        <form onSubmit={handleSubmit(submit)} className="stack" noValidate>
          {mode === 'register' && (
            <FieldLabel htmlFor="auth-name" label="Your name" required error={errors.name?.message}>
            <input id="auth-name" autoComplete="name" maxLength={100} aria-required="true" aria-invalid={!!errors.name}
                aria-describedby={errors.name ? 'auth-name-error' : undefined}
                {...register('name', { required: 'Enter your name.', maxLength: { value: 100, message: 'Name must be 100 characters or fewer.' } })} />
            </FieldLabel>
          )}
          <FieldLabel htmlFor="auth-email" label="Email" required error={errors.email?.message}>
            <input id="auth-email" type="email" autoComplete="email" maxLength={254} aria-required="true" aria-invalid={!!errors.email}
              aria-describedby={errors.email ? 'auth-email-error' : undefined}
              {...register('email', { required: 'Enter your email address.', pattern: { value: /^[^\s@]+@[^\s@]+\.[^\s@]+$/, message: 'Enter a valid email address.' } })} />
          </FieldLabel>
          <FieldLabel htmlFor="auth-password" label="Password" required error={errors.password?.message}>
            <input id="auth-password" type="password" autoComplete={mode === 'login' ? 'current-password' : 'new-password'} aria-required="true"
              aria-invalid={!!errors.password} aria-describedby={errors.password ? 'auth-password-error' : 'password-hint'}
              {...register('password', mode === 'register'
                ? { required: 'Enter a password.', minLength: { value: 10, message: 'Use at least 10 characters.' }, maxLength: { value: 200, message: 'Password must be 200 characters or fewer.' } }
                : { required: 'Enter your password.' })} />
            {!errors.password && mode === 'register' && <small id="password-hint">Use at least 10 characters.</small>}
          </FieldLabel>
          <button disabled={submitting}>{submitting ? 'Please wait…' : mode === 'login' ? 'Sign in' : 'Create account'}</button>
        </form>
        <p className="switch">
          {mode === 'login' ? 'New to GoQI?' : 'Already have an account?'}{' '}
          <button className="text-button" type="button" onClick={() => switchMode(mode === 'login' ? 'register' : 'login')}>
            {mode === 'login' ? 'Create account' : 'Sign in'}
          </button>
        </p>
      </section>
    </main>
  );
}

function ConfirmDialog({ title, message, error, confirmLabel, busy, onCancel, onConfirm }) {
  const cancelButton = useRef(null);
  useEffect(() => {
    cancelButton.current?.focus();
    function onKeyDown(event) { if (event.key === 'Escape' && !busy) onCancel(); }
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  }, [busy, onCancel]);

  return (
    <div className="confirm-backdrop" onMouseDown={event => { if (event.target === event.currentTarget && !busy) onCancel(); }}>
      <section className="confirm-card" role="alertdialog" aria-modal="true" aria-labelledby="confirm-title" aria-describedby="confirm-message">
        <div className="confirm-icon" aria-hidden="true">?</div>
        <h2 id="confirm-title">{title}</h2>
        <p id="confirm-message">{message}</p>
        <div className="confirm-actions">
          <button ref={cancelButton} type="button" className="secondary" onClick={onCancel} disabled={busy}>Cancel</button>
          <button type="button" className="confirm-danger" onClick={onConfirm} disabled={busy}>{busy ? 'Please wait…' : confirmLabel}</button>
        </div>
        {error && <p className="confirm-error" role="alert">{error}</p>}
      </section>
    </div>
  );
}

function TaskDialog({ task, saving, csrf, error, onClose, onSave }) {
  const [aiBusy, setAiBusy] = useState(false);
  const [aiError, setAiError] = useState('');
  const [suggestion, setSuggestion] = useState('');
  const { register, handleSubmit, setValue, watch, reset, formState: { errors } } = useForm({
    mode: 'onBlur', defaultValues: {
      title: '', description: '', status: 'todo', priority: 'medium', due_date: '',
    },
  });

  useEffect(() => {
    reset(task ? {
      title: task.title, description: task.description || '', status: task.status || 'todo',
      priority: task.priority || 'medium', due_date: task.due_date || '',
    } : { title: '', description: '', status: 'todo', priority: 'medium', due_date: '' });
    setSuggestion('');
    setAiError('');
  }, [task, reset]);

  async function requestSuggestion() {
    setAiBusy(true);
    setAiError('');
    setSuggestion('');
    try {
      const result = await api('/ai/suggest-priority', {
        method: 'POST', body: JSON.stringify({ title: watch('title'), description: watch('description') || '' }),
        headers: { 'X-CSRF-Token': csrf },
      });
      setSuggestion(result.priority);
    } catch (requestError) {
      setAiError(requestError.message);
    } finally {
      setAiBusy(false);
    }
  }

  return (
    <div className="modal-backdrop" onMouseDown={event => { if (event.target === event.currentTarget && !saving && !aiBusy) onClose(); }}>
      <section className="modal" role="dialog" aria-modal="true" aria-labelledby="task-dialog-title">
        <div className="modal-head">
          <div><p className="eyebrow">TASK DETAILS</p><h2 id="task-dialog-title">{task ? 'Edit task' : 'Create a task'}</h2></div>
          <button className="icon-button" type="button" aria-label="Close task form" onClick={onClose} disabled={saving || aiBusy}>×</button>
        </div>
        {error && <div className="alert" role="alert">{error}</div>}
        <form onSubmit={handleSubmit(onSave)} className="stack" noValidate>
          <FieldLabel htmlFor="task-title" label="Title" required error={errors.title?.message}>
            <input id="task-title" autoFocus maxLength={160} placeholder="What needs to get done?" aria-required="true" aria-invalid={!!errors.title}
              aria-describedby={errors.title ? 'task-title-error' : undefined}
              {...register('title', { required: 'Enter a task title.', maxLength: { value: 160, message: 'Title must be 160 characters or fewer.' } })} />
          </FieldLabel>
          <FieldLabel htmlFor="task-description" label="Description" error={errors.description?.message}>
            <textarea id="task-description" rows={4} maxLength={10000} placeholder="Add a few useful details…" aria-invalid={!!errors.description}
              aria-describedby={errors.description ? 'task-description-error' : undefined}
              {...register('description', { maxLength: { value: 10000, message: 'Description must be 10,000 characters or fewer.' } })} />
          </FieldLabel>
          <div className="form-row">
            <FieldLabel htmlFor="task-status" label="Status" required error={errors.status?.message}>
              <select id="task-status" aria-required="true" aria-invalid={!!errors.status} aria-describedby={errors.status ? 'task-status-error' : undefined} {...register('status', { required: 'Choose a status.' })}>
                <option value="todo">To do</option><option value="in-progress">In progress</option><option value="done">Done</option>
              </select>
            </FieldLabel>
            <FieldLabel htmlFor="task-priority" label="Priority" required error={errors.priority?.message}>
              <select id="task-priority" aria-required="true" aria-invalid={!!errors.priority} aria-describedby={errors.priority ? 'task-priority-error' : undefined} {...register('priority', { required: 'Choose a priority.' })}>
                <option value="low">Low</option><option value="medium">Medium</option><option value="high">High</option>
              </select>
            </FieldLabel>
          </div>
          <div className="ai-suggestion-row">
            <button className="ai-suggest-button" type="button" onClick={requestSuggestion} disabled={aiBusy || !watch('title')?.trim()}>
              {aiBusy ? 'Asking Gemini…' : '✦ Suggest priority'}
            </button>
            {suggestion && <div className="ai-suggestion-result" role="status">
              <span>Suggested: <b className={`priority ${suggestion}`}>{suggestion}</b></span>
              <button type="button" className="text-button" onClick={() => { setValue('priority', suggestion, { shouldDirty: true, shouldValidate: true }); setSuggestion(''); }}>Use suggestion</button>
            </div>}
          </div>
          {aiError && <p className="field-error" role="alert">{aiError}</p>}
          <FieldLabel htmlFor="task-due-date" label="Due date">
            <input id="task-due-date" type="date" {...register('due_date')} />
          </FieldLabel>
          <div className="modal-actions">
            <button className="secondary" type="button" onClick={onClose} disabled={saving || aiBusy}>Cancel</button>
            <button disabled={saving}>{saving ? 'Saving…' : 'Save task'}</button>
          </div>
        </form>
      </section>
    </div>
  );
}

function TaskManager({ user, csrf, onLogout }) {
  const [tasks, setTasks] = useState([]);
  const [filter, setFilter] = useState('');
  const [page, setPage] = useState(1);
  const [total, setTotal] = useState(0);
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');
  const [taskDialog, setTaskDialog] = useState(undefined);
  const [confirm, setConfirm] = useState(null);
  const [confirmBusy, setConfirmBusy] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);

  const loadTasks = useCallback(async () => {
    setLoading(true);
    setError('');
    try {
      const query = new URLSearchParams({ page: String(page), limit: '10' });
      if (filter) query.set('status', filter);
      const result = await api(`/tasks?${query}`);
      const lastPage = Math.max(1, Math.ceil(result.total / 10));
      if (page > lastPage) {
        setPage(lastPage);
        return;
      }
      setTasks(result.tasks);
      setTotal(result.total);
    } catch (requestError) { setError(requestError.message); }
    finally { setLoading(false); }
  }, [page, filter]);

  useEffect(() => { loadTasks(); }, [loadTasks]);

  async function saveTask(values) {
    setSaving(true);
    setError('');
    const payload = { ...values, due_date: values.due_date || null };
    try {
      await api(taskDialog ? `/tasks/${taskDialog.id}` : '/tasks', {
        method: taskDialog ? 'PUT' : 'POST', body: JSON.stringify(payload),
        headers: { 'X-CSRF-Token': csrf },
      });
      setTaskDialog(undefined);
      await loadTasks();
    } catch (requestError) { setError(requestError.message); }
    finally { setSaving(false); }
  }

  async function updateStatus(task, status) {
    setError('');
    setSaving(true);
    try {
      await api(`/tasks/${task.id}`, {
        method: 'PUT', body: JSON.stringify({ ...task, status, due_date: task.due_date || null }),
        headers: { 'X-CSRF-Token': csrf },
      });
      await loadTasks();
    } catch (requestError) { setError(requestError.message); }
    finally { setSaving(false); }
  }

  const columns = [
    { title: 'Task', dataIndex: 'title', key: 'title', width: 190, ellipsis: true, render: (title) => <strong className="table-task-title">{title}</strong> },
    { title: 'Description', dataIndex: 'description', key: 'description', ellipsis: true, render: value => value || <span className="table-muted">No description</span> },
    { title: 'Status', dataIndex: 'status', key: 'status', width: 135, render: value => { const safeValue = value || 'todo'; return <Tag color={STATUS_TAG_COLORS[safeValue]}>{STATUS_LABELS[safeValue]}</Tag>; } },
    { title: 'Priority', dataIndex: 'priority', key: 'priority', width: 110, render: value => { const safeValue = value || 'medium'; return <Tag color={PRIORITY_TAG_COLORS[safeValue]}>{safeValue[0].toUpperCase() + safeValue.slice(1)}</Tag>; } },
    { title: 'Due date', dataIndex: 'due_date', key: 'due_date', width: 130, render: value => value ? new Date(`${value}T00:00:00`).toLocaleDateString() : <span className="table-muted">No due date</span> },
    ...(user.role === 'admin' ? [{ title: 'Owner', dataIndex: 'owner_name', key: 'owner_name', width: 135, ellipsis: true, render: value => value || '—' }] : []),
    { title: 'Actions', key: 'actions', width: 260, fixed: 'right', render: (_, task) => <Space size={4} wrap={false}>
      <Select aria-label={`Change status for ${task.title}`} size="small" style={{ width: 118 }} value={task.status || 'todo'} options={STATUS_OPTIONS} allowClear={false} disabled={saving} onChange={value => updateStatus(task, value)} />
      <Button type="link" size="small" onClick={() => setTaskDialog(task)}>Edit</Button>
      <Button type="link" size="small" danger onClick={() => setConfirm({ type: 'delete', task })}>Delete</Button>
    </Space> },
  ];

  async function confirmAction() {
    if (!confirm) return;
    setConfirmBusy(true);
    try {
      if (confirm.type === 'logout') await api('/auth/logout', { method: 'POST', headers: { 'X-CSRF-Token': csrf } });
      else await api(`/tasks/${confirm.task.id}`, { method: 'DELETE', headers: { 'X-CSRF-Token': csrf } });
      const type = confirm.type;
      setConfirm(null);
      setMenuOpen(false);
      if (type === 'logout') onLogout();
      else await loadTasks();
    } catch (requestError) {
      setError(requestError.message);
      setConfirm(current => current ? { ...current, error: requestError.message } : current);
      if (requestError.message === 'Authentication required') onLogout();
    } finally { setConfirmBusy(false); }
  }

  return (
    <main className="app-shell">
      <header className="topbar">
        <div className="brand"><span className="brand-mark small">G</span><span>goQI <b>Tasks</b></span></div>
        <div className="account-menu" onBlur={event => { if (!event.currentTarget.contains(event.relatedTarget)) setMenuOpen(false); }}>
          <button className="account-trigger" type="button" aria-haspopup="menu" aria-expanded={menuOpen} onClick={() => setMenuOpen(value => !value)}>
            <span className="avatar">{user.name?.[0]?.toUpperCase()}</span>
            <span className="account-name"><strong>{user.name}</strong><small>{user.role}</small></span>
            <span className={`account-chevron${menuOpen ? ' open' : ''}`} aria-hidden="true">⌄</span>
          </button>
          {menuOpen && <div className="account-dropdown" role="menu">
            <div className="account-dropdown-user"><strong>{user.name}</strong><small>{user.email}</small></div>
            <button type="button" role="menuitem" className="logout-item" onClick={() => { setMenuOpen(false); setConfirm({ type: 'logout' }); }}>Sign out</button>
          </div>}
        </div>
      </header>

      <section className="content">
        <div className="heading"><div><p className="eyebrow">YOUR WORKSPACE</p><h1>Tasks</h1><p className="muted">A little progress each day adds up.</p></div><Button type="primary" onClick={() => setTaskDialog(null)}>＋ New task</Button></div>
        {error && <div className="alert" role="alert">{error}<button className="dismiss" type="button" onClick={() => setError('')} aria-label="Dismiss error">×</button></div>}
        <div className="toolbar"><div className="tabs">{[['','All tasks'],['todo','To do'],['in-progress','In progress'],['done','Done']].map(([value,label]) => <button type="button" key={value} className={filter === value ? 'active' : ''} onClick={() => { setFilter(value); setPage(1); }}>{label}</button>)}</div><span className="count">{total} {total === 1 ? 'task' : 'tasks'}</span></div>
        <Table className="task-data-table" rowKey="id" columns={columns} dataSource={tasks} loading={loading || saving} scroll={{ x: 'max-content' }}
          pagination={{ current: page, pageSize: 10, total, showSizeChanger: false, showTotal: count => `${count} ${count === 1 ? 'task' : 'tasks'}` }}
          onChange={pagination => { if (pagination.current && pagination.current !== page) setPage(pagination.current); }}
          locale={{ emptyText: <div className="table-empty"><div className="empty-icon">✓</div><h2>{filter ? 'Nothing in this view' : 'Your list is clear'}</h2><p>{filter ? 'Try another status filter.' : 'Create a task to get your next win underway.'}</p>{!filter && <Button type="primary" onClick={() => setTaskDialog(null)}>Create a task</Button>}</div> }} />
      </section>

      {taskDialog !== undefined && <TaskDialog task={taskDialog} saving={saving} csrf={csrf} error={error} onClose={() => setTaskDialog(undefined)} onSave={saveTask} />}
      {confirm && <ConfirmDialog title={confirm.type === 'logout' ? 'Sign out?' : 'Delete this task?'} message={confirm.type === 'logout' ? 'Are you sure you want to log out of your account?' : `Are you sure you want to delete “${confirm.task.title}”? This action cannot be undone.`} error={confirm.error} confirmLabel={confirm.type === 'logout' ? 'Yes, sign out' : 'Yes, delete'} busy={confirmBusy} onCancel={() => setConfirm(null)} onConfirm={confirmAction} />}
    </main>
  );
}

function App() {
  const [user, setUser] = useState(null);
  const [csrf, setCsrf] = useState('');
  const [checking, setChecking] = useState(true);
  const [sessionError, setSessionError] = useState('');

  useEffect(() => {
    const expire = () => { setUser(null); setCsrf(''); };
    window.addEventListener('auth-expired', expire);
    api('/auth/me').then(result => { setUser(result.user); setCsrf(result.csrf || ''); })
      .catch(error => setSessionError(error.message)).finally(() => setChecking(false));
    return () => window.removeEventListener('auth-expired', expire);
  }, []);

  if (checking) return <main className="center"><div className="spinner"/><p>Checking your session…</p></main>;
  if (!user) return <><AuthScreen onAuthenticated={result => { setUser(result.user); setCsrf(result.csrf); setSessionError(''); }} />{sessionError && <div className="session-error" role="alert">{sessionError}</div>}</>;
  return <TaskManager user={user} csrf={csrf} onLogout={() => { setUser(null); setCsrf(''); }} />;
}

createRoot(document.getElementById('root')).render(<App />);
