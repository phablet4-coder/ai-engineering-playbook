# Web servers, secrets and sign-in

Adds to the owner standards. Applies to every web app.

## nginx
- HTTPS only in production.
- Each service gets its own DNS name, so moving it later is a DNS change.
- Rate limits on every public endpoint. Request bodies are size-capped.
- Block sensitive file extensions (`.env`, `.git`, `.sql`, backups, keys). Blocked paths return 404, not 403.
- `robots.txt` disallows everything until launch.
- Every config change goes through `nginx -t` and an install step that rolls back on failure.
- Reload PHP-FPM after every deploy; opcache serves old code otherwise.

## Secrets
- Secret files live outside every web root, readable only by the app's service account.
- Never on a command line, in a log or in Git.
- Certificate thumbprints and signing settings come from environment variables, so a new certificate needs no code change.
- Private signing keys never go in a repo, on a server or to an AI tool.

## Sign-in
- If the owner has a sign-in service, the app uses it and never checks passwords itself.
- The provider is configuration, not code: address, client ID and role claim name come from config.
- Roles are checked on the server for every request, never only in the browser.
- Every staff action that reads restricted data or changes something is audited under the person's name.
- Identify people by a stable ID, not by name. Escape every session value before showing it.
- One CSRF code path for the whole app; the session starts before the CSRF check.

## Email sign-in (magic links, password resets)
- Links expire and work once.
- A confirmation step before the link signs anyone in (mail scanners click links).
- No tokens in URLs that leak through the Referer header.
- Same response whether or not the email exists.
- Rate limits at more than one layer (per IP, per email, global). Bot checks on public forms.
