---
name: finish-issue
description: "Run after implementation is complete to validate, commit intended files, push the feature branch, open or reuse a pull request, and move the GitHub Project item to In review. Use only when the user has asked to commit, push, or open a PR."
---

# Finish Issue Skill

Run this skill after implementation and validation are complete. Do not use it until the user has explicitly asked to commit, push, or open a pull request.

## Required completion flow

1. Confirm the current branch is the `feature/<issue-number>-*` or `fix/<issue-number>-*` branch created by `start-new-issue`.
2. Confirm the intended files and the validation command.
3. Run validation before committing.
4. Stage only the intended files.
5. Commit with a Conventional Commit subject and `Closes #<issue-number>`.
6. Push the branch to `origin`.
7. Create a pull request, or reuse the existing open pull request for the branch.
8. Move the GitHub Project item to `In review` when applicable.
9. Report the pull request URL.

If any step fails, stop and report the blocker. Never push to the base branch, force push, or commit secrets.

## Command

```bash
bash C:/Dev/agent-tools/skills/finish-issue/scripts/finish-issue.sh <issue-number-or-url> [options]
```

Options:

- `--repo OWNER/REPO`
- `--base BRANCH` (default `main`)
- `--type TYPE` (default `feat`)
- `--scope SCOPE` (default `repo`)
- `--summary TEXT` (defaults to the issue title)
- `--check COMMAND` (validation command, for example `npm run build`)
- `--file PATH` (repeat for each intended file or directory)
- `--draft`
- `--project-owner OWNER` (default repository owner)
- `--project-number NUMBER` (overrides project detection)
- `--status NAME` (default `In review`)
- `--no-status`

If no `--file` is passed, the script stages all changes. Use explicit `--file` options when unrelated changes are present. For the photography-site repository, also pass `--project-owner staylor11x --project-number 14`.

The script outputs JSON. Report its `pr` value to the user.
