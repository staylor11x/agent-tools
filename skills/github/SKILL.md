---
name: github
description: GitHub automation for issues, PRs, and branch management. Use when creating issues, uploading issues, or generating branch names.
---

# GitHub Skill

Use GitHub tooling from this repository for all issue and PR automation.

## Scripts

| Script | Purpose | When to use |
|--------|---------|-------------|
| `scripts/upload-issue.sh` | Upload a single issue from one `.md` file | You have one specific issue file and want to upload it directly |
| `scripts/bulk-issue-upload.sh` | Upload issues from a directory of `.md` files | You have multiple issue files in a folder and want to create them all at once |
| `scripts/branch-name.sh` | Generate a valid branch name from a title | You need a properly formatted branch name for a new branch |

## Single Issue Upload

Upload one issue from a `.md` file:

```bash
skills/github/scripts/upload-issue.sh <issue-file> [--repo OWNER/REPO] [--milestone NAME]
```

| Param | Required | Description |
|-------|----------|-------------|
| `issue-file` | Yes | Path to a single `.md` issue definition file |
| `--repo OWNER/REPO` | No | Target repository. Defaults to the current git repo (detected via `gh repo view`) |
| `--milestone NAME` | No | Milestone to attach to the issue. Must already exist on the target repo |

Each `.md` file can include optional YAML frontmatter:

```yaml
---
title: Custom title
labels: bug, enhancement
---
```

If no frontmatter is present, the title is extracted from the first `# ` heading, falling back to the filename without extension. The body is everything after the first `# ` heading (or the entire file if no heading exists).

## Bulk Issue Upload (Markdown)

Upload all `.md` files from a directory:

```bash
skills/github/scripts/bulk-issue-upload.sh <issues-dir> [--repo OWNER/REPO] [--milestone NAME]
```

| Param | Required | Description |
|-------|----------|-------------|
| `issues-dir` | Yes | Directory containing `.md` issue definition files |
| `--repo OWNER/REPO` | No | Target repository. Defaults to current git repo |
| `--milestone NAME` | No | Milestone to attach to every issue created |

Each `.md` file can include optional YAML frontmatter (same format as above). Issues are processed in alphabetical order and the script accumulates errors without stopping on the first failure.

## Branch Name Generation

Generate a valid branch name from a title:

```bash
skills/github/scripts/branch-name.sh --title <title> [--number <number>] [--prefix <prefix>] [--max-length <length>]
```

| Param | Required | Description |
|-------|----------|-------------|
| `--title` | Yes | Issue or branch title |
| `--number` | No | Issue number to prefix the branch name |
| `--prefix` | No | Branch prefix (e.g. `feat`, `fix`) |
| `--max-length` | No | Maximum branch name length |

Output: `{"ok":true,"branch_name":"42-fix-auth-bug"}`

## Issue Template

Use the template at `templates/issue-template.md` when creating implementation issues.

## Prohibited Direct Commands

- Do **not** write raw `gh issue create`, `gh api`, or direct GitHub REST/GraphQL calls in agent task output.
- Do **not** bypass the scripts even if `gh` is available.
