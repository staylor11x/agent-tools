#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'USAGE' >&2
Usage: start-new-issue.sh <issue-number|issue-url> [options]

Options:
  --repo OWNER/REPO
  --base BRANCH
  --prefix PREFIX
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
prefix="feature"
project_owner=""
project_number=""
status_name="In progress"
update_status=1

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo) repo="$2"; shift 2 ;;
    --base) base="$2"; shift 2 ;;
    --prefix) prefix="$2"; shift 2 ;;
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

if [[ -z "$repo" ]]; then
  repo="${repo_from_url:-$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null || true)}"
fi
[[ -n "$repo" ]] || fail "Could not detect repository. Pass --repo OWNER/REPO."

repo_root="$(git rev-parse --show-toplevel 2>/dev/null || true)"
[[ -n "$repo_root" ]] || fail "Not inside a git repository."
cd "$repo_root"

if [[ -n "$(git status --porcelain --untracked-files=no)" ]]; then
  fail "Worktree has uncommitted tracked changes. Commit or stash them before starting a new issue."
fi

untracked_count="$(git status --porcelain --untracked-files=normal | grep -c '^??' || true)"
if [[ "$untracked_count" -gt 0 ]]; then
  warn "$untracked_count untracked file(s) present; continuing because they are not tracked changes."
fi

issue_json="$(gh issue view "$issue_number" --repo "$repo" --json number,title,url,projectItems 2>/dev/null)" || fail "Could not read issue #$issue_number in $repo"
issue_title="$(printf '%s' "$issue_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["title"])')"
issue_url="$(printf '%s' "$issue_json" | python3 -c 'import json,sys; print(json.load(sys.stdin)["url"])')"

git switch "$base" >/dev/null 2>&1 || fail "Could not switch to base branch '$base'."
git pull --ff-only origin "$base" >/dev/null 2>&1 || fail "Could not fast-forward '$base' from origin."

branch_json="$(bash "$SCRIPT_DIR/../../github/scripts/branch-name.sh" --title "$issue_title" --number "$issue_number" --prefix "$prefix")" || fail "Could not generate branch name."
branch_name="$(printf '%s' "$branch_json" | python3 -c 'import json,sys; data=json.load(sys.stdin); print(data.get("branch_name",""))')"
[[ -n "$branch_name" ]] || fail "Branch name generation returned no branch name."

if git show-ref --verify --quiet "refs/heads/$branch_name"; then
  fail "Branch '$branch_name' already exists. Finish or delete it before starting a new issue."
fi

git switch -c "$branch_name" >/dev/null 2>&1 || fail "Could not create branch '$branch_name'."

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

printf '{"ok":true,"repo":%s,"issue":%s,"title":%s,"branch":%s,"project":%s,"status":%s}\n' \
  "$(json_string "$repo")" "$issue_number" "$(json_string "$issue_title")" "$(json_string "$branch_name")" "$(json_string "$project_title")" "$(json_string "$project_status")"
