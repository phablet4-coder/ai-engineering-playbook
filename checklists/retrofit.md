# Retrofit: moving an existing app onto the standard (Org A and Org B)

Follow this to move an existing Org A or Org B app onto `standards/README.md`. The owner decides the pace; until an
item is fixed or accepted, the app keeps what it has. Commands that run "from any folder" use full paths; the rest say
which folder.

Retrofit never forces a rewrite. Changing an app's shape or framework is a project decision, made and written down on
its own, not a checklist item. Where the app differs from the standard and that is fine, the difference is written down
as an exception and accepted.

1. **Set up the pipeline on the existing project.** Follow `checklists/project-setup.md`, "Existing project": read
   first, get a green test baseline (record the command and result), then on branch `setup/ai-pipeline` run the sync,
   from any folder: `~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project folder>`. No application code changes in
   the setup branch. Not a git repository yet? Back the folder up first, and put it under Git as part of setup.

2. **Fill in the project profile as the app is today.** Copy `templates/project-profile.md` to
   `.ai/decisions/project-profile.md` and answer every row with what the app really is and runs now (shape, sign-in,
   UI kit, PHP version, hosts), not what it should become. A wrong answer here makes every later check wrong.

3. **Make the retrofit plan.** From any folder:

   ```powershell
   ~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target <project folder>
   ```

   It runs `check-standard` and writes `.ai/decisions/retrofit-plan.md`: one row per FAIL, WARN and ACCEPTED line,
   sorted by priority (1 security and secrets, 2 student or personal data, 3 sign-in and roles, 4 servers and versions,
   5 database conventions, 6 UI and appearance, 7 docs and profile), with the rule each comes from and a suggested
   action. It never overwrites an existing plan unless you add `-Force`; `-OutFile <path>` writes it elsewhere and
   `-Stdout` only prints it. The playbook MCP server's `get_retrofit_plan` tool returns the same plan without writing it.

   If the project keeps reference material that isn't live code (a database schema export, a vendor sample), list
   those folders in `.ai/reference-paths.txt` or pass `-Reference <folder>`: code checks skip them, secret scans don't.
   See `scripts/README-check-standard.md`, "Reference folders".

4. **The owner fills in the Decision column** for every FAIL and WARN row: `fix`, `accept` (a permanent, deliberate
   difference) or `later: <event>` (fixed at a named event). Rules with a planned event, such as a server rebuild or the
   move to Azure, are good `later` candidates. **The owner approves every `accept` and `later`.**

5. **Write the exception files.** One file per approved `accept` or `later` decision, copied from
   `templates/exception.md` to `.ai/decisions/exception-<short-name>.md`. Fill in the header lines (Check, Kind, Until
   for `later`, Approved by, Review by: at most one year after approval) and the three sections. Link each file from the profile's Exceptions row.
   `check-standard` then shows those lines as ACCEPTED instead of FAIL or WARN, until the review date passes.

6. **One task per `fix` row, most important first.** Claude Code writes `.ai/tasks/<id>-<name>.md` from
   `templates/TASK.md`, with its tests, each on its own branch (`checklists/project-setup.md`, "After setup: one task at
   a time"). Security and student-data fixes go before everything else, and never to the local model.

7. **Re-run `check-standard` after each task**, from any folder:

   ```powershell
   ~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder>
   ```

   Re-make the plan (`retrofit-plan.ps1 -Force`, after copying the Decision column somewhere safe) when the list has
   changed a lot. The retrofit is **done** when there is no FAIL and every remaining item is ACCEPTED with a review
   date. From then on the app follows `checklists/release.md` like any other.

## Afterwards

- When an exception's review date comes up, Review it with the owner: renew the date, or fix it. An expired exception stops
  hiding its checks (they FAIL or WARN again, plus `exceptions.expired`).
- When the event named in a `later` exception happens (the move to Azure, for example), the fix is part of that work.
- When a check is fixed, take its id out of the exception (or delete the file): `check-standard` warns with
  `exceptions.unused` until you do.
