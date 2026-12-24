@AGENTS.md

## Project skills and agents

Load the skill in `.claude/skills/` that matches the task before you start; the skills are the procedures behind `AGENTS.md`, which wins where they differ. Skills: `add-endpoint`, `add-health-endpoint`, `restyle`, `upgrade-gatus`, `triage-dependency-pr`, `land-pr`, `delete-first`, `verify`. Agents in `.claude/agents/`, all `sonnet`: `implementer`, `fresh-eyes-reviewer`, `lean-reviewer`, `security-reviewer`; the reviewers are read-only. Never run `terraform apply`, `terraform destroy` or a `gcloud` instance or disk delete: see "Never run" in `AGENTS.md`; `.claude/settings.json` denies them.

## Models

In Claude Code the tiers are `haiku` (small and fast), `sonnet` (default) and `opus` (most capable). Set the `model` parameter of every `Agent` call on purpose: leaving it out inherits the session's model.

`fable` is the model above them: never start a `fable` agent or set `model: fable` unless the user has authorised it for this task in words. If you think a task needs it, say why and ask.

## Workflows

Use the Workflow tool only when a task has a real pipeline or saves real work over doing it directly. If `ultracode` is not already on for the session, state the rough shape and cost in one or two sentences and wait for a go-ahead. Every `agent()` call in a workflow script sets `model` explicitly.

## Personal preferences

Claude Code also reads `CLAUDE.local.md` (git-ignored) for your own working style. A personal preference never overrides a rule in `AGENTS.md`.

## Editing the instruction files

This file and `AGENTS.md` load into every session, so each line costs context. Keep each under about 200 lines, state rules as specific, checkable instructions, and put a procedure that matters for one task in a skill. Do not import long documents with `@`. Rules that must hold every time belong in a hook or a check, not only in prose. When a rule changes, change it in one place and remove the old wording.
