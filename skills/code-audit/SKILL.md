---
name: code-audit
description: Audit a project's code against its scope file and standard SDLC practice. Use after building or rewriting a feature, as a periodic sweep, or on request for one module.
---

# Code audit

One audit method for every project. The project supplies what to look for in
`docs/audit-scope.md`; findings go to `docs/CODE-AUDIT.md`. Read both before
starting so this pass stays consistent with earlier ones.

## Not in scope
Fast per-change checks belong to the project's reviewer agents. Don't repeat
what they cover, and they don't repeat this.

## Method
1. Read every file in scope. Don't sample. List the folder first to get the
   real count. Skip a file only once you've confirmed nothing routes to it.
2. For a large scope, split it across parallel agents by layer. Give each the
   same context: the scope file, the finding template, and the rule to cite
   real file:line evidence and never invent a finding.
3. Flag real problems only: extra round trips, risk of partial or inconsistent
   data, security or accessibility gaps, repeats of a known bad pattern, or a
   category the scope file names. Unusual but not worse goes under "Checked
   and ruled out."
4. Before proposing a fix, look for a working version of the same pattern in
   the codebase. The fix is usually "make this match that" (core rule 4).
5. Uncertain items are leads, marked as such, not findings.
6. Re-verify every finding against the source yourself before recording it,
   especially high severity. Send back any sub-agent summary that skips the template.

## Finding template
    ### Finding N: <short title>
    Severity: Critical / High / Medium / Low: <real impact>
    Location: file:line (every location if duplicated)
    Status: Open
    Current code: <verbatim snippet>
    What's wrong: <technical explanation>
    Impact: <the concrete consequence>
    Proposed fix: <described, not implemented>

End each pass with "Already done well," so the picture is complete.

## After
1. Append a dated section to `docs/CODE-AUDIT.md`. Never renumber or delete
   findings; re-checks update the Status field.
2. Report the verdict, the severity count and the single worst finding.
3. Don't fix code during the audit unless asked. Audit and fix are separate steps.
4. Don't write new standards from findings unless asked.
