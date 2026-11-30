# Authentication and access control (Task 2)

The PHP API uses server-side sessions. The cookie is HttpOnly and SameSite=Lax; it is marked Secure when served over HTTPS. The API refreshes an idle timestamp on requests and expires the session after 30 minutes. Login regenerates the session ID. Passwords are stored with PHP's `password_hash()` and checked with `password_verify()`.

State-changing API requests require a per-session CSRF token in `X-CSRF-Token`. The token is returned by login, registration, and `/api/auth/me`; it is never placed in local storage. The frontend sends it with task changes and logout. On an expired session, an API 401 clears the client user state and returns the interface to sign-in.

Authorization is enforced by the API, not just the interface. A regular user is scoped to their own `user_id` for list, read, update, and delete. An admin can list and manage all tasks, and can list users. A user attempting another owner's task receives 403; a missing task receives 404. New registrations always receive the `user` role. Promote an account to `admin` out of band using the command in the README; public registration cannot grant privileges.

For the interview walkthrough, trace `$_SESSION['user']` from login into the task ownership guard, then show how the CSRF check runs before every mutation. Production follow-up work could add login throttling, password reset, and admin audit records.
