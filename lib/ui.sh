# Copyright (c) 2026 Pointmatic
# SPDX-License-Identifier: Apache-2.0
# shellcheck shell=bash
# Variables below are part of this library's public API — they
# are consumed by scripts that source this file, so shellcheck
# cannot see their usage when linting ui.sh on its own.
# shellcheck disable=SC2034
# ──────────────────────────────────────────────────────────────
#  lib/ui.sh — shared UI helpers, colors, and constants for
#              gitbetter command scripts.
#
#  Sourced, not executed. Do not add `set -euo pipefail` here —
#  the sourcing script sets its own shell options.
#
#  Usage (from a command script):
#      SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
#      # shellcheck source=lib/ui.sh
#      source "${SCRIPT_DIR}/lib/ui.sh"
# ──────────────────────────────────────────────────────────────

# ── Project Constants ────────────────────────────────────────
GITBETTER_VERSION="1.9.0"
GITBETTER_HOMEPAGE="https://github.com/pointmatic/gitbetter"

# ── Colors & Symbols ─────────────────────────────────────────
R=$'\033[0;31m'   G=$'\033[0;32m'   Y=$'\033[0;33m'
B=$'\033[0;34m'   C=$'\033[0;36m'   M=$'\033[0;35m'
DIM=$'\033[2m'    BOLD=$'\033[1m'   RESET=$'\033[0m'
CHECK="${G}✔${RESET}"   CROSS="${R}✘${RESET}"   ARROW="${C}▸${RESET}"
WARN="${Y}⚠${RESET}"

# ── Helpers ──────────────────────────────────────────────────
banner()  { echo -e "\n${B}${BOLD}── $1 ──${RESET}"; }
info()    { echo -e "  ${ARROW} $1"; }
success() { echo -e "  ${CHECK} $1"; }
warn()    { echo -e "  ${WARN} $1"; }
fail()    { echo -e "\n  ${CROSS} ${R}$1${RESET}\n"; exit 1; }

# Prompt with default Y. Returns 0 for yes, exits for no.
confirm() {
    local prompt="${1:-Continue}"
    echo ""
    read -rp $'  \033[0;33m'"${prompt}"$' [Y/n]\033[0m ' answer
    answer="${answer:-y}"
    if [[ ! "${answer}" =~ ^[Yy]$ ]]; then
        echo -e "\n  ${DIM}Aborted.${RESET}\n"
        exit 0
    fi
}

# Prompt with default N. Returns 0 for yes, 1 for no.
ask_yn() {
    local prompt="${1:-Proceed}"
    echo ""
    read -rp $'  \033[0;33m'"${prompt}"$' [y/N]\033[0m ' answer
    answer="${answer:-n}"
    [[ "${answer}" =~ ^[Yy]$ ]]
}

# Prompt with a numbered N-option menu. Default index is selected on
# Enter. Invalid input re-prompts once, then falls back to the default.
# Sets REPLY to the 1-indexed selection.
#
# Usage:
#   ask_choice "What now?" 3 \
#       "Retry with --force-with-lease" \
#       "Roll back commit" \
#       "Abort"
#   case "${REPLY}" in 1) ... ;; 2) ... ;; 3) ... ;; esac
ask_choice() {
    local prompt="$1"
    local default="$2"
    shift 2
    local options=("$@")
    local n="${#options[@]}"
    local i
    local answer

    echo ""
    echo -e "  ${BOLD}${Y}${prompt}${RESET}"
    for ((i = 0; i < n; i++)); do
        echo -e "    ${BOLD}$((i + 1)))${RESET} ${options[i]}"
    done

    local attempts=0
    while (( attempts < 2 )); do
        echo ""
        read -rp $'  \033[0;33mChoice ['"${default}"$']:\033[0m ' answer
        answer="${answer:-${default}}"
        if [[ "${answer}" =~ ^[0-9]+$ ]] && (( answer >= 1 && answer <= n )); then
            REPLY="${answer}"
            return 0
        fi
        attempts=$((attempts + 1))
        if (( attempts < 2 )); then
            warn "Invalid choice. Enter a number 1–${n}."
        fi
    done

    warn "Invalid input — using default (${default})."
    REPLY="${default}"
    return 0
}

divider() { echo -e "  ${DIM}─────────────────────────────────────────${RESET}"; }

run_cmd() {
    echo -e "  ${DIM}\$ $*${RESET}"
    "$@"
}

# ── Rounded-corner boxes ─────────────────────────────────────
# Internal box width is 41 visible chars (between │…│); content
# area after leading "  " is 39 chars, so pad with (39 - title_len) spaces.

header_box() {
    local title="$1"
    local pad_len=$(( 39 - ${#title} ))
    local pad
    printf -v pad '%*s' "${pad_len}" ""
    echo -e "  ${BOLD}${C}╭─────────────────────────────────────────╮${RESET}"
    echo -e "  ${BOLD}${C}│${RESET}  ${BOLD}${title}${RESET}${pad}${BOLD}${C}│${RESET}"
    echo -e "  ${BOLD}${C}╰─────────────────────────────────────────╯${RESET}"
}

footer_box() {
    echo -e "  ${BOLD}${G}╭─────────────────────────────────────────╮${RESET}"
    echo -e "  ${BOLD}${G}│${RESET}  ${CHECK} ${BOLD}All done.${RESET}                            ${BOLD}${G}│${RESET}"
    echo -e "  ${BOLD}${G}╰─────────────────────────────────────────╯${RESET}"
}

# ── Remote helpers ───────────────────────────────────────────
# Attempt a read-only `git fetch`. On failure (offline, auth,
# unreachable remote) warn and return non-zero so the caller can
# skip any divergence / staleness checks gracefully.
#
# Usage:
#   fetch_quiet_or_warn              # default fetch
#   fetch_quiet_or_warn --tags       # forward any args to git fetch
fetch_quiet_or_warn() {
    if git fetch --quiet "$@" 2>/dev/null; then
        return 0
    fi
    warn "Could not reach remote (offline?). Skipping divergence check."
    return 1
}

# ── Branch helpers ───────────────────────────────────────────
# Echo the current branch name, or nothing at all on a detached
# HEAD. `git symbolic-ref` exits non-zero when HEAD isn't a branch,
# which would abort the caller under `set -e` — callers that only
# want to *display* the branch use this instead.
current_branch_or_empty() {
    git symbolic-ref --short HEAD 2>/dev/null || true
}

# Return 0 if a local branch ref exists, 1 otherwise. Read-only —
# safe to call before the user has confirmed anything.
local_branch_exists() {
    git show-ref --verify --quiet "refs/heads/$1"
}

# ── Cleanup-tombstone helpers ────────────────────────────────
# Branches deleted by a gitbetter cleanup flow get an entry in
# `<git-dir>/gitbetter-deleted-branches` so a later re-create of the
# same name can warn instead of silently reusing a retired branch.
# Format per line: "<branch>\t<YYYY-MM-DD>".
#
# Call tombstone_init once, after the in-a-repo check, to populate
# TOMBSTONE_FILE. It stays empty outside a repo, and every helper
# below no-ops in that case.
tombstone_init() {
    local git_dir
    git_dir="$(git rev-parse --git-dir 2>/dev/null || true)"
    TOMBSTONE_FILE=""
    if [[ -n "${git_dir}" ]]; then
        TOMBSTONE_FILE="${git_dir}/gitbetter-deleted-branches"
    fi
    return 0
}

# Echo the most recent tombstone date for $1, or empty if not present.
tombstone_lookup() {
    local branch="$1"
    [[ -z "${TOMBSTONE_FILE:-}" || ! -f "${TOMBSTONE_FILE}" ]] && return 0
    awk -F '\t' -v b="${branch}" '$1 == b { d = $2 } END { if (d) print d }' \
        "${TOMBSTONE_FILE}"
}

# Strip every entry for $1 from the tombstone (a successful re-create
# clears past entries; a future cleanup writes a fresh one).
tombstone_remove() {
    local branch="$1"
    [[ -z "${TOMBSTONE_FILE:-}" || ! -f "${TOMBSTONE_FILE}" ]] && return 0
    local tmp
    tmp="$(mktemp -t gitbetter-tomb.XXXXXX)"
    awk -F '\t' -v b="${branch}" '$1 != b' "${TOMBSTONE_FILE}" > "${tmp}"
    mv "${tmp}" "${TOMBSTONE_FILE}"
}

# Record $1 as deleted today.
tombstone_record() {
    local branch="$1"
    [[ -z "${TOMBSTONE_FILE:-}" ]] && return 0
    printf '%s\t%s\n' "${branch}" "$(date -u +%Y-%m-%d)" >> "${TOMBSTONE_FILE}"
}

# ── Version printer ──────────────────────────────────────────
# Usage:
#   print_version               → "gitbetter v<VERSION>" + homepage
#   print_version "git-push"    → "gitbetter git-push v<VERSION>" + homepage
print_version() {
    local subcommand="${1:-}"
    if [[ -n "${subcommand}" ]]; then
        echo "gitbetter ${subcommand} v${GITBETTER_VERSION}"
    else
        echo "gitbetter v${GITBETTER_VERSION}"
    fi
    echo "${GITBETTER_HOMEPAGE}"
}
