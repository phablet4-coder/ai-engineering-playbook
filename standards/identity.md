# Identity and sign-in

## Public and protected apps

- **Protected app:** people must sign in to use it, or to use a part of it (all parts that need authentication or roles).
- **Public app:** nobody signs in. A public app never connects to a directory or identity provider.

## The rules for every protected app

- **Apps never check passwords themselves.** The sign-in path of the organization (below) does the sign-in. The app only
  reads the result.
- **Check roles on the server,** in PHP or in a stored procedure. Never check them only in the browser. Only audited admin
  procedures can read restricted data.
- **Audit** each staff action that reads restricted data or changes something. Record it under the name of the person.
- **Students and families:** each project decides if students and families sign in to a web app, and applies the Org A
  student-safety rules (`org-a.md`).
- A person types each password. Scripts make sure that a secret has a value, and they never print it.

The organization sections below give the provider, the roles and MFA.

## Org A

| Stage | Provider |
|---|---|
| Until the app has a registration in Entra ID | Kanidm (OIDC), for the parts of the app that need sign-in or roles |
| After IT approves the Entra ID app registration | Entra ID (OIDC). The app no longer uses Kanidm |

The trigger is the approval of the app registration by IT. This approval is expected when the app leaves the MVP stage.

- **The provider is configuration, not code.** The app reads its provider details (address, client ID, role or group
  claim name) from config. A change from Kanidm to Entra ID needs new config and a new group mapping. It needs no code
  changes. Entra ID sends roles in a different way from Kanidm (app roles or group IDs). That is why the role claim
  name is in config.
- **Roles:** each app has three roles: viewer, technician, admin. Each role maps to a SQL login or to a role check in a
  stored procedure.
- **MFA** is required for each staff member. The provider enforces it (Kanidm group policy: a passkey, or a password plus
  an authenticator code).

This is how it works with Kanidm in the reference app:
- Web pages: oauth2-proxy is in front of each admin site, with a check by nginx `auth_request`. Pages never handle
  passwords.
- Desktop staff apps: OIDC sign-in in the app. The app sends a bearer token that the API validates.
- Accounts: a script makes them from a staff list, with personal setup links. Kanidm limits reset links to 24 hours.

Devices (not people) enroll one time with an enrollment key. Then they upload with a token for each device. It is
possible to revoke keys for each ring or batch.

## Org B

Each protected Org B app **is behind the portal** and reads the session of the portal. No Org B app has its own login
page, LDAP code or SAML code. Public apps do not sign anyone in. They never touch the session of the portal or the
directory. Org B never uses Kanidm.

- Identify people by their stable ID from the session, never by name. Treat each session value as data to validate.
  Escape it before you show it.
- The roles are assigned for each app. The app reads them through a stored procedure with a read-only login. Global
  admins always have full access. Restricted users (usertype `restricted_user`) have no access to any protected app.
  Deny them on the server.
- The server checks the roles for each request.

**The details are with Org B, not here.** It is the job of Org B to document these items in its own systems:

- how the portal signs people in
- the session fields
- where the role assignments are
- the current state of MFA

This playbook deliberately does not include them.
