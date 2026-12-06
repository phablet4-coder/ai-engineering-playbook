# AI features in an app

For any app where a model answers users (a coach, tutor or assistant inside the app).

- Facts come from a curated source the app loads, never from the model's memory.
- The source states what does NOT count as plainly as what does. Models fill
  silence with guesses.
- The user never sees the plumbing: no "according to my knowledge base", no
  prompt or source names in answers.
- Cold starts get an explicit path (no data yet, first question, empty plan).
  Don't let the model improvise one.
- A hard rule for the model (banned topics, required warnings) is enforced in
  code where it can be, and checked by a test either way. See core rule 7.
- Long model calls get a timeout and a concurrency cap, so a burst fails fast
  instead of tying up every worker.
