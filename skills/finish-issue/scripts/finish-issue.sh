#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE' >&2
Usage: finish-issue.sh <issue-number|issue-url> [options]

Options:
  --repo OWNER/REPO
  --base BRANCH
  --type TYPE
  --scope SCOPE
  --summary TEXT
  --check COMMAND
  --file PATH
  --draft
  --project-owner OWNER
  --project-number NUMBER
  --status NAME
  --no-status
  -h, --help
USAGE
}

json_string() {
  python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"
}

fail() {
  local message="$1"
  printf '{"ok":false,"error":%s}\n' "$(json_string "$message")"
  exit 1
}

warn() {
  printf 'Warning: %s\n' "$1" >&2
}

issue_arg=""
repo=""
base="main"
commit_type="feat"
scope="repo"
summary=""
check_command=""
project_owner=""
project_number=""
status_name="In review"
update_status=1
draft=0
files=()

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) repo="$2"; shift 2 ;;
    --base) base="$2"; shift 2 ;;
    --type) commit_type="$2"; shift 2 ;;
    --scope) scope="$2"; shift 2 ;;
    --summary) summary="$2"; shift 2 ;;
    --check) check_command="$2"; shift 2 ;;
    --file) files+=("$2"); shift 2 ;;
    --draft) draft=1; shift ;;
    --project-owner) project_owner="$2"; shift 2 ;;
    --project-number) project_number="$2"; shift 2 ;;
    --status) status_name="$2"; shift 2 ;;
    --no-status) update_status=0; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) usage; fail "Unknown option: $1" ;;
    *)
      if [[ -z "$issue_arg" ]]; then
        issue_arg="$1"
      else
        usage
        fail "Unexpected argument: $1"
      fi
      shift
      ;;
  esac
done

[[ -n "$issue_arg" ]] || { usage; fail "Issue number or URL is required"; }

repo_from_url=""
issue_number=""
if [[ "$issue_arg" =~ ^https://github\.com/([^/]+/[^/]+)/issues/([0-9]+)$ ]]; then
  repo_from_url="${BASH_REMATCH[1]}"
  issue_number="${BASH_REMATCH[2]}"
elif [[ "$issue_arg" =~ ^#?([0-9]+)$ ]]; then
  issue_number="${BASH_REMATCH[1]}"
else
  fail "Issue must be a number, #number, or GitHub issue URL"
fi

current_repo="$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)"
[[ -n "$current_repo" ]] || fail "Could not detect the current repository. Run from the repository checkout."

if [[ -z "$repo" ]]; then
  repo="${repo_from_url:-$current_repo}"
fi
[[ "$repo" == "$current_repo" ]] || fail "Target repository '$repo' does not match current checkout '$current_repo'."

repo_root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
[[ -n "$repo_root" ]] || fail "Not inside a git repository."
cd "$repo_root"

issue_json="$(gh issue view "$issue_number" --repo "$repo" --json number,title,url,state,projectItems 2>/dev/null)" || fail "Could not read issue #$issue_number in $repo"
issue_title="$(printf '%s' "$issue_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["title"])')"
issue_url="$(printf '%s' "$issue_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["url"])')"
issue_state="$(printf '%s' "$issue_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["state"])')"
[[ "$issue_state" == "OPEN" ]] || fail "Issue #$issue_number is not open."

branch="$(git branch --show-current)"
[[ -n "$branch" ]] || fail "HEAD is detached. Check out the issue feature branch first."
if [[ ! "$branch" =~ ^(feature|fix)/${issue_number}- ]]; then
  fail "Current branch '$branch' is not the feature branch for issue #$issue_number. Run start-new-issue first."
fi

if [[ ${#files[@]} -gt 0 ]]; then
  git add -- "${files[@]}" || fail "Could not stage the requested files."
else
  git add -A || fail "Could not stage repository changes."
fi

staged=0
if ! git diff --cached --quiet; then
  staged=1
fi

if [[ "$staged" -eq 1 ]]; then
  secret_files="$(git diff --cached --name-only | grep -E '(^|/)\.env$|(^|/)\.env\.local$|(^|/)\.env\..*\.local$' || true)"
  if [[ -n "$secret_files" ]]; then
    while IFS= read -r secret_file; do
      git restore --staged -- "$secret_file" >/dev/null 2>&1 || true
    done <<< "$secret_files"
    fail "Refusing to commit a local .env file."
  fi
fi

git fetch origin "$base" >/dev/null 2>&1 || fail "Could not fetch origin/$base."
ahead="$(git rev-list --count "origin/$base..HEAD")"

if [[ "$staged" -eq 0 && "$ahead" -eq 0 ]]; then
  fail "No staged changes or commits ahead of origin/$base."
fi

if [[ -n "$check_command" ]]; then
  bash -c "$check_command" || fail "Validation command failed: $check_command"
fi

if [[ -z "$summary" ]]; then
  summary="$issue_title"
fi

commit_type="${commit_type,,}"
scope="$(python3 -c 'import re,sys; print(re.sub(r"[^a-z0-9_-]+", "-", sys.argv[1].lower()).strip("-") or "repo")' "$scope")"
case "$commit_type" in
  feat|fix|docs|chore|refactor|test|build|ci|perf) ;;
  *) fail "Unsupported commit type '$commit_type'." ;;
esac

subject="$(python3 -c '
import sys
commit_type, scope, summary = sys.argv[1:4]
summary = " ".join(summary.split()).rstrip(".")
if summary:
    summary = summary[0].lower() + summary[1:]
prefix = f"{commit_type}({scope}): "
limit = 72
description_limit = max(1, limit - len(prefix))
if len(summary) > description_limit:
    summary = summary[:description_limit].rstrip(" ,.;:-")
print(prefix + summary)
' "$commit_type" "$scope" "$summary")"
[[ -n "$subject" ]] || fail "Could not build a commit subject."

commit_sha="$(git rev-parse --short HEAD)"
if [[ "$staged" -eq 1 ]]; then
  git commit -m "$subject" -m "Closes #$issue_number" >/dev/null 2>&1 || fail "Commit failed."
  commit_sha="$(git rev-parse --short HEAD)"
fi

if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  warn "Uncommitted or untracked changes remain and were not included."
fi

git push -u origin "$branch" >/dev/null 2>&1 || fail "Could not push '$branch' to origin."

existing_pr_url="$(gh pr list --repo "$repo" --head "$branch" --state open --json url --jq '.[0].url // empty' 2>/dev/null || true)"
if [[ -n "$existing_pr_url" ]]; then
  pr_url="$existing_pr_url"
  warn "Using existing open pull request for '$branch'."
else
  testing_note="Not run"
  if [[ -n "$check_command" ]]; then
    testing_note="\`$check_command\` passed"
  fi
  pr_body="$(printf '## Summary\n\n- %s\n\n## Testing\n\n- %s\n\n## Closes\n\n- Closes #%s\n' "$summary" "$testing_note" "$issue_number")"
  pr_args=(pr create --repo "$repo" --base "$base" --head "$branch" --title "$issue_title" --body "$pr_body")
  if [[ "$draft" -eq 1 ]]; then
    pr_args+=(--draft)
  fi
  pr_url="$(gh "${pr_args[@]}" 2>&1)" || fail "Could not create the pull request: $pr_url"
fi

project_status="skipped"
project_title=""
if [[ "$update_status" -eq 1 ]]; then
  project_title="$(printf '%s' "$issue_json" | python3 -c 'import json,sys; items=json.load(sys.stdin).get("projectItems") or []; print(items[0]["title"] if items else "")')"
  if [[ -z "$project_title" && -z "$project_number" ]]; then
    warn "Issue is not in a GitHub Project; status was not updated."
  else
    if [[ -z "$project_owner" ]]; then
      project_owner="${repo%%/*}"
    fi
    if [[ -z "$project_number" ]]; then
      project_number="$(gh project list --owner "$project_owner" --limit 100 --format json --jq ".projects[] | select(.title == \"$project_title\") | .number" 2>/dev/null | head -n 1)"
    fi
    [[ -n "$project_number" ]] || fail "Could not resolve GitHub Project number. Pass --project-number."
    project_id="$(gh project view "$project_number" --owner "$project_owner" --format json --jq '.id' 2>/dev/null)" || fail "Could not read project $project_number."
    item_id="$(gh project item-list "$project_number" --owner "$project_owner" --limit 100 --format json --jq ".items[] | select(.content.url == \"$issue_url\") | .id" 2>/dev/null | head -n 1)"
    [[ -n "$item_id" ]] || fail "Issue is not an item in project $project_number."
    status_values="$(gh project field-list "$project_number" --owner "$project_owner" --format json | python3 -c 'import json,sys; data=json.load(sys.stdin); target=sys.argv[1].lower(); field=next((f for f in data["fields"] if f.get("name")=="Status"), None); option=next((o for o in (field or {}).get("options",[]) if o.get("name","").lower()==target), None); print((field or {}).get("id","")+"\t"+(option or {}).get("id",""))' "$status_name")"
    field_id="${status_values%%$'\t'*}"
    option_id="${status_values#*$'\t'}"
    [[ -n "$field_id" && -n "$option_id" ]] || fail "Could not find project Status option '$status_name'."
    gh project item-edit --id "$item_id" --project-id "$project_id" --field-id "$field_id" --single-select-option-id "$option_id" >/dev/null 2>&1 || fail "Could not update project status."
    project_status="$status_name"
  fi
fi

printf '{"ok":true,"repo":%s,"issue":%s,"title":%s,"branch":%s,"commit":%s,"pr":%s,"project":%s,"status":%s}\n' \
  "$(json_string "$repo")" "$issue_number" "$(json_string "$issue_title")" "$(json_string "$branch")" "$(json_string "$commit_sha")" "$(json_string "$pr_url")" "$(json_string "$project_title")" "$(json_string "$project_status")"
