# CLAUDE.md

@AGENTS.md

## Claude Code only

- The reviewer of `app-review` is a fresh Agent call with `subagent_type: "app-reviewer"`, never a fork: it gets the diff, the tickets and the docs, not your reasoning.
- Ask the person as text in chat and end your turn. Use `AskUserQuestion` only in the middle of work, when a decision blocks you.
