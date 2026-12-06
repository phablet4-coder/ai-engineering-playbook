---
name: deploy-status
description: Check whether local, origin and the live server match. Use before and after a deploy, or when something looks out of date.
---

# Deploy status

Run the project's `bin/deploy-status.sh` and report in plain language.

- Exit 0 only means in sync. Confirm briefly.
- Drift: say exactly what differs (local vs origin, or origin vs live) and by
  how many commits. Offer to walk through the project's manual deploy steps.
- Migration counts differ: flag it and stop. Never apply migrations (core rule 14).
- Can't reach the server: say the state is unknown. Don't guess.
- Guard files the project names (a coming-soon page, a maintenance flag)
  missing on the server: flag as urgent.
- A script that ran without a shell error is not a pass. Only its exit code counts.
