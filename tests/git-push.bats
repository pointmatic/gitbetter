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

# ── Argument parsing ────────────────────────────────────────

@test "git-push: missing commit message prints usage and exits 1" {
    run "${GIT_PUSH_SH}"
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"Usage:"* ]]
    [[ "${output}" == *"git-push"* ]]
}

# ── Meta flags ──────────────────────────────────────────────

@test "git-push: --help prints full help and exits 0" {
    run "${GIT_PUSH_SH}" --help
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Usage:"* ]]
    [[ "${output}" == *"Examples:"* ]]
    [[ "${output}" == *"--amend"* ]]
    [[ "${output}" == *"--keep"* ]]
    [[ "${output}" == *"-k"* ]]
    [[ "${output}" == *"Homepage:"* ]]
}

@test "git-push: --version prints version and homepage, exits 0" {
    run "${GIT_PUSH_SH}" --version
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"gitbetter git-push v1.7.1"* ]]
    [[ "${output}" == *"https://github.com/pointmatic/gitbetter"* ]]
}

@test "git-push: --help works outside a git repo" {
    TMP_OUTSIDE="$(mktemp -d)"
    cd "${TMP_OUTSIDE}"
    run "${GIT_PUSH_SH}" --help
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Usage:"* ]]
    rm -rf "${TMP_OUTSIDE}"
}

# ── Remote-awareness (D.e) ──────────────────────────────────

@test "git-push: no upstream → no remote check, no prompt mentioned" {
    # Fresh repo with no remote at all — existing behavior preserved.
    run bash -c "echo n | '${GIT_PUSH_SH}' 'msg'"
    [ "${status}" -eq 0 ]
    [[ "${output}" != *"Remote Check"* ]]
    [[ "${output}" != *"Push anyway?"* ]]
}

@test "git-push: remote ahead → warn + divergence prompt; answering no aborts" {
    # Note: bash's `read -rp` only prints the prompt to a TTY, not to a
    # piped stdin — so we match the warning text and the abort message
    # rather than the literal "Push anyway?" prompt.
    setup_bare_remote
    git push -q -u origin main
    make_remote_ahead
    # y at "Does this look right?", n at "Push anyway?"
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'local change'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Remote Check"* ]]
    [[ "${output}" == *"new commit"* ]]
    [[ "${output}" == *"Aborted."* ]]
}

@test "git-push --amend: remote ahead → amend-specific warning appears" {
    setup_bare_remote
    git push -q -u origin main
    make_remote_ahead
    # Make a local change so there's something to amend
    echo "tweak" > tweak.txt
    git add -A
    git commit -q --amend --no-edit
    # y at "Does this look right?", n at "Push anyway?"
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' --amend 'amended msg'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Amend + remote-ahead"* ]]
    [[ "${output}" == *"Aborted."* ]]
}

@test "git-push: remote up to date → 'Up to date' or 'ready to push' message, no prompt" {
    setup_bare_remote
    git push -q -u origin main
    # Abort at the stage-confirm prompt (first confirm AFTER the remote check)
    # Inputs: y (last commit), n (stage all changes)
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'msg'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Remote Check"* ]]
    [[ "${output}" != *"Push anyway?"* ]]
    [[ "${output}" == *"Up to date with"* || "${output}" == *"ready to push"* ]]
}

# ── Commit message sanitization ─────────────────────────────

@test "git-push: commit message — backticks stripped" {
    # Abort at the first confirm prompt so no commit is made.
    run bash -c "echo n | '${GIT_PUSH_SH}' 'hello \`evil\` world'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"hello evil world"* ]]
    [[ "${output}" != *'`evil`'* ]]
}

@test "git-push: commit message — double quotes converted to single" {
    run bash -c "echo n | '${GIT_PUSH_SH}' 'say \"hi\" there'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"say 'hi' there"* ]]
}

@test "git-push: empty message after sanitization fails with error" {
    # A message of only backticks becomes empty after sanitization.
    run "${GIT_PUSH_SH}" '```'
    [ "${status}" -eq 1 ]
    [[ "${output}" == *"empty"* ]]
}

# ── --amend flag ────────────────────────────────────────────

@test "git-push: --amend flag parsed correctly (Mode: amend shown)" {
    run bash -c "echo n | '${GIT_PUSH_SH}' --amend 'amended message'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"amend"* ]]
    [[ "${output}" == *"amended message"* ]]
}

@test "git-push: without --amend, Mode: amend NOT shown" {
    run bash -c "echo n | '${GIT_PUSH_SH}' 'regular message'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"regular message"* ]]
    # "Mode:" line only appears when amend is on
    [[ "${output}" != *"Mode:"* ]]
}

# ── Positional args (message, branch) ───────────────────────

@test "git-push: positional args — message and branch parsed correctly" {
    run bash -c "echo n | '${GIT_PUSH_SH}' 'feat: add thing' feature-xyz"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"feat: add thing"* ]]
    [[ "${output}" == *"feature-xyz"* ]]
    [[ "${output}" == *"Branch:"* ]]
}

@test "git-push: --amend with message and branch — all three parsed" {
    run bash -c "echo n | '${GIT_PUSH_SH}' --amend 'fix: patch' bugfix"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"fix: patch"* ]]
    [[ "${output}" == *"bugfix"* ]]
    [[ "${output}" == *"amend"* ]]
}

# ── Summary-banner branch line (F.c.1) ──────────────────────
#
# The banner line still carries ANSI color codes, so these tests grep
# the "Branch:" line out of the output and match substrings within it
# rather than against the whole transcript — that keeps the assertion
# anchored to the banner and immune to the same words appearing in a
# later step.

@test "git-push: no branch arg → banner names the current branch, keeps direct-push suffix" {
    git switch -q -c feat/banner-name
    run bash -c "echo n | '${GIT_PUSH_SH}' 'msg'"
    [ "${status}" -eq 0 ]
    BRANCH_LINE="$(printf '%s\n' "${output}" | grep 'Branch:')"
    [[ "${BRANCH_LINE}" == *"feat/banner-name"* ]]
    [[ "${BRANCH_LINE}" == *"(current branch"* ]]
    [[ "${BRANCH_LINE}" == *"direct push)"* ]]
}

@test "git-push: branch arg with no local ref → banner labels it a new branch" {
    run bash -c "echo n | '${GIT_PUSH_SH}' 'msg' brand-new-branch"
    [ "${status}" -eq 0 ]
    BRANCH_LINE="$(printf '%s\n' "${output}" | grep 'Branch:')"
    [[ "${BRANCH_LINE}" == *"brand-new-branch"* ]]
    [[ "${BRANCH_LINE}" == *"new branch"* ]]
}

@test "git-push: branch arg with existing local ref → banner does not say new branch" {
    git branch already-here
    run bash -c "echo n | '${GIT_PUSH_SH}' 'msg' already-here"
    [ "${status}" -eq 0 ]
    BRANCH_LINE="$(printf '%s\n' "${output}" | grep 'Branch:')"
    [[ "${BRANCH_LINE}" == *"already-here"* ]]
    [[ "${BRANCH_LINE}" == *"PR workflow)"* ]]
    [[ "${BRANCH_LINE}" != *"new branch"* ]]
}

@test "git-push: detached HEAD → banner degrades to (detached HEAD) without erroring" {
    git checkout -q --detach HEAD
    run bash -c "echo n | '${GIT_PUSH_SH}' 'msg'"
    [ "${status}" -eq 0 ]
    BRANCH_LINE="$(printf '%s\n' "${output}" | grep 'Branch:')"
    [[ "${BRANCH_LINE}" == *"detached HEAD"* ]]
}

# ── Branch Workflow (D.f) ───────────────────────────────────

@test "git-push --keep: on non-main branch, no cleanup prompt; branch kept" {
    # Full push flow on a feature branch with --keep.
    # Inputs: y (last commit confirm), y (stage confirm), y (commit confirm)
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    echo "work" > work.txt
    run bash -c "printf 'y\ny\ny\n' | '${GIT_PUSH_SH}' --keep 'wip' feat/x"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Branch Workflow"* ]]
    [[ "${output}" == *"Keeping"* ]]
    [[ "${output}" == *"Next push will continue"* ]]
    [[ "${output}" != *"Merge complete?"* ]]
    [[ "${output}" != *"Cleanup"* ]]
    # Branch still exists, HEAD still on it
    run git symbolic-ref --short HEAD
    [ "${output}" = "feat/x" ]
    run git branch --list feat/x
    [[ "${output}" == *"feat/x"* ]]
}

@test "git-push: on non-main branch, answer N at cleanup prompt → branch kept" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    echo "work" > work.txt
    # 4 prompts: last-commit (y), stage (y), commit (y), cleanup (N via Enter)
    run bash -c "printf 'y\ny\ny\n\n' | '${GIT_PUSH_SH}' 'wip' feat/y"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Branch Workflow"* ]]
    [[ "${output}" == *"Keeping"* ]]
    [[ "${output}" != *"Cleanup"* ]]
    run git symbolic-ref --short HEAD
    [ "${output}" = "feat/y" ]
    run git branch --list feat/y
    [[ "${output}" == *"feat/y"* ]]
}

# ── Push rejection 3-option recovery (E.b) ──────────────────

@test "git-push on main, protected rejection: choose 2 → roll back commit" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    block_pushes_to_remote "remote: error: GH006: Protected branch update failed"
    PRE_COUNT="$(git rev-list --count HEAD)"
    echo "work" > work.txt
    # 4 prompts: continue (y), stage (y), commit (y), choice (2 = rollback)
    run bash -c "printf 'y\ny\ny\n2\n' | '${GIT_PUSH_SH}' 'feat: thing'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"blocked by branch protection"* ]]
    [[ "${output}" == *"Commit rolled back"* ]]
    [[ "${output}" == *"Your message:"* ]]
    [[ "${output}" == *"Retry with:"* ]]
    [[ "${output}" == *"feat: thing"* ]]
    POST_COUNT="$(git rev-list --count HEAD)"
    [ "${PRE_COUNT}" = "${POST_COUNT}" ]
    # Changes should still be in the index
    run git diff --cached --name-only
    [[ "${output}" == *"work.txt"* ]]
}

@test "git-push on main, protected rejection: Enter (default) selects roll back" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    block_pushes_to_remote "remote: error: GH006: Protected branch update failed"
    PRE_COUNT="$(git rev-list --count HEAD)"
    echo "work" > work.txt
    # 4th input is empty (Enter) → default 2 under protection
    run bash -c "printf 'y\ny\ny\n\n' | '${GIT_PUSH_SH}' 'feat: thing'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Commit rolled back"* ]]
    POST_COUNT="$(git rev-list --count HEAD)"
    [ "${PRE_COUNT}" = "${POST_COUNT}" ]
}

@test "git-push on feature branch, generic rejection: Enter (default) aborts" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    block_pushes_to_remote "remote: error: pre-receive hook declined"
    echo "work" > work.txt
    # On a feature branch, default is 3 (abort), not 2 (rollback)
    run bash -c "printf 'y\ny\ny\n\n' | '${GIT_PUSH_SH}' 'msg' feat/x"
    [ "${status}" -ne 0 ]
    [[ "${output}" == *"Push was rejected"* ]]
    [[ "${output}" == *"Push failed"* ]]
    [[ "${output}" != *"blocked by branch protection"* ]]
    [[ "${output}" != *"Commit rolled back"* ]]
}

@test "git-push on feature branch, generic rejection: choose 2 → roll back" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    block_pushes_to_remote "remote: error: pre-receive hook declined"
    git switch -q -c feat/y
    PRE_COUNT="$(git rev-list --count HEAD)"
    echo "work" > work.txt
    run bash -c "printf 'y\ny\ny\n2\n' | '${GIT_PUSH_SH}' 'msg'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Commit rolled back"* ]]
    POST_COUNT="$(git rev-list --count HEAD)"
    [ "${PRE_COUNT}" = "${POST_COUNT}" ]
}

@test "git-push --amend rejection: no menu, no roll-back option" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    block_pushes_to_remote "remote: error: pre-receive hook declined"
    echo "work" > work.txt
    # Amend path: no prompt, auto force-with-lease, fails on hook rejection.
    # Inputs: continue (y), stage (y), commit (y) — then push fails directly.
    run bash -c "printf 'y\ny\ny\n' | '${GIT_PUSH_SH}' --amend 'amended msg'"
    [ "${status}" -ne 0 ]
    [[ "${output}" != *"Roll back"* ]]
    [[ "${output}" != *"1) Retry"* ]]
    [[ "${output}" != *"What now?"* ]]
    [[ "${output}" == *"Force-push failed"* ]]
}

# ── Project-Guide pathspec exclusion (E.d) ──────────────────

@test "git-push: .project-guide.yml present → docs/project-guide excluded from commit" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    # Marker + a file under the excluded dir + an unrelated change.
    : > .project-guide.yml
    mkdir -p docs/project-guide
    echo "internal artifact" > docs/project-guide/foo.md
    echo "keep me" > keep.txt
    # 3 prompts: last-commit (y), stage (y), commit (y). On main with no
    # remote rejection the push succeeds and we skip the branch-workflow
    # section entirely.
    run bash -c "printf 'y\ny\ny\n' | '${GIT_PUSH_SH}' 'feat: thing'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Excluding"* ]]
    [[ "${output}" == *"docs/project-guide"* ]]
    [[ "${output}" == *".project-guide.yml detected"* ]]
    # Committed tree contains keep.txt + .project-guide.yml, NOT docs/project-guide/foo.md.
    run git ls-tree -r --name-only HEAD
    [[ "${output}" == *"keep.txt"* ]]
    [[ "${output}" == *".project-guide.yml"* ]]
    [[ "${output}" != *"docs/project-guide/foo.md"* ]]
    # File is still on disk, just not staged/committed.
    [ -f docs/project-guide/foo.md ]
}

@test "git-push: no .project-guide.yml → docs/project-guide IS committed (existing behavior)" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    # No marker file — same directory should be staged normally.
    mkdir -p docs/project-guide
    echo "artifact" > docs/project-guide/foo.md
    run bash -c "printf 'y\ny\ny\n' | '${GIT_PUSH_SH}' 'feat: thing'"
    [ "${status}" -eq 0 ]
    [[ "${output}" != *"Excluding"* ]]
    run git ls-tree -r --name-only HEAD
    [[ "${output}" == *"docs/project-guide/foo.md"* ]]
}

@test "git-push: status --short displays hide docs/project-guide entries when marker is present" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    : > .project-guide.yml
    mkdir -p docs/project-guide
    echo "internal artifact" > docs/project-guide/foo.md
    echo "real change" > work.txt
    # Abort at the stage prompt so we exercise the Working Tree status display
    # without running the full commit flow.
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'msg'"
    [ "${status}" -eq 0 ]
    # Neither porcelain shape (untracked '?? ' or modified ' M') for the
    # excluded path should appear in the output.
    [[ "${output}" != *"?? docs/project-guide"* ]]
    [[ "${output}" != *" M docs/project-guide"* ]]
    [[ "${output}" != *"M  docs/project-guide"* ]]
    # The unrelated real change must still be shown.
    [[ "${output}" == *"work.txt"* ]]
}

@test "git-push: project-guide changes do NOT trigger post-commit dirty-tree warning" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    : > .project-guide.yml
    mkdir -p docs/project-guide
    echo "internal artifact" > docs/project-guide/foo.md
    echo "real change" > work.txt
    run bash -c "printf 'y\ny\ny\n' | '${GIT_PUSH_SH}' 'feat: thing'"
    [ "${status}" -eq 0 ]
    [[ "${output}" != *"still dirty after commit"* ]]
    [[ "${output}" != *"Fold these changes into the commit"* ]]
}

@test "git-push: exclusion works when run from a subdirectory" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    : > .project-guide.yml
    mkdir -p docs/project-guide src
    echo "internal" > docs/project-guide/foo.md
    echo "real code" > src/app.txt
    # Run git-push from src/ — marker detection must use repo root, not cwd.
    cd src
    run bash -c "printf 'y\ny\ny\n' | '${GIT_PUSH_SH}' 'feat: subdir push'"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Excluding"* ]]
    cd ..
    run git ls-tree -r --name-only HEAD
    [[ "${output}" == *"src/app.txt"* ]]
    [[ "${output}" != *"docs/project-guide/foo.md"* ]]
}

@test "git-push: on non-main branch, answer y at cleanup → switch main, delete branch" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    echo "work" > work.txt
    # 4 prompts: last-commit (y), stage (y), commit (y), cleanup (y)
    run bash -c "printf 'y\ny\ny\ny\n' | '${GIT_PUSH_SH}' 'wip' feat/z"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"Cleanup"* ]]
    [[ "${output}" == *"deleted"* ]]
    # Back on main
    run git symbolic-ref --short HEAD
    [ "${output}" = "main" ]
    # Branch gone
    run git branch --list feat/z
    [ -z "${output}" ]
}

# ── Cleanup tombstone + resurrection guard (E.e) ────────────

@test "git-push: cleanup writes tombstone entry for deleted branch" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    echo "work" > work.txt
    # Push + cleanup-yes on feat/tomb-w
    run bash -c "printf 'y\ny\ny\ny\n' | '${GIT_PUSH_SH}' 'wip' feat/tomb-w"
    [ "${status}" -eq 0 ]
    TOMB="$(git rev-parse --git-dir)/gitbetter-deleted-branches"
    [ -f "${TOMB}" ]
    run cat "${TOMB}"
    [[ "${output}" == "feat/tomb-w"$'\t'* ]]
}

@test "git-push: tombstoned branch name triggers prompt; N aborts and skips creation" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    # Seed the tombstone directly (no cleanup needed for this test).
    TOMB="$(git rev-parse --git-dir)/gitbetter-deleted-branches"
    printf 'feat/old\t2026-01-01\n' > "${TOMB}"
    echo "work" > work.txt
    # Prompts in order: last-commit confirm (y), resurrection guard (n → abort).
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'msg' feat/old"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"cleaned up by gitbetter on"* ]]
    [[ "${output}" == *"2026-01-01"* ]]
    [[ "${output}" == *"Aborted."* ]]
    # Branch was NOT created.
    run git branch --list feat/old
    [ -z "${output}" ]
    # Tombstone entry still present (we didn't confirm).
    run cat "${TOMB}"
    [[ "${output}" == *"feat/old"* ]]
}

@test "git-push: tombstoned branch + Y at guard → branch created, tombstone cleared" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    TOMB="$(git rev-parse --git-dir)/gitbetter-deleted-branches"
    printf 'feat/old\t2026-01-01\nfeat/other\t2026-02-02\n' > "${TOMB}"
    echo "work" > work.txt
    # 5 prompts: resurrection (y), last-commit (y), stage (y), commit (y), cleanup (n via Enter)
    run bash -c "printf 'y\ny\ny\ny\n\n' | '${GIT_PUSH_SH}' 'msg' feat/old"
    [ "${status}" -eq 0 ]
    [[ "${output}" == *"cleaned up by gitbetter on"* ]]
    [[ "${output}" == *"2026-01-01"* ]]
    # Branch created
    run git branch --list feat/old
    [[ "${output}" == *"feat/old"* ]]
    # Tombstone no longer mentions feat/old, but unrelated entry survives
    run cat "${TOMB}"
    [[ "${output}" != *"feat/old"* ]]
    [[ "${output}" == *"feat/other"* ]]
}

@test "git-push: no tombstone file → new branch creation is silent (no guard)" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    echo "work" > work.txt
    # No tombstone. Stop at first stage confirm to keep test short.
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'msg' feat/fresh"
    [ "${status}" -eq 0 ]
    [[ "${output}" != *"cleaned up by gitbetter"* ]]
}

@test "git-push: tombstone hit but branch already exists locally → no guard" {
    setup_bare_remote
    echo "remote.git/" > .gitignore && git add -A && git commit -q -m "ignore bare"
    git push -q -u origin main
    git switch -q -c feat/exists
    git switch -q main
    # Seed a (stale) tombstone for a branch that exists locally
    TOMB="$(git rev-parse --git-dir)/gitbetter-deleted-branches"
    printf 'feat/exists\t2026-01-01\n' > "${TOMB}"
    echo "work" > work.txt
    # Stop at first stage confirm; the guard should NOT have fired.
    run bash -c "printf 'y\nn\n' | '${GIT_PUSH_SH}' 'msg' feat/exists"
    [ "${status}" -eq 0 ]
    [[ "${output}" != *"cleaned up by gitbetter"* ]]
    [[ "${output}" == *"exists — switching"* ]]
}
