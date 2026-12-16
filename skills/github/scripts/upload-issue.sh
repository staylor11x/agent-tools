#!/usr/bin/env bash
# ==============================================================================
# upload-issue.sh — Single GitHub issue uploader for personal-cloud
#
# Origin: Adapted from staylor11x/agent-tools:bulk-issue-upload.sh
#   - Reused:  H1 title extraction, body extraction, YAML frontmatter parsing,
#     gh issue create pattern, repo auto-detection via gh repo view,
#     milestone flag, structured summary output.
#   - Adapted: Single file processing instead of bulk directory iteration.
#
# Usage:
#   ./scripts/upload-issue.sh <issue-file> [--repo OWNER/REPO] [--milestone NAME]
#
#   issue-file        Path to a single .md issue definition file.
#   --repo OWNER/REPO Target repository. Defaults to current repo (gh repo view).
#   --milestone NAME   Milestone name to attach to every issue created. The
#                      milestone must already exist on the target repository.
#
# Input file format: see scripts/README.md
#
# Requirements: bash 4+, gh CLI (authenticated with repo scope)
# ==============================================================================

set -uo pipefail

ISSUE_FILE=""
REPO=""
MILESTONE=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --repo)
            REPO="$2"
            shift 2
            ;;
        --milestone)
            MILESTONE="$2"
            shift 2
            ;;
        -*)
            echo "Error: Unknown option: $1" >&2
            echo "Usage: $0 <issue-file> [--repo OWNER/REPO] [--milestone NAME]" >&2
            exit 1
            ;;
        *)
            if [[ -z "$ISSUE_FILE" ]]; then
                ISSUE_FILE="$1"
            else
                echo "Error: Unexpected argument: $1" >&2
                exit 1
            fi
            shift
            ;;
    esac
done

if [[ -z "$ISSUE_FILE" ]]; then
    echo "Error: issue-file is required." >&2
    echo "Usage: $0 <issue-file> [--repo OWNER/REPO] [--milestone NAME]" >&2
    exit 1
fi

if [[ ! -f "$ISSUE_FILE" ]]; then
    echo "Error: '$ISSUE_FILE' is not a file or does not exist." >&2
    exit 1
fi

if [[ ! "$ISSUE_FILE" == *.md ]]; then
    echo "Error: '$ISSUE_FILE' does not have a .md extension." >&2
    exit 1
fi

# Resolve repository — detect from git context if not specified
if [[ -z "$REPO" ]]; then
    if ! REPO=$(gh repo view --json nameWithOwner --jq '.nameWithOwner' 2>/dev/null); then
        echo "Error: Could not detect current repository." >&2
        echo "       Run from within a git repo or pass --repo OWNER/REPO." >&2
        exit 1
    fi
fi

echo "Repository: $REPO"
[[ -n "$MILESTONE" ]] && echo "Milestone:  $MILESTONE"
echo ""

BASENAME=$(basename "$ISSUE_FILE")

# Detect optional YAML frontmatter (file must start with exactly ---)
HAS_FRONTMATTER=0
if [[ "$(head -1 "$ISSUE_FILE")" == "---" ]]; then
    HAS_FRONTMATTER=1
fi

# Parse frontmatter fields (text between opening and closing ---)
FM_TITLE=""
FM_LABELS=""
if [[ "$HAS_FRONTMATTER" -eq 1 ]]; then
    FRONTMATTER=$(awk 'NR==1{next} /^---$/{exit} {print}' "$ISSUE_FILE")
    FM_TITLE=$(printf '%s\n' "$FRONTMATTER" | grep "^title:" | head -1 \
        | sed 's/^title:[[:space:]]*//' | tr -d "\"'")
    FM_LABELS=$(printf '%s\n' "$FRONTMATTER" | grep "^labels:" | head -1 \
        | sed 's/^labels:[[:space:]]*//' | tr -d "\"'")
fi

# Resolve title: frontmatter field > first H1 > filename without extension
TITLE="$FM_TITLE"
if [[ -z "$TITLE" ]]; then
    TITLE=$(grep "^# " "$ISSUE_FILE" | head -1 | sed 's/^# //')
fi
if [[ -z "$TITLE" ]]; then
    TITLE=$(basename "$ISSUE_FILE" .md)
fi

# Extract body
if [[ "$HAS_FRONTMATTER" -eq 1 ]]; then
    # Body is everything after the closing ---
    BODY=$(awk 'BEGIN{c=0} /^---$/{c++; if(c==2){body=1; next}} body' "$ISSUE_FILE")
else
    # Mirrors spider-solitaire: everything after the first H1 line
    BODY=$(sed '1,/^# /d' "$ISSUE_FILE")
    [[ -z "$BODY" ]] && BODY=$(cat "$ISSUE_FILE")
fi

echo "Uploading: $BASENAME"
echo "  Title:  $TITLE"
[[ -n "$FM_LABELS" ]] && echo "  Labels: $FM_LABELS"

GH_ARGS=(--repo "$REPO" --title "$TITLE" --body "$BODY")
[[ -n "$FM_LABELS" ]] && GH_ARGS+=(--label "$FM_LABELS")
[[ -n "$MILESTONE" ]] && GH_ARGS+=(--milestone "$MILESTONE")

URL=$(gh issue create "${GH_ARGS[@]}" 2>&1)
EXIT_CODE=$?

echo ""

if [[ "$EXIT_CODE" -ne 0 ]]; then
    echo "ERROR: Failed to create issue." >&2
    echo "       $URL" >&2
    exit 1
else
    echo "Created: $URL"
fi