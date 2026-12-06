---
name: doc-drift
description: Check a project's docs and agent files for claims that no longer match the code or infrastructure. Use before a release, after infrastructure moves, or on request.
---

# Doc drift

Run the project's `bin/doc-drift.sh` and report in plain language.
If the project has none, write one; a script that compares each claim in the docs with the code or the server is the model.

## Two tiers
**Tier 1, scored by the script:** falsifiable claims checked against ground
truth (program or feature counts, current prices, "X doesn't exist yet"
negation claims). Report the script's FAIL/OK as-is. Don't re-judge it.

**Tier 2, listed by the script, judged by you:** mentions of retired hosts,
old prices, retired tools. For each, read the lines around it:
- Stated as current or actionable: drift. Flag it.
- Framed as history or a warning ("retired 2026-08", "never use $9.99"): fine.
- Can't tell: say so and ask. Don't guess.

## Honest reporting
- A check that skipped (missing env var, empty list) is reported as skipped,
  never as clean.
- An empty registry ("no retired hosts registered") means the check is doing
  nothing yet. Say that.
- New falsifiable claims you notice go to the owner as candidates for the
  script. Don't add them yourself.

Report Tier 1 first, then Tier 2 labeled "needs judgment" with your confidence on each.
