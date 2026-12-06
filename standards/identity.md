# Identity and sign-in

## Public and protected apps

- **Protected app:** people must sign in to use it, or to use part of it (anything needing authentication or roles).
- **Public app:** nobody signs in. A public app never connects to a directory or identity provider.

## The rules for every protected app

- **Apps never check passwords themselves.** Sign-in is done by the organization's sign-in path (below); the app only
  reads the result.
- **Roles are checked on the server,** in PHP or in a stored procedure, never only in the browser. Restricted data is
  readable only through audited admin procedures.
- **Audit** every staff action that reads restricted data or changes something, under the person's name.
- **Students and families** signing in to a web app is decided per project, with the Org A student-safety rules
  applied (`org-a.md`).
- A person types every password. Scripts check that a secret is set and never print it.

The organization sections below set the provider, the roles and MFA.

## Org A

| Stage | Provider |
|---|---|
| Until the app is registered in Entra ID | Kanidm (OIDC), for the parts of the app that need sign-in or roles |
| After IT approves the Entra ID app registration | Entra ID (OIDC). Kanidm is removed from the app |

The trigger is IT approving the app registration, which is expected as the app leaves the MVP stage.

- **The provider is configuration, not code.** The app reads its provider details (address, client ID, role or group
  claim name) from config. Switching from Kanidm to Entra ID means new config and remapping groups, with no code changes.
  Entra ID sends roles differently from Kanidm (app roles or group IDs), which is why the role claim name is in config.
- **Roles:** three in every app: viewer, technician, admin. Each maps to a SQL login or a role check in a stored procedure.
- **MFA** is required for every staff member and enforced by the provider (Kanidm group policy: a passkey, or a password
  plus an authenticator code).

How it works with Kanidm (as built for the reference app):
- Web pages: oauth2-proxy in front of each admin site, checked by nginx `auth_request`. Pages never handle passwords.
- Desktop staff apps: OIDC sign-in in the app, sending a bearer token the API validates.
- Accounts: created from a staff list by script, with personal setup links. Kanidm caps reset links at 24 hours.

Devices (not people) enroll once with an enrollment key, then upload with a per-device token. Keys can be revoked per
ring or batch.

## Org B

Every protected Org B app **sits behind the portal**, and reads the portal's session. No Org B app has its own
login page, LDAP code or SAML code. Public apps don't sign anyone in and never touch the portal's session or the directory.
Kanidm is never used at Org B.

- Identify people by their stable ID from the session, never by name. Treat every session value as data to validate,
  and escape it before showing it.
- Roles are assigned per app and read through a stored procedure with a read-only login. Global admins always have full
  access. Restricted users (usertype `restricted_user`) have no access to any protected app; deny them on the server.
- Role checks happen on the server for every request.

**Details live with Org B, not here:** how the portal signs people in, the session fields, where role assignments are stored
and the current state of MFA are Org B's to document, in Org B's own systems. They are deliberately kept out of this
playbook.
