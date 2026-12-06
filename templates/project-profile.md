# Project profile

Copy to `.ai/decisions/project-profile.md` at project start (`/new-project` fills it in). Every tool reads this before
working. Changing an answer later needs a written decision. Rules: `standards/README.md`.

| Question | Answer | Notes |
|---|---|---|
| Project name | | |
| What it does (one sentence) | | |
| Owning organization | Org A / Org B / Personal | Exactly one. Personal: no organization standard |
| App shape | Desktop / Web / Web and desktop | Non-default shape: link the exception decision |
| Who uses it | Staff / Students / Families | Students: Org A student-safety rules apply |
| Protected or public | Protected / Public | Protected = people sign in |
| Sign-in provider now | Kanidm / Entra ID / Behind the portal (Org B) / None | |
| Sign-in provider later | | And what triggers the move |
| Roles | Org A: viewer, technician, admin. Org B: admin, editor, viewer per app, plus communities | Org B: write down what editor and viewer may do |
| UI kit | Tabler / Tabler in Tauri / shared/ui / your own kit (name it) | Your own kit: `standards/ui-appearance.md`, "Using your own UI kit" |
| UI kit version and source | | Version, and the repo and commit or tag the files came from |
| Server OS | Ubuntu 24.04 / Oracle Linux 9 | |
| PHP version | | Must meet the version rule |
| SQL Server version, edition and host | | |
| Test site and production site | | Names only, no addresses or secrets here |
| Secrets location | | Path pattern only |
| Backups and monitoring | Required (Org A) / Other team (Org B) | |
| Data inventory | | Link: what is collected, why, who reads it, how long it is kept |
| Exceptions | | Links to approved decisions in `.ai/decisions/` |
| Profile written | YYYY-MM-DD by | |
