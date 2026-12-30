---
name: app-review
description: Use once per branch after its last ticket, before it lands. Starts a fresh reviewer that never saw the writer's reasoning, over the whole diff, and one that looks only at pictures when a screen changed. Two rounds at most.
---

# Review

1. Fix the diff. In a workflow the person typed, commit first: `git diff <start>..HEAD`, `<start>` being `git merge-base <base> HEAD`. Otherwise commit nothing: the reviewer reads `git diff HEAD` and the new files, and nobody edits until it is done.
2. Start the reviewers together, fresh and never as a fork, by the role `app-reviewer`:
   - **Always:** the whole diff against the tickets, the docs they name, and the `## Verify` list of each rules skill the diff touches.
   - **A screen changed:** one more that looks only at pictures, by the checks of [app-design-screen](../app-design-screen/SKILL.md), step 6, beside [docs/design.md](../../../docs/design.md).
   - **Swift changed a lot:** give the first one `swiftui-pro` and `swift-concurrency-pro` too.

   Sensitive code also gets [app-risk-gate](../app-risk-gate/SKILL.md), at the same time.
3. The brief gives the worktree path, start and head commits, the tickets and docs, the skills to read by path, and this form for the answer:

   ```text
   MUST FIX | SMALL | REMARK  <path>:<line>  <what is wrong>
     When: <input or state>  Then: <the harm>
   Rules checked: <each item: ok, or its finding>
   Not checked: <what, why>
   ```

4. A finding is a claim: prove it in the code or with a test before fixing it. One that does not hold is recorded with the proof.
5. Fix in one go, then round 2 reads only the fixes and what calls them. No round 3.

`MUST FIX` is for wrong behaviour against the docs, lost or leaked data, a crash, or a broken acceptance check. Taste is never a finding.
