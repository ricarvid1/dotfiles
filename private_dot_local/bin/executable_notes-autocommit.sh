#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="${VAULT_DIR:-$HOME/vaults/luceda}"
OPENCODE_MODEL="${OPENCODE_MODEL:-opencode/deepseek-v4.1-flash-free}"

# opencode is installed through mise, so resolve it from PATH or the mise shim
# instead of assuming a fixed location. Keeps working if it moves again.
OPENCODE_BIN="${OPENCODE_BIN:-}"
if [ -z "$OPENCODE_BIN" ]; then
    for candidate in \
        "$(command -v opencode 2>/dev/null || true)" \
        "$HOME/.local/share/mise/shims/opencode" \
        "$HOME/.local/bin/opencode" \
        "$HOME/.opencode/bin/opencode"; do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            OPENCODE_BIN="$candidate"
            break
        fi
    done
fi

export PATH="$HOME/.opencode/bin:$HOME/.local/bin:/usr/local/bin:/usr/bin:/bin:$PATH"

# Ensure SSH agent socket is available for git push
if [ -z "${SSH_AUTH_SOCK:-}" ] && [ -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/keyring/ssh" ]; then
    export SSH_AUTH_SOCK="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/keyring/ssh"
fi

NOTIFY_BIN="$HOME/.local/bin/notify-desktop.sh"
APP_NAME="notes"

notify() {
    local urgency="$1" title="$2" body="$3"
    [ -x "$NOTIFY_BIN" ] || return 0
    "$NOTIFY_BIN" --app "$APP_NAME" -u "$urgency" "$title" "$body" >/dev/null 2>&1 || true
}

notify_failure() {
    notify critical "Luceda vault sync failed" "$1"
}

if [ ! -d "$REPO_DIR/.git" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: $REPO_DIR is not a git repository." >&2
    notify_failure "$REPO_DIR is not a git repository"
    exit 1
fi

if [ ! -x "$OPENCODE_BIN" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: opencode binary not found (PATH or mise shim: ${OPENCODE_BIN:-unresolved})" >&2
    notify_failure "opencode binary not found (${OPENCODE_BIN:-PATH and mise shim unresolved})"
    exit 1
fi

# Check for index lock
if [ -f "$REPO_DIR/.git/index.lock" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] WARNING: $REPO_DIR/.git/index.lock exists, another git process may be active. Skipping run." >&2
    exit 0
fi

HAS_UNCOMMITTED=""
if [ -n "$(git -C "$REPO_DIR" status --porcelain)" ]; then
    HAS_UNCOMMITTED="true"
fi

# Function to check if local commits are ahead of upstream
count_unpushed() {
    git -C "$REPO_DIR" rev-list --count @{u}..HEAD 2>/dev/null || echo "0"
}

# Short-circuit if there are neither uncommitted changes nor unpushed commits
if [ -z "$HAS_UNCOMMITTED" ] && [ "$(count_unpushed)" -eq 0 ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Working tree clean and up to date with remote. Nothing to commit or push."
    exit 0
fi

# Commit uncommitted changes with opencode if any exist
if [ -n "$HAS_UNCOMMITTED" ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Uncommitted changes detected in $REPO_DIR. Running opencode auto-commit..."

    PROMPT='You are an automated git commit assistant. Commit every uncommitted change in the current repository using the fewest possible tool calls.

Follow these rules strictly:
1. Run `git status --porcelain=v1 -uall` once, then `git diff` once (use `git diff --cached` only if something is already staged).
2. If there are no uncommitted changes, stop immediately without making any commits.
3. Group changes into cohesive commits without exploring history or reading file contents:
   - Associate attachment files (e.g., images in attachments/) with the notes that reference them.
   - Separate unrelated notes and topics into distinct commits (e.g., monthly notes, todo lists, project-specific notes).
   - Do NOT commit everything in a single batch unless all changes genuinely belong to the same topic, and never make more than 5 commits.
4. Stage with `git add -- <explicit paths>` (never `git add .` or `git add -A`) and commit immediately using Conventional Commits:
   `<type>(<scope>): <lowercase imperative description without trailing period>`
   - Use `docs` as the primary type for vault notes; scopes reflect the topic (e.g., `banda`, `monthly`, `smatrix`, `todo`).
5. After the last commit, stop. Do not run `git status` again, do not run `git log`, `git show`, `git blame`, or read file contents, and do not run `git push` (the runner pushes automatically).
6. Do NOT amend, squash, rebase, or reset any existing commits.
7. Never commit anything that looks like a secret or credential; leave such files uncommitted.'

    if ! (
        cd "$REPO_DIR"
        "$OPENCODE_BIN" run \
            --auto \
            --model "$OPENCODE_MODEL" \
            "$PROMPT"
    ); then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: opencode auto-commit failed." >&2
        notify_failure "opencode auto-commit failed"
        exit 1
    fi
fi

# Push commits to remote if branch is ahead
UNPUSHED="$(count_unpushed)"
if [ "$UNPUSHED" -gt 0 ]; then
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Pushing $UNPUSHED commit(s) to remote..."
    if ! git -C "$REPO_DIR" push origin HEAD; then
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] ERROR: push to remote failed." >&2
        notify_failure "Push to origin failed"
        exit 1
    fi
    BRANCH="$(git -C "$REPO_DIR" symbolic-ref --short HEAD 2>/dev/null || echo main)"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Successfully pushed to remote."
    notify normal "Luceda vault synced" "$UNPUSHED commit(s) pushed to origin/$BRANCH"
else
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] No unpushed commits."
fi

echo "[$(date '+%Y-%m-%d %H:%M:%S')] notes-autocommit run finished."
