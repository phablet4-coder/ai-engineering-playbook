# Exception: <one line: what differs from the standard>

Check: <check id>[, <check id>...]
Kind: <accepted | later>
Until: <event, for later only, for example "the move to Azure">
Approved by: <name>, <YYYY-MM-DD>
Review by: <YYYY-MM-DD>

<!--
Copy to .ai/decisions/exception-<short-name>.md in the project, one file per exception, and fill in every line above.
Rules: standards/README.md, "Exceptions". How to retrofit an existing app: checklists/retrofit.md.

- The Check line: check ids exactly as check-standard prints them (for example php.version, sql.migrations),
  comma-separated. A departure that no check covers still gets a written decision, but not in this format: write it
  as a plain decision file in .ai/decisions/ and link it from the profile's Exceptions row.
- The Kind line: "accepted" is a permanent, deliberate difference. "later" means it will be fixed at a named event,
  and the Until line names it.
- The Approved by line: The owner approves every exception before it is relied on. The date is the approval date.
- The Review by line: the date by which someone looks at this again, at most one year after the approval date. After it passes, check-standard stops accepting
  the listed checks (they FAIL or WARN again) and adds a WARN exceptions.expired line until the date is renewed.

check-standard reads these lines (before the first "## " heading). While the file is valid and the review date has not
passed, a FAIL or WARN for a listed check shows as ACCEPTED and does not fail the release check. A missing or
malformed line makes the file invalid: it hides nothing and check-standard adds a WARN exceptions.invalid line.
Delete this comment when the file is filled in.
-->

## Rule it departs from

<The standard file and section, for example standards/server-baseline.md, "PHP version rule". Quote the rule in one
line.>

## Why

<Why the project differs: what it would cost to follow the rule now, and why the difference is acceptable. For later:
why the named event is the right time to fix it.>

## Risk and what limits it

<What could go wrong because of the difference, and what keeps that risk small (other controls, who can reach it, how
long it lasts). Say what would make you fix it sooner.>
