#!/usr/bin/env bats
# Copyright (c) 2026 Pointmatic
# SPDX-License-Identifier: Apache-2.0

load 'test_helper/common-setup'

setup() {
    _common_setup
    setup_temp_repo
    add_dummy_commit
}

teardown() {
    teardown_temp_repo
}

# Put the repo on a feature branch that is fully merged into main and
# pushed, i.e. exactly the state git-merged is meant to clean up after.
# Leaves the working directory on the feature branch.
setup_merged_branch() {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    git switch -q -c feat/done
    echo "work" > work.txt && git add -A && git commit -q -m "feature work"
    git push -q -u origin feat/done
    # Merge on "the server" so `git pull --ff-only` on main has something
    # to fast-forward to, mirroring a merged PR.
    git switch -q main
    git merge -q --no-ff feat/done -m "Merge feat/done"
    git push -q origin main
    git switch -q feat/done
}

# ── Meta flags ──────────────────────────────────────────────

@test "git-merged: --help prints full help and exits 0" {
    run "${GIT_MERGED_SH}" --help
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Usage:"* ]]
    [[ "${output}" == *"git-merged"* ]]
    [[ "${output}" == *"Examples:"* ]]
    [[ "${output}" == *"Homepage:"* ]]
}

@test "git-merged: --version prints version and homepage, exits 0" {
    run "${GIT_MERGED_SH}" --version
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"gitbetter git-merged v1.9.0"* ]]
    [[ "${output}" == *"https://github.com/pointmatic/gitbetter"* ]]
}

@test "git-merged: --help works outside a git repo" {
    TMP_OUTSIDE="$(mktemp -d)"
    cd "${TMP_OUTSIDE}"
    run "${GIT_MERGED_SH}" --help
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Usage:"* ]]
    rm -rf "${TMP_OUTSIDE}"
}

@test "git-merged: outside a git repo → fails with a clear error" {
    TMP_OUTSIDE="$(mktemp -d)"
    cd "${TMP_OUTSIDE}"
    run "${GIT_MERGED_SH}"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Not inside a git repository."* ]]
    rm -rf "${TMP_OUTSIDE}"
}

# ── Branch resolution & guards ──────────────────────────────

@test "git-merged: on main with no argument → refuses, nothing to clean up" {
    run bash -c "echo y | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"main"* ]]
    # Still on main, branch untouched.
    run git symbolic-ref --short HEAD
    [ "${output}" = "main" ]
}

@test "git-merged: explicit 'main' argument → refuses" {
    git switch -q -c feat/x
    run bash -c "echo y | '${GIT_MERGED_SH}' main"
    [ "${status}" -eq 1 ]
    run git symbolic-ref --short HEAD
    [ "${output}" = "feat/x" ]
}

@test "git-merged: unknown branch argument → fails without touching the repo" {
    run bash -c "echo y | '${GIT_MERGED_SH}' no-such-branch"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"no-such-branch"* ]]
    run git symbolic-ref --short HEAD
    [ "${output}" = "main" ]
}

@test "git-merged: detached HEAD with no argument → fails with a clear error" {
    git checkout -q --detach HEAD
    run bash -c "echo y | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"detached HEAD"* ]]
}

# ── Confirmation gate ───────────────────────────────────────

@test "git-merged: banner names the branch before doing anything" {
    setup_merged_branch
    run bash -c "echo n | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 0 ]
    BRANCH_LINE="$(printf '%s\n' "${output}" | grep 'Branch:')"
    [[ "${BRANCH_LINE}" == *"feat/done"* ]]
}

@test "git-merged: declining the confirmation leaves the branch alone" {
    setup_merged_branch
    run bash -c "echo n | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 0 ]
    # Branch still exists and we're still on it.
    run git show-ref --verify --quiet refs/heads/feat/done
    [ "${status}" -eq 0 ]
    run git symbolic-ref --short HEAD
    [ "${output}" = "feat/done" ]
}

# ── Cleanup flow ────────────────────────────────────────────

@test "git-merged: confirmed → switches to main, deletes the branch" {
    setup_merged_branch
    run bash -c "echo y | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 0 ]
    run git symbolic-ref --short HEAD
    [ "${output}" = "main" ]
    run git show-ref --verify --quiet refs/heads/feat/done
    [ "${status}" -ne 0 ]
}

@test "git-merged: confirmed → main is fast-forwarded to the merged code" {
    setup_merged_branch
    run bash -c "echo y | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 0 ]
    # The feature commit is reachable from main after the pull.
    run git merge-base --is-ancestor HEAD origin/main
    [ "${status}" -eq 0 ]
    [ -f work.txt ]
}

@test "git-merged: confirmed → writes a tombstone entry for the deleted branch" {
    setup_merged_branch
    run bash -c "echo y | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 0 ]
    TOMB="$(git rev-parse --git-dir)/gitbetter-deleted-branches"
    [ -f "${TOMB}" ]
    run grep -c "feat/done" "${TOMB}"
    [ "${output}" -ge 1 ]
}

@test "git-merged: branch argument cleans up a branch other than the current one" {
    setup_merged_branch
    git switch -q main
    run bash -c "echo y | '${GIT_MERGED_SH}' feat/done"
    [ "${status}" -eq 0 ]
    run git show-ref --verify --quiet refs/heads/feat/done
    [ "${status}" -ne 0 ]
    run git symbolic-ref --short HEAD
    [ "${output}" = "main" ]
}

@test "git-merged: tombstone written by git-merged is honored by git-push" {
    # The whole point of the tombstone: re-creating a cleaned-up branch
    # name later warns instead of silently reusing it.
    setup_merged_branch
    run bash -c "echo y | '${GIT_MERGED_SH}'"
    [ "${status}" -eq 0 ]
    echo "new work" > new.txt
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'msg' feat/done"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"cleaned up by gitbetter"* ]]
}
