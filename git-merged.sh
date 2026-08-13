#!/usr/bin/env bash
# Copyright (c) 2026 Pointmatic
# SPDX-License-Identifier: Apache-2.0
# ──────────────────────────────────────────────────────────────
#  git-merged — resume the post-merge branch cleanup that git-push
#               offers, for when that prompt was declined or the
#               merge landed after the fact
#
#  Usage:  git-merged [branch_name]
# ──────────────────────────────────────────────────────────────
set -euo pipefail

# ── Shared UI Library ────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/ui.sh
source "${SCRIPT_DIR}/lib/ui.sh"

print_help() {
    cat <<EOF
git-merged — clean up a merged branch: switch to main, pull, delete the branch

Usage:
  git-merged [branch_name]
  git-merged --help
  git-merged --version

Arguments:
  branch_name   Branch to clean up. Defaults to the current branch.

Options:
  --help        Show this help and exit
  --version     Show version and exit

Examples:
  git-merged                 # clean up the branch you're on
  git-merged feature-xyz     # clean up a branch from anywhere

What it does:
  Runs the same cleanup git-push offers behind its "Merge complete?"
  prompt, as a standalone command for when that prompt was declined —
  or when the PR merged long after the last push:

    git switch main
    git fetch --prune
    git pull --ff-only
    git branch -D <branch_name>

  The deleted branch is recorded so a later git-push or git-commit that
  re-creates the same name warns you first.

Before you run it:
  git-merged does not check whether the branch actually merged — it
  deletes the local branch with -D. Confirm the PR is merged; anything
  on the branch that never landed on main will be gone.

Homepage: ${GITBETTER_HOMEPAGE}
EOF
}

# ── Meta Flags (handled before any git work) ─────────────────
case "${1:-}" in
    --help)    print_help;                 exit 0 ;;
    --version) print_version "git-merged"; exit 0 ;;
esac

# ── Validate Environment ────────────────────────────────────
git rev-parse --is-inside-work-tree &>/dev/null \
    || fail "Not inside a git repository."

tombstone_init

# ── Resolve Target Branch ────────────────────────────────────
BRANCH_NAME="${1:-}"
if [[ -z "${BRANCH_NAME}" ]]; then
    BRANCH_NAME="$(current_branch_or_empty)"
    if [[ -z "${BRANCH_NAME}" ]]; then
        fail "Can't tell which branch to clean up — HEAD is a detached HEAD. Name it: git-merged <branch_name>"
    fi
fi

if [[ "${BRANCH_NAME}" == "main" ]]; then
    fail "Nothing to clean up — ${BRANCH_NAME} is the branch cleanup switches back to."
fi

if ! local_branch_exists "${BRANCH_NAME}"; then
    fail "No local branch named ${BRANCH_NAME}."
fi

# ── Summary Banner ─────────────────────────────────────
echo ""
header_box "git-merged"
echo ""
info "${BOLD}Branch:${RESET}   ${M}${BRANCH_NAME}${RESET}  ${DIM}(merged — cleaning up)${RESET}"
info "${BOLD}Then:${RESET}     ${DIM}switch to main, fetch --prune, pull --ff-only, delete branch${RESET}"
echo ""
warn "This deletes ${M}${BRANCH_NAME}${RESET} locally with ${DIM}-D${RESET}. Anything on it that"
info "never landed on ${M}main${RESET} will be gone."

confirm "Has ${BRANCH_NAME} been merged? Clean it up"

# ── Cleanup ──────────────────────────────────────────────────
banner "Cleanup"
run_cmd git switch main
run_cmd git fetch --prune
run_cmd git pull --ff-only
run_cmd git branch -D "${BRANCH_NAME}"
tombstone_record "${BRANCH_NAME}"

echo ""
success "Branch ${M}${BRANCH_NAME}${RESET} deleted. You're on ${M}main${RESET} with latest."

# ── Done ─────────────────────────────────────────────────────
banner "Latest Commit"
echo ""
git --no-pager log -1 --color=always \
    --format="  %C(dim)%h%C(reset)  %s  %C(dim)(%ar by %an)%C(reset)" 2>/dev/null
echo ""
footer_box
echo ""
