#!/usr/bin/env bash
# Copyright (c) 2026 Pointmatic
# SPDX-License-Identifier: Apache-2.0
# ──────────────────────────────────────────────────────────────
#  git-push — streamlined commit & push for direct-to-main
#             and branch-PR workflows
#
#  Usage:  git-push [--amend] [--keep|-k] "commit message" [branch_name]
# ──────────────────────────────────────────────────────────────
set -euo pipefail

# ── Shared UI Library ────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/ui.sh
source "${SCRIPT_DIR}/lib/ui.sh"

print_help() {
    cat <<EOF
git-push — streamlined commit & push for direct-to-main and branch-PR workflows

Usage:
  git-push [--amend] [--keep|-k] "commit message" [branch_name]
  git-push --help
  git-push --version

Options:
  --amend       Replace the last commit with the new message; force-pushes safely with --force-with-lease
  --keep, -k    Skip the post-push cleanup prompt and leave the branch intact
                (for multi-commit feature branches)
  --help        Show this help and exit
  --version     Show version and exit

Examples:
  git-push "fix: typo"
  git-push "feat: new thing" feature-xyz
  git-push --amend "updated message"
  git-push "wip" feature-xyz --keep

On rejection:
  If the push is rejected, git-push offers three explicit recovery options:
    1) Retry with --force-with-lease  (fixes divergence, not branch protection)
    2) Roll back commit               (keep changes staged; retry with a branch name)
    3) Abort                          (no changes; resolve manually)
  Default is "Roll back" when the rejection is due to branch protection or when
  pushing to main with no branch_name argument; otherwise "Abort". Amend mode
  always auto-uses --force-with-lease and skips the menu.

Homepage: ${GITBETTER_HOMEPAGE}
EOF
}

# ── Meta Flags (handled before any git work) ─────────────────
case "${1:-}" in
    --help)    print_help;                 exit 0 ;;
    --version) print_version "git-push";   exit 0 ;;
esac

# ── Validate Environment ────────────────────────────────────
git rev-parse --is-inside-work-tree &>/dev/null \
    || fail "Not inside a git repository."

# ── Parse Arguments ──────────────────────────────────────────
AMEND=false
KEEP=false
POSITIONAL=()

for arg in "$@"; do
    case "${arg}" in
        --amend)    AMEND=true ;;
        --keep|-k)  KEEP=true ;;
        *)          POSITIONAL+=("${arg}") ;;
    esac
done

[[ ${#POSITIONAL[@]} -lt 1 ]] && {
    echo -e "\n  ${BOLD}Usage:${RESET}  git-push ${DIM}[--amend] [--keep|-k]${RESET} ${C}\"commit message\"${RESET} ${DIM}[branch_name]${RESET}\n"
    exit 1
}

# Sanitise commit message: strip backticks, convert " → '
COMMIT_MSG="${POSITIONAL[0]}"
COMMIT_MSG="${COMMIT_MSG//\`/}"
COMMIT_MSG="${COMMIT_MSG//\"/\'}"
[[ -z "${COMMIT_MSG}" ]] && fail "Commit message cannot be empty after sanitisation."

BRANCH_NAME="${POSITIONAL[1]:-}"

# ── Project-Guide Exclusion Detection ───────────────────────
# When .project-guide.yml exists at the repo root, treat
# docs/project-guide/ as operational/dev artifacts and exclude it
# from every `git add -A` in this script via a pathspec. The marker
# gates the behavior so unrelated repos with a docs/project-guide
# directory are unaffected.
REPO_ROOT_PATH="$(git rev-parse --show-toplevel 2>/dev/null || true)"
PROJECT_GUIDE=false
# Always seed with `--` so the array is non-empty under set -u on Bash
# 4.0–4.3 (empty-array expansion was made safe only in 4.4). `git add
# -A --` with no following pathspec is equivalent to bare `git add -A`.
GIT_ADD_PATHSPEC=(--)
if [[ -n "${REPO_ROOT_PATH}" && -f "${REPO_ROOT_PATH}/.project-guide.yml" ]]; then
    PROJECT_GUIDE=true
    GIT_ADD_PATHSPEC=(-- ':/' ':(exclude,top)docs/project-guide')
fi

# ── Cleanup-Tombstone Path ──────────────────────────────────
# Branches deleted by gitbetter's cleanup flow get an entry here so
# we can warn before re-creating a branch with the same name later.
TOMBSTONE_FILE=""
GIT_DIR_PATH="$(git rev-parse --git-dir 2>/dev/null || true)"
if [[ -n "${GIT_DIR_PATH}" ]]; then
    TOMBSTONE_FILE="${GIT_DIR_PATH}/gitbetter-deleted-branches"
fi

# Echo the most recent tombstone date for $1, or empty if not present.
# Format per line: "<branch>\t<YYYY-MM-DD>".
tombstone_lookup() {
    local branch="$1"
    [[ -z "${TOMBSTONE_FILE}" || ! -f "${TOMBSTONE_FILE}" ]] && return 0
    awk -F '\t' -v b="${branch}" '$1 == b { d = $2 } END { if (d) print d }' \
        "${TOMBSTONE_FILE}"
}

# Strip every entry for $1 from the tombstone (a successful re-create
# clears past entries; a future cleanup writes a fresh one).
tombstone_remove() {
    local branch="$1"
    [[ -z "${TOMBSTONE_FILE}" || ! -f "${TOMBSTONE_FILE}" ]] && return 0
    local tmp
    tmp="$(mktemp -t gitbetter-tomb.XXXXXX)"
    awk -F '\t' -v b="${branch}" '$1 != b' "${TOMBSTONE_FILE}" > "${tmp}"
    mv "${tmp}" "${TOMBSTONE_FILE}"
}

# ── Summary Banner ─────────────────────────────────────
echo ""
header_box "git-push"
echo ""
info "${BOLD}Message:${RESET}  ${G}${COMMIT_MSG}${RESET}"
if ${AMEND}; then
    info "${BOLD}Mode:${RESET}     ${Y}amend${RESET}  ${DIM}(replaces last commit, force-pushes)${RESET}"
fi
if [[ -n "${BRANCH_NAME}" ]]; then
    # Display-only existence check: the actual switch/create (and the
    # tombstone guard) still happens in Step 2.
    if local_branch_exists "${BRANCH_NAME}"; then
        info "${BOLD}Branch:${RESET}   ${M}${BRANCH_NAME}${RESET}  ${DIM}(branch → PR workflow)${RESET}"
    else
        info "${BOLD}Branch:${RESET}   ${M}${BRANCH_NAME}${RESET}  ${DIM}(new branch → PR workflow)${RESET}"
    fi
else
    BANNER_BRANCH="$(current_branch_or_empty)"
    if [[ -n "${BANNER_BRANCH}" ]]; then
        info "${BOLD}Branch:${RESET}   ${M}${BANNER_BRANCH}${RESET}  ${DIM}(current branch — direct push)${RESET}"
    else
        info "${BOLD}Branch:${RESET}   ${Y}(detached HEAD)${RESET}  ${DIM}(direct push)${RESET}"
    fi
fi

# ── Step 1 · Show Recent Commit ─────────────────────────────
if ${AMEND}; then
    banner "Commit To Amend"
else
    banner "Last Commit"
fi
echo ""
git --no-pager log -1 --color=always \
    --format="  %C(dim)%h%C(reset)  %s  %C(dim)(%ar by %an)%C(reset)" 2>/dev/null \
    || warn "No commits yet in this repository."
if ${AMEND}; then
    echo ""
    warn "This commit will be ${Y}replaced${RESET} with your new message."
fi
echo ""

confirm "Does this look right? Continue"

# ── Step 2 · Branch Switch (if needed) ──────────────────────
CURRENT_BRANCH="$(git symbolic-ref --short HEAD)"

if [[ -n "${BRANCH_NAME}" && "${CURRENT_BRANCH}" != "${BRANCH_NAME}" ]]; then
    banner "Switch Branch"
    if git show-ref --verify --quiet "refs/heads/${BRANCH_NAME}"; then
        info "Local branch ${M}${BRANCH_NAME}${RESET} exists — switching."
        run_cmd git switch "${BRANCH_NAME}"
    else
        TOMB_DATE="$(tombstone_lookup "${BRANCH_NAME}")"
        if [[ -n "${TOMB_DATE}" ]]; then
            echo ""
            warn "Branch ${M}${BRANCH_NAME}${RESET} was cleaned up by gitbetter on ${Y}${TOMB_DATE}${RESET}."
            info "Re-creating it from current HEAD produces a new branch reusing a retired name."
            info "If you meant to start fresh work, consider a different name."
            if ! ask_yn "Re-create ${BRANCH_NAME} from current HEAD?"; then
                echo -e "\n  ${DIM}Aborted.${RESET}\n"
                exit 0
            fi
            tombstone_remove "${BRANCH_NAME}"
        fi
        info "Creating new branch ${M}${BRANCH_NAME}${RESET}."
        run_cmd git switch -c "${BRANCH_NAME}"
    fi
    success "Now on ${M}${BRANCH_NAME}${RESET}"
    CURRENT_BRANCH="${BRANCH_NAME}"
else
    if [[ -n "${BRANCH_NAME}" ]]; then
        info "Already on ${M}${BRANCH_NAME}${RESET} — no switch needed."
    fi
    CURRENT_BRANCH="$(git symbolic-ref --short HEAD)"
fi

# ── Step 2.5 · Remote Divergence Check ──────────────────────
# Read-only fetch + ahead/behind detection. Never auto-pulls.
UPSTREAM="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"
if [[ -n "${UPSTREAM}" ]]; then
    banner "Remote Check"
    # shellcheck disable=SC2119  # intentional no-args call
    if fetch_quiet_or_warn; then
        # rev-list --count outputs "<ahead>\t<behind>"
        COUNTS="$(git rev-list --left-right --count 'HEAD...@{u}' 2>/dev/null || echo "0	0")"
        AHEAD="$(echo "${COUNTS}" | cut -f1)"
        BEHIND="$(echo "${COUNTS}" | cut -f2)"
        if [[ "${BEHIND}" -gt 0 ]]; then
            echo ""
            if ${AMEND}; then
                warn "Amend + remote-ahead: ${M}${UPSTREAM}${RESET} has ${Y}${BEHIND}${RESET} new commit(s) you don't have locally."
                info "${DIM}--force-with-lease${RESET} will overwrite based on your local view, but you"
                info "haven't seen the remote's new commits. This is ${Y}almost certainly not${RESET}"
                info "what you want."
                info "Consider: ${DIM}git pull --rebase${RESET}  (then re-run git-push --amend)"
            else
                warn "Remote ${M}${UPSTREAM}${RESET} has ${Y}${BEHIND}${RESET} new commit(s) you don't have locally."
                info "Consider: ${DIM}git pull --rebase${RESET}  (then re-run git-push)"
            fi
            if ! ask_yn "Push anyway?"; then
                echo -e "\n  ${DIM}Aborted.${RESET}\n"
                exit 0
            fi
        else
            if [[ "${AHEAD}" -gt 0 ]]; then
                info "${AHEAD} commit(s) ahead of ${M}${UPSTREAM}${RESET} — ready to push."
            else
                info "Up to date with ${M}${UPSTREAM}${RESET}."
            fi
        fi
    fi
fi

# ── Step 3 · Review Working Tree ────────────────────────────
banner "Working Tree"
if ${PROJECT_GUIDE}; then
    info "Excluding ${M}docs/project-guide${RESET} ${DIM}(project-guide artifacts; .project-guide.yml detected)${RESET}"
fi
echo ""
run_cmd git status --short "${GIT_ADD_PATHSPEC[@]}"
echo ""

confirm "Stage all changes"

# ── Step 4 · Stage ───────────────────────────────────────────
banner "Staging"
run_cmd git add -A "${GIT_ADD_PATHSPEC[@]}"
echo ""
run_cmd git status --short "${GIT_ADD_PATHSPEC[@]}"
echo ""

confirm "Commit these changes"

# ── Step 5 · Commit ──────────────────────────────────────────
banner "Commit"
if ${AMEND}; then
    if run_cmd git commit --amend -m "${COMMIT_MSG}"; then
        success "Amended."
    else
        fail "Amend failed."
    fi
else
    if run_cmd git commit -m "${COMMIT_MSG}"; then
        success "Committed."
    else
        fail "Commit failed (nothing to commit?)."
    fi
fi

# ── Step 5.5 · Post-Commit Dirty-Tree Check ─────────────────
# Reuse the staging pathspec so docs/project-guide isn't reported as
# dirty when the marker file is present — it was deliberately excluded
# from `git add`, so seeing it here is expected, not a hook reformat.
DIRTY="$(git status --porcelain "${GIT_ADD_PATHSPEC[@]}")"
if [[ -n "${DIRTY}" ]]; then
    echo ""
    warn "Working tree is ${Y}still dirty${RESET} after commit."
    info "Likely cause: a pre-commit hook reformatted files."
    echo ""
    echo -e "${DIM}${DIRTY}${RESET}"
    echo ""
    if ask_yn "Fold these changes into the commit via --amend?"; then
        run_cmd git add -A "${GIT_ADD_PATHSPEC[@]}"
        run_cmd git commit --amend --no-edit
        success "Folded into commit."
        # Force amend mode so the push step uses --force-with-lease
        AMEND=true
    else
        warn "Proceeding with current commit — dirty files will not be pushed."
    fi
fi

# ── Step 6 · Push ────────────────────────────────────────────
banner "Push"
info "Pushing ${M}${CURRENT_BRANCH}${RESET} → ${DIM}origin/${CURRENT_BRANCH}${RESET}"
echo ""

if ${AMEND}; then
    info "Amend mode → using ${DIM}--force-with-lease${RESET} automatically."
    echo ""
    if run_cmd git push --force-with-lease origin "${CURRENT_BRANCH}"; then
        success "Force-pushed successfully."
    else
        fail "Force-push failed — resolve manually."
    fi
else
    # Capture stderr to a tempfile while still streaming it to the user
    # in real time. We need the captured text to detect branch-protection
    # rejections so we can default the recovery prompt to "Roll back".
    PUSH_ERR_FILE="$(mktemp -t gitbetter-push.XXXXXX)"
    trap 'rm -f "${PUSH_ERR_FILE}"' EXIT

    echo -e "  ${DIM}\$ git push origin ${CURRENT_BRANCH}${RESET}"
    if git push origin "${CURRENT_BRANCH}" 2> >(tee "${PUSH_ERR_FILE}" >&2); then
        success "Pushed successfully."
    else
        PUSH_STDERR="$(cat "${PUSH_ERR_FILE}")"
        PROTECTED=false
        if [[ "${PUSH_STDERR}" == *"protected branch"* \
           || "${PUSH_STDERR}" == *"GH006"* ]]; then
            PROTECTED=true
        fi

        echo ""
        if ${PROTECTED}; then
            warn "Push to ${M}${CURRENT_BRANCH}${RESET} was blocked by branch protection."
        else
            warn "Push was rejected."
        fi

        # Default selection: protection → 2 (roll back); on main with no
        # branch arg → 2 (roll back); else → 3 (abort).
        DEFAULT_CHOICE=3
        if ${PROTECTED}; then
            DEFAULT_CHOICE=2
        elif [[ "${CURRENT_BRANCH}" == "main" && -z "${BRANCH_NAME}" ]]; then
            DEFAULT_CHOICE=2
        fi

        ask_choice "What now?" "${DEFAULT_CHOICE}" \
            "Retry with --force-with-lease (safe force push — fixes divergence, not branch protection)" \
            "Roll back commit (keep changes staged; retry with a branch name)" \
            "Abort"

        case "${REPLY}" in
            1)
                if run_cmd git push --force-with-lease origin "${CURRENT_BRANCH}"; then
                    success "Force-pushed successfully."
                else
                    fail "Force-push failed — resolve manually."
                fi
                ;;
            2)
                run_cmd git reset --soft HEAD~1
                echo ""
                success "Commit rolled back. Changes are still staged."
                info "${BOLD}Your message:${RESET} ${C}\"${COMMIT_MSG}\"${RESET}"
                info "${BOLD}Retry with:${RESET}   ${DIM}git-push \"${COMMIT_MSG}\" <branch-name>${RESET}"
                echo ""
                exit 0
                ;;
            3|*)
                fail "Push failed — resolve manually."
                ;;
        esac
    fi
fi

# ── Step 7 · Branch Workflow ─────────────────────────────────
# Only applies on non-main branches. Single ask_yn (default no = keep)
# replaces the old two-step wait-for-CI → delete-branch prompts.
if [[ "${CURRENT_BRANCH}" != "main" ]]; then
    divider
    banner "Branch Workflow"

    # Parse GitHub remote once; reuse for Actions + Compare URLs.
    REMOTE_URL="$(git remote get-url origin 2>/dev/null || true)"
    ACTIONS_URL=""
    COMPARE_URL=""
    if [[ "${REMOTE_URL}" =~ github\.com[:/](.+)(\.git)?$ ]]; then
        REPO_PATH="${BASH_REMATCH[1]}"
        REPO_PATH="${REPO_PATH%.git}"
        ACTIONS_URL="https://github.com/${REPO_PATH}/actions"
        COMPARE_URL="https://github.com/${REPO_PATH}/compare/${CURRENT_BRANCH}"
    fi

    info "${BOLD}Branch:${RESET}   ${M}${CURRENT_BRANCH}${RESET}"
    if [[ -n "${ACTIONS_URL}" ]]; then
        info "${BOLD}Actions:${RESET}  ${DIM}${ACTIONS_URL}${RESET}"
        info "${BOLD}Compare:${RESET}  ${DIM}${COMPARE_URL}${RESET}"
    fi
    echo ""

    if ${KEEP}; then
        info "Keeping ${M}${CURRENT_BRANCH}${RESET}. Next push will continue on it."
    elif ask_yn "Merge complete? Clean up (switch to main, pull, delete branch)?"; then
        banner "Cleanup"
        run_cmd git switch main
        run_cmd git fetch --prune
        run_cmd git pull --ff-only
        run_cmd git branch -D "${CURRENT_BRANCH}"
        if [[ -n "${TOMBSTONE_FILE}" ]]; then
            printf '%s\t%s\n' "${CURRENT_BRANCH}" "$(date -u +%Y-%m-%d)" \
                >> "${TOMBSTONE_FILE}"
        fi
        echo ""
        success "Branch ${M}${CURRENT_BRANCH}${RESET} deleted. You're on ${M}main${RESET} with latest."
    else
        info "Keeping ${M}${CURRENT_BRANCH}${RESET}. Next push will continue on it."
    fi
fi

# ── Done ─────────────────────────────────────────────────────
banner "Latest Commit"
echo ""
git --no-pager log -1 --color=always \
    --format="  %C(dim)%h%C(reset)  %s  %C(dim)(%ar by %an)%C(reset)" 2>/dev/null
echo ""
footer_box
echo ""
