---
name: start-new-issue
description: "Run the required preflight before starting work on a new GitHub issue. Use when an agent picks up an issue for implementation or documentation work."
---

# Start New Issue Skill

Run this skill before editing files for a new issue. The script performs the mechanical preflight; the agent must still read and understand the issue before changing anything.

## Required preflight

1. Confirm the target repository and issue.
2. Ensure there are no uncommitted tracked changes.
3. Switch to the base branch and fast-forward pull it.
4. Read the issue, acceptance criteria, phase, dependencies, constraints, and definition of done.
5. Create a `feature/<issue-number>-<slug>` branch from the updated base.
6. Move the issue to the project "In progress" status when it belongs to a GitHub Project.
7. Only then begin implementation.

If any step fails, stop and report the blocker. Do not continue on a stale base, a dirty worktree, an ambiguous or blocked issue, or an existing feature branch.

## Command

```bash
bash C:/Dev/agent-tools/skills/start-new-issue/scripts/start-new-issue.sh <issue-number-or-url> [options]
```

Options:

- `--repo OWNER/REPO`
- `--base BRANCH` (default `main`)
- `--prefix PREFIX` (default `feature`)
- `--project-owner OWNER` (default repository owner)
- `--project-number NUMBER` (overrides project detection)
- `--status NAME` (default `In progress`)
- `--no-status`

The script outputs JSON. Use its `branch` value for the working branch.

## After the script

- Read the issue before editing files.
- Do not commit, push, or open a PR in this skill. GitOps handles git operations after implementation.
