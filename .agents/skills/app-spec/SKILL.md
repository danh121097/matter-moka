---
name: app-spec
description: The person runs /app-spec after /app-grill. Turns the approved docs into small tickets, each one behaviour they can try, with its files, its test and its acceptance checks, in plans/<slug>/ for /app-implement.
disable-model-invocation: true
argument-hint: "[slug]"
---

# Spec

Write no code and no docs. No `Docs:` line in `plans/<slug>/grill.md`: tell the person to finish `/app-grill`, and stop.

1. Read the docs commit, `grill.md`, and the code each changed rule touches. A rule the docs leave open is one short question before any ticket.
2. Cut tickets:
   - One behaviour the person can try, end to end: engine, state and screen together. Never "all the views" or "all the models".
   - About 400 changed lines at most.
   - First, when needed: a protocol or data format others build on, a refactor that makes the rest easy, or an experiment whose numbers decide the approach.
   - Two tickets that change the same file run one after the other. `Package.swift` and `Sources/App` are the usual shared files.
   - Every changed rule of the docs is in a ticket.
   - What the person clicks has a check for what shows at once, and one for what shows when the work fails.
3. More than about six tickets: propose parts that each land alone and leave the app whole, and wait for an ok.
4. Write `plans/<slug>/T<n>-<name>.md`:

   ```markdown
   # T<n> <behaviour, in the person's words>

   **Reads:** <doc section>
   **Depends on:** <ticket and why, or none>
   **Files:** <the narrowest paths it will change>
   **Out:** <what waits>
   **Test:** none | unit | integration: <what it proves>
   **Sensitive:** none | <the area, from docs/workflow.md>

   - [ ] AC1 Given …, when …, then …
   - [ ] AC2 (person) <what only a person at the app can check>
   ```

5. Print one line per ticket and name the next step, `/app-implement`.
