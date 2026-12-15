# Retrofit: moving an existing app onto the standard (Org A and Org B)

Use this procedure to move an existing Org A or Org B app to `standards/README.md`. The owner decides the speed. Until
someone repairs or accepts an item, the app keeps what it has. Commands that run "from any folder" use full paths. The
other commands tell you which folder to use.

A retrofit never forces a rewrite. A change to the shape or framework of an app is a project decision. You make that
decision and record it separately. It is not a checklist item. Sometimes the app is different from the standard and
that is acceptable. Then you record the difference as an exception, and the owner accepts it.

1. **Prepare the pipeline on the existing project.** Follow `checklists/project-setup.md`, "Existing project". Read
   first. Get a green test baseline (record the command and the result). Then, on branch `setup/ai-pipeline`, run the
   sync from any folder: `~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project folder>`. Do not change
   application code in the setup branch. If the folder is not a git repository yet, make a backup of the folder first.
   Then put it under Git as part of setup.

2. **Complete the project profile for the app as it is today.** Copy `templates/project-profile.md` to
   `.ai/decisions/project-profile.md`. For each row, write what the app really is and runs now (shape, sign-in, UI kit,
   PHP version, hosts). Do not write what it must become. A wrong answer here makes all later checks wrong.

3. **Make the retrofit plan.** Run this command from any folder:

   ```powershell
   ~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target <project folder>
   ```

   The script runs `check-standard` and writes `.ai/decisions/retrofit-plan.md`. The plan has one row for each FAIL,
   WARN and ACCEPTED line. The rows are in order of priority:
   1 security and secrets, 2 student or personal data, 3 sign-in and roles, 4 servers and versions,
   5 database conventions, 6 UI and appearance, 7 docs and profile.
   Each row gives the rule that it comes from and a recommended action. The script does not overwrite an existing plan
   unless you add `-Force`. `-OutFile <path>` writes the plan to a different location. `-Stdout` only shows it. The
   `get_retrofit_plan` tool of the playbook MCP server gives the same plan and does not write it.

   Some projects keep reference material that is not live code (a database schema export, a vendor sample). If your
   project does, list those folders in `.ai/reference-paths.txt` or give `-Reference <folder>`. Code checks skip these
   folders. Secret scans do not skip them. Refer to `scripts/README-check-standard.md`, "Reference folders".

4. **The owner completes the Decision column** for each FAIL and WARN row. The values are `fix`, `accept` (a
   permanent, intentional difference) or `later: <event>` (repaired at a named event). Rules with a planned event, for
   example a server rebuild or the move to Azure, are good `later` candidates. **The owner approves each `accept` and
   `later`.**

5. **Write the exception files.** Write one file for each approved `accept` or `later` decision. Copy it from
   `templates/exception.md` to `.ai/decisions/exception-<short-name>.md`. Complete the header lines: Check, Kind, Until
   for `later`, Approved by, and Review by (a maximum of one year after approval). Complete the three sections. Add a
   link to each file from the Exceptions row of the profile. `check-standard` then shows those lines as ACCEPTED, not
   as FAIL or WARN, until the review date passes.

6. **One task for each `fix` row, most important first.** Claude Code writes `.ai/tasks/<id>-<name>.md` from
   `templates/TASK.md`, with its tests. Each task has its own branch (`checklists/project-setup.md`, "After setup: one
   task at a time"). Security and student-data repairs go before all other tasks. Never give them to the local model.

7. **Run `check-standard` again after each task**, from any folder:

   ```powershell
   ~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder>
   ```

   If the list changes much, make the plan again (`retrofit-plan.ps1 -Force`). Before you do this, copy the Decision
   column to a safe location. The retrofit is **done** when there is no FAIL and each remaining item is ACCEPTED with a
   review date. After that, the app follows `checklists/release.md` the same as other apps.

## Afterwards

- When the review date of an exception comes, review it with the owner. Change the date to a new date, or repair the
  item. When an exception expires, it does not hide its checks any more. They FAIL or WARN again, and
  `exceptions.expired` also shows.
- When the event named in a `later` exception occurs (for example, the move to Azure), the repair is part of that work.
- When you repair a check, remove its id from the exception (or delete the file). Until you do, `check-standard` gives
  the warning `exceptions.unused`.
