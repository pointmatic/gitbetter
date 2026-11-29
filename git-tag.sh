#!/usr/bin/env bash
# Copyright (c) 2026 Pointmatic
# SPDX-License-Identifier: Apache-2.0
# ──────────────────────────────────────────────────────────────
#  git-tag — validate a semver tag, create it, and push to origin
#
#  Usage:  git-tag "vX.Y.Z" [branch_name]
# ──────────────────────────────────────────────────────────────
set -euo pipefail

# ── Shared UI Library ────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
# shellcheck source=lib/ui.sh
source "${SCRIPT_DIR}/lib/ui.sh"

print_help() {
    cat <<EOF
git-tag — validate a semver tag, create it, and push to origin

Usage:
  git-tag [--prefix NAME] vX.Y.Z [branch_name]
  git-tag --delete [--prefix NAME] vX.Y.Z
  git-tag --help
  git-tag --version

Options:
  --prefix NAME Prepend NAME- to the tag (e.g., --prefix npm → npm-v1.0.0).
                NAME must match [a-zA-Z0-9][a-zA-Z0-9._-]*
  --delete      Delete the tag instead of creating it. Looks for it locally
                and on origin, reports what was found, and asks before
                deleting it wherever it exists. Takes no branch_name.
  --help        Show this help and exit
  --version     Show version and exit

Examples:
  git-tag v1.0.0
  git-tag v1.2.3 main
  git-tag v2.1.1 --prefix npm
  git-tag v1.0.0 main --prefix ios
  git-tag --delete v1.0.0
  git-tag --delete v2.1.1 --prefix npm

Homepage: ${GITBETTER_HOMEPAGE}
EOF
}

# ── Meta Flags (handled before any git work) ─────────────────
case "${1:-}" in
    --help)    print_help;                exit 0 ;;
    --version) print_version "git-tag";   exit 0 ;;
esac

# ── Parse Arguments ──────────────────────────────────────────
PREFIX=""
TAG=""
BRANCH_NAME=""
DELETE_MODE=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --prefix)
            [[ -z "${2:-}" || "${2:-}" == --* ]] \
                && { echo -e "\n  ${CROSS} ${R}--prefix requires a value.${RESET}\n"; exit 1; }
            PREFIX="$2"
            shift 2
            ;;
        --delete)
            DELETE_MODE=1
            shift
            ;;
        --*)
            echo -e "\n  ${CROSS} ${R}Unknown flag: $1${RESET}\n"
            exit 1
            ;;
        *)
            if [[ -z "${TAG}" ]]; then
                TAG="$1"
            elif [[ -z "${BRANCH_NAME}" ]]; then
                BRANCH_NAME="$1"
            else
                echo -e "\n  ${CROSS} ${R}Unexpected argument: $1${RESET}\n"
                exit 1
            fi
            shift
            ;;
    esac
done

[[ -z "${TAG}" ]] && {
    if (( DELETE_MODE )); then
        echo -e "\n  ${BOLD}Usage:${RESET}  git-tag ${C}--delete [--prefix NAME] \"vX.Y.Z\"${RESET}\n"
    else
        echo -e "\n  ${BOLD}Usage:${RESET}  git-tag ${C}[--prefix NAME] \"vX.Y.Z\"${RESET} ${DIM}[branch_name]${RESET}\n"
    fi
    exit 1
}

if (( DELETE_MODE )) && [[ -n "${BRANCH_NAME}" ]]; then
    echo -e "\n  ${CROSS} ${R}--delete does not take a branch name (got: ${BRANCH_NAME}).${RESET}\n"
    exit 1
fi

# ── Validate Prefix (if given) ──────────────────────────────
if [[ -n "${PREFIX}" ]]; then
    PREFIX_RE='^[a-zA-Z0-9][a-zA-Z0-9._-]*$'
    if [[ ! "${PREFIX}" =~ ${PREFIX_RE} ]]; then
        echo -e "\n  ${CROSS} ${R}Invalid prefix '${PREFIX}'.${RESET}"
        echo -e "  ${DIM}Allowed: alphanumeric start, then [a-zA-Z0-9._-] (e.g., npm, ios, my-app)${RESET}\n"
        exit 1
    fi
fi

# ── Validate Tag Format ─────────────────────────────────────
SEMVER_RE='^v[0-9]+\.[0-9]+\.[0-9]+$'
if [[ ! "${TAG}" =~ ${SEMVER_RE} ]]; then
    echo -e "\n  ${CROSS} ${R}Invalid tag format:${RESET} ${BOLD}${TAG}${RESET}"
    echo -e "  ${DIM}Expected format: ${RESET}${C}vX.Y.Z${RESET} ${DIM}(e.g., v1.0.0, v0.2.3, v10.20.30)${RESET}\n"
    exit 1
fi

# ── Derive Full Tag Name ─────────────────────────────────────
if [[ -n "${PREFIX}" ]]; then
    FULL_TAG="${PREFIX}-${TAG}"
else
    FULL_TAG="${TAG}"
fi

# ── Validate Environment ────────────────────────────────────
git rev-parse --is-inside-work-tree &>/dev/null \
    || fail "Not inside a git repository."

# ── Delete Mode ──────────────────────────────────────────────
# Check → report → approve → delete. Everything before the approval
# prompt is read-only.
if (( DELETE_MODE )); then
    # Local probe.
    LOCAL_SHA=""
    if [[ -n "$(git tag -l "${FULL_TAG}")" ]]; then
        LOCAL_SHA="$(git rev-parse --short "refs/tags/${FULL_TAG}^{commit}" 2>/dev/null \
            || git rev-parse --short "refs/tags/${FULL_TAG}")"
    fi

    # Remote probe — three states. A failed probe (no origin, offline,
    # auth) is "unknown", never "missing": claiming the tag is absent
    # from a remote we could not reach would be misleading.
    REMOTE_STATE="unknown"
    REMOTE_SHA=""
    if git remote get-url origin &>/dev/null; then
        # The second pattern picks up the peeled commit of an annotated
        # tag, which ls-remote lists after the tag object itself.
        if REMOTE_OUT="$(git ls-remote --tags origin \
                "refs/tags/${FULL_TAG}" "refs/tags/${FULL_TAG}^{}" 2>/dev/null)"; then
            if [[ -n "${REMOTE_OUT}" ]]; then
                REMOTE_STATE="found"
                REMOTE_SHA="$(echo "${REMOTE_OUT}" | tail -n 1 | cut -c1-7)"
            else
                REMOTE_STATE="missing"
            fi
        fi
    fi

    # Report.
    echo ""
    header_box "git-tag --delete"
    echo ""
    info "${BOLD}Tag:${RESET}      ${R}${FULL_TAG}${RESET}"
    if [[ -n "${LOCAL_SHA}" ]]; then
        info "${BOLD}Local:${RESET}    ${G}found${RESET}  ${DIM}${LOCAL_SHA}${RESET}"
    else
        info "${BOLD}Local:${RESET}    ${DIM}not found${RESET}"
    fi
    case "${REMOTE_STATE}" in
        found)   info "${BOLD}Remote:${RESET}   ${G}found${RESET}  ${DIM}${REMOTE_SHA}${RESET}  ${DIM}(origin)${RESET}" ;;
        missing) info "${BOLD}Remote:${RESET}   ${DIM}not found${RESET}  ${DIM}(origin)${RESET}" ;;
        *)       warn "${BOLD}Remote:${RESET}   ${Y}could not check${RESET}  ${DIM}(no origin, or origin unreachable)${RESET}" ;;
    esac

    # What is there to delete?
    if [[ -n "${LOCAL_SHA}" && "${REMOTE_STATE}" == "found" ]]; then
        SCOPE="local and remote"
    elif [[ -n "${LOCAL_SHA}" ]]; then
        SCOPE="local only"
    elif [[ "${REMOTE_STATE}" == "found" ]]; then
        SCOPE="remote only"
    else
        echo ""
        if [[ "${REMOTE_STATE}" == "unknown" ]]; then
            info "Nothing to delete locally; the remote was not checked."
        else
            info "Nothing to delete — ${BOLD}${FULL_TAG}${RESET} exists neither locally nor on origin."
        fi
        echo ""
        exit 0
    fi

    info "${BOLD}Delete:${RESET}   ${Y}${SCOPE}${RESET}"

    if ! ask_yn "Delete tag ${FULL_TAG} (${SCOPE})?"; then
        echo -e "\n  ${DIM}Aborted.${RESET}\n"
        exit 0
    fi

    # Remote first: if it fails, the local tag is still there and the
    # command can simply be re-run. The full refs/tags/ path keeps a
    # same-named branch on the remote out of it.
    if [[ "${REMOTE_STATE}" == "found" ]]; then
        banner "Remote"
        if ! run_cmd git push origin --delete "refs/tags/${FULL_TAG}"; then
            if [[ -n "${LOCAL_SHA}" ]]; then
                fail "Could not delete ${BOLD}${FULL_TAG}${RESET}${R} from origin. The local tag was kept — nothing changed."
            fi
            fail "Could not delete ${BOLD}${FULL_TAG}${RESET}${R} from origin — nothing changed."
        fi
        success "Tag ${BOLD}${FULL_TAG}${RESET} deleted from origin."
    fi

    if [[ -n "${LOCAL_SHA}" ]]; then
        banner "Local"
        run_cmd git tag -d "${FULL_TAG}"
        success "Tag ${BOLD}${FULL_TAG}${RESET} deleted locally."
    fi

    echo ""
    footer_box
    echo ""
    exit 0
fi

# ── Duplicate Tag Check ─────────────────────────────────────
if [[ -n "$(git tag -l "${FULL_TAG}")" ]]; then
    fail "Tag ${BOLD}${FULL_TAG}${RESET}${R} already exists locally."
fi

# ── Remote Tag Check ─────────────────────────────────────────
# Read-only probe: `ls-remote` queries the remote without mutating
# any local refs (unlike `fetch --tags`, which would create local
# copies of every remote tag). If origin is unreachable, ls-remote
# fails silently and we proceed — offline is not fatal here.
if git remote get-url origin &>/dev/null; then
    if git ls-remote --tags origin "refs/tags/${FULL_TAG}" 2>/dev/null | grep -q .; then
        fail "Tag ${BOLD}${FULL_TAG}${RESET}${R} already exists on remote ${BOLD}origin${RESET}${R}. Refusing to overwrite."
    fi
fi

# ── Find Latest Tag (numeric sort, scoped to prefix family) ─
# Strip prefix and leading 'v', sort numerically, re-prepend.
LATEST_TAG=""
if [[ -n "${PREFIX}" ]]; then
    ALL_TAGS="$(git tag -l "${PREFIX}-v*" 2>/dev/null || true)"
    if [[ -n "${ALL_TAGS}" ]]; then
        LATEST_TAG="$(echo "${ALL_TAGS}" \
            | sed "s/^${PREFIX}-v//" \
            | sort -t. -k1,1n -k2,2n -k3,3n \
            | tail -n 1 \
            | sed "s/^/${PREFIX}-v/")"
    fi
else
    ALL_TAGS="$(git tag -l 'v*' 2>/dev/null || true)"
    if [[ -n "${ALL_TAGS}" ]]; then
        LATEST_TAG="$(echo "${ALL_TAGS}" \
            | sed 's/^v//' \
            | sort -t. -k1,1n -k2,2n -k3,3n \
            | tail -n 1 \
            | sed 's/^/v/')"
    fi
fi

# ── Summary Banner ─────────────────────────────────────
echo ""
header_box "git-tag"
echo ""
info "${BOLD}New tag:${RESET}  ${G}${FULL_TAG}${RESET}"
if [[ -n "${LATEST_TAG}" ]]; then
    if [[ -n "${PREFIX}" ]]; then
        info "${BOLD}Latest (${PREFIX}-v*):${RESET}  ${M}${LATEST_TAG}${RESET}"
    else
        info "${BOLD}Latest:${RESET}   ${M}${LATEST_TAG}${RESET}"
    fi
else
    info "${BOLD}Latest:${RESET}   ${DIM}(no tags found)${RESET}"
fi

# ── Create & Push Tag ────────────────────────────────────────
confirm "Create and push tag ${FULL_TAG} to origin?"

banner "Tag"
run_cmd git tag "${FULL_TAG}"
success "Tag ${G}${FULL_TAG}${RESET} created."

banner "Push"
if [[ -n "${BRANCH_NAME}" ]]; then
    run_cmd git push origin "${FULL_TAG}" "${BRANCH_NAME}"
else
    run_cmd git push origin "${FULL_TAG}"
fi
success "Tag ${G}${FULL_TAG}${RESET} pushed to origin."

# ── Outcome Proof ───────────────────────────────────────────
banner "New Tag"
echo ""
git --no-pager show --no-patch --color=always \
    --format="  %C(dim)%h%C(reset)  %C(green)%D%C(reset)  %s  %C(dim)(%ar by %an)%C(reset)" \
    "${FULL_TAG}" 2>/dev/null || info "${G}${FULL_TAG}${RESET}"
echo ""

# ── Done ─────────────────────────────────────────────────────
echo ""
footer_box
echo ""
