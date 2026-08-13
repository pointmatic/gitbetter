# stories.md -- gitbetter (python)

This document breaks the `gitbetter` project into an ordered sequence of small, independently completable stories grouped into phases. Each story has a checklist of concrete tasks. Stories are organized by phase and reference modules defined in `tech-spec.md`.

Put **`vX.Y.Z` in the story title only when that story ships the package version bump** for that release. Doc-only or polish stories **omit the version from the title** (they share the release with the preceding code story, or use your project’s doc-release policy). **One semver bump per owning story** — extra tasks on the *same* story share that bump; see `project-essentials.md`. Semantic versioning applies to the package. Stories are marked with `[Planned]` initially and changed to `[Done]` when completed.

For a high-level concept (why), see [`concept.md`](concept.md). For requirements and behavior (what), see [`features.md`](features.md). For implementation details (how), see [`tech-spec.md`](tech-spec.md). For project-specific must-know facts, see [`project-essentials.md`](project-essentials.md) (`plan_phase` appends new facts per phase). For the workflow steps tailored to the current mode (cycle steps, approval gates, conventions), see [`docs/project-guide/go.md`](../project-guide/go.md) — re-read it whenever the mode changes or after context compaction.

---

## Version Cadence

Standard semantic versioning, with these conventions:

- **Every story belongs to a phase.** Bugfix stories included. No orphan stories.
- **Per-story bumping** (when a story owns its own release):
  - Bugfix or trivial change → **patch** (`vX.Y.Z+1`)
  - Feature or improvement → **minor** (`vX.Y+1.0`)
  - Breaking change → **major** (`vX+1.0.0`). Post-1.0 only, and only via the `plan_production_phase` mode, which negotiates with the developer about whether the breakage is substantively user-facing or technically-but-trivially breaking (example: a log-format change is technically breaking, but if logs aren't a core consumer capability, the developer may judge it minor or even patch).
- **Phase-bundling option:** a phase can run unversioned during work and ship a single release/tag at end-of-phase. Stories within the phase carry no version in their title; the phase's last story owns the bump (magnitude determined by the highest-impact change in the bundle).
- **No out-of-order implementation.** Story order in this file is the order of execution. If work order needs to change, **reorganize/renumber here first** — don't skip ahead and create version-number gaps.
- **Pre-1.0:** standard semver applies; version starts at `v0.1.0` (Story A.a).
- **Post-1.0:** every phase must go through `plan_production_phase` (the lighter `plan_phase` is pre-1.0 only). Major bumps only happen through that mode's negotiation step.

This is the authoritative cadence rule. **Do not extrapolate the bump magnitude from `pyproject.toml`'s current version** — re-read this section whenever you're about to assign a version to a story.

---

## Phase F: General Improvements

---

### Story F.a: v1.7.0 Add a `git-commit` - identical to `git-push` but doesn't push [Done]

GitHub actions get burned up on the free tier, and even on the paid Pro tier when pushing on every single commit. We need to economize on GitHub actions usage, and the things that CI catches can often be caught locally, and when not, it is not catastrophic to be a cleanup step at the end of a release. 

This new command will have the same functionality/flag(s)/params/subcommand(s) as `git-push`. 

- [x] Add the new command
- [x] Add tests for the new command
- [x] Bump version 1.6.3 → 1.7.0: `GITBETTER_VERSION` in `lib/ui.sh` + `--version` assertions in all `tests/*.bats`
- [x] Update documentation — every doc that enumerates the command set (`git-push` / `git-tag`) needs `git-commit` added:
  - [x] `README.md` (tagline, commands overview, new `git-commit` section, dev shellcheck list)
  - [x] `CHANGELOG.md` (v1.7.0 entry)
  - [x] `docs/specs/features.md` (Core Requirements list, Inputs tables, FR-5b added, FR-9 command lists, Acceptance Criteria)
  - [x] `docs/specs/tech-spec.md` (repo layout, meta-flag section, new `git-commit.sh` section, command table, Shared Flags, test layout, Homebrew formula snippet)
  - [x] `docs/specs/concept.md` (solution statement + in-scope list)
  - [x] `docs/specs/project-essentials.md` (command-script lists in the `lib/ui.sh` and `.sh`-extension sections)
  - [x] `.github/workflows/ci.yml` (shellcheck file list — config, not a doc, but the same enumeration)
  - **Out of repo:** the Homebrew formula in `pointmatic/homebrew-tap` must add `git-commit.sh` + `bin/git-commit` wrapper at release time, or the new command won't be installed.

---

### Story F.b: v1.7.1 Re-release to deliver `git-commit` via the automated pipeline [Done]

The v1.7.0 tarball already contains `git-commit.sh`, but the Homebrew formula's `install` block didn't list it, so users who installed/upgraded to 1.7.0 before the formula fix have a 1.7.0 with no `git-commit` — and `brew upgrade` will never offer them anything since the version is unchanged. The formula is now fixed (`homebrew-tap` commits `bec2df8` + `a804055`); a patch tag gives every user a clean upgrade path through the standard pipeline (tag → auto-bump PR → approve → `brew upgrade`).

- [x] `CHANGELOG.md`: `## [1.7.1]` entry (packaging/distribution fix; no functional code changes)
- [x] Bump version 1.7.0 → 1.7.1: `GITBETTER_VERSION` in `lib/ui.sh` + `--version` assertions in all `tests/*.bats`
- [x] shellcheck + `bats tests/` pass
- [x] Commit, tag `v1.7.1`, push tag → approve auto-bump PR on `homebrew-tap`

---

### Story-bundle F.c: Branch management (v1.8.0 release)

When working off main, let's add some improvements that make the UX more clear and helpful. 

> **v1.8.0 bundle (F.c.1 → F.c.3).** These three stories ship as one release. F.c.1 and F.c.2 run unversioned; F.c.3 owns the single bump and tag (minor — the bundle's highest-impact change is a new command).

---

### Story F.c.1: Show the branch name in the summary banner [Done]

When continuing on the current branch, the messaging is unnecessarily opaque on `git-push` and `git-commit`: "Branch: (current branch — direct push)" or "Branch: (current branch)".

Logically, it's simpler to leave off the branch name, but when working on a branch other than `main`, especially when it is locked/requires pull requests, seeing the branch name up front is better than committing and then rolling back on failure.

Target wording:
- `git-push` — `Branch:   <current_branch_name>  (current branch — direct push)`
- `git-commit` — `Branch:   <current_branch_name>  (current branch)`

The branch name takes the same `${M}` highlight the explicit-branch path already uses (`git-push.sh:143`, `git-commit.sh:147`); the parenthetical stays `${DIM}`.

**New-branch label.** Today the banner prints `(branch → PR workflow)` / `(branch workflow)` whether or not the branch exists — the only "new branch" signal is `Creating new branch X` at the switch step, several prompts later (`git-push.sh:187`, `git-commit.sh:192`). Branch existence is knowable at banner time via `git show-ref --verify --quiet refs/heads/<name>`, so the banner should say `(new branch → PR workflow)` / `(new branch)` when the ref is absent. This is a display-only lookup — it must not alter the existing tombstone/switch logic in Step 2.

- [x] `git-push.sh`: prepend `${CURRENT_BRANCH}` to the no-branch-arg banner line, keeping the `(current branch — direct push)` suffix
- [x] `git-commit.sh`: same, keeping the `(current branch)` suffix
- [x] Both scripts: `(new branch …)` parenthetical when the named branch has no local ref; existing wording when it does
- [x] Detached HEAD: banner degrades to `(detached HEAD)` rather than erroring — `git symbolic-ref --short HEAD` fails under `set -e`
- [x] `tests/git-push.bats` + `tests/git-commit.bats`: assert the branch name appears in the banner (no-arg path), and assert the new-vs-existing parenthetical on the branch-arg path
- [x] shellcheck + `bats tests/` pass
- [x] No version bump — bundled into v1.8.0 (see F.c.3)

**Implementation notes.** The two git primitives landed in `lib/ui.sh` (`current_branch_or_empty`, `local_branch_exists`) rather than being duplicated per script, alongside the existing `fetch_quiet_or_warn`; the wording stayed in each command since it differs between them. `git-commit`'s new-branch parenthetical reads `(new branch workflow)` — symmetrical with its existing `(branch workflow)` — rather than the bare `(new branch)` sketched above.

---

### Story F.c.2: `git-merged` — resume an aborted branch cleanup [Done]

Sometimes the developer forgets, or realizes after the fact, that they should not have hit enter on the cleanup prompt. `git-merged` picks up where the prompt aborted: switch to main, pull the merged code, delete the local branch.

This is the same sequence `git-push` runs behind its `Merge complete? Clean up (switch to main, pull, delete branch)?` prompt (`git-push.sh:398-412`), lifted into a standalone command so it can be run later.

**Interface** (confirmed as proposed):

```
git-merged [branch_name]        # defaults to the current branch
git-merged --help | --version
```

- Refuses to run when the resolved branch is `main` (nothing to clean up).
- Confirmation gate showing exactly what will happen before any git runs.
- Runs `git switch main` → `git fetch --prune` → `git pull --ff-only` → `git branch -D <branch>`, then appends the tombstone entry to `.git/gitbetter-deleted-branches` the same way `git-push` does.
- **Resolved:** the `gh pr view` merge check stays deferred in the Future section, as it has been since Story D.f. `git-merged` does not verify the merge; the confirmation gate warns that `-D` discards anything that never landed on main.

- [x] `git-merged.sh` — copyright/SPDX header, `set -euo pipefail`, sources `lib/ui.sh` via the `SCRIPT_DIR` + `pwd -P` pattern
- [x] Meta flags `--help` / `--version` handled before any git work, matching `git-commit.sh:56-60`
- [x] Cleanup sequence + tombstone write, reusing `git-push.sh`'s behavior exactly
- [x] `main`-branch guard and clean abort path (`confirm` vs `ask_yn` — see `project-essentials.md`)
- [x] `gitbetter.sh`: add `git-merged` to the `Commands:` block and the "Run \`…\` --help" line
- [x] `tests/git-merged.bats` — new test file following the existing bats layout
- [x] shellcheck + `bats tests/` pass
- [x] No version bump — bundled into v1.8.0 (see F.c.3)

**Implementation notes.** The tombstone helpers moved from duplicated copies in `git-push.sh` and `git-commit.sh` into `lib/ui.sh` (`tombstone_init`, `tombstone_lookup`, `tombstone_remove`, `tombstone_record`) — a third copy for `git-merged` would have violated the "helpers live in `lib/ui.sh` only" rule in `project-essentials.md`. Both commands now call `tombstone_init` and `git-push` records via `tombstone_record`; behavior is unchanged and the existing tombstone tests cover it.

Guards beyond the story text: an unknown branch name and a detached HEAD with no argument both fail before any git mutation. Cleanup targets `main` by name, matching `git-push.sh`'s existing hardcoded assumption.

---

### Story F.c.3: v1.8.0 Documentation, version bump, and release [Done]

Ships the F-1 bundle. Every doc that enumerates the command set (`git-push` / `git-commit` / `git-tag`) needs `git-merged` added — the same enumeration F.a had to chase, plus the banner-wording change from F.c.1.

- [x] Bump version 1.7.1 → 1.8.0: `GITBETTER_VERSION` in `lib/ui.sh` + `--version` assertions in all `tests/*.bats`
- [x] `CHANGELOG.md`: `## [1.8.0]` entry covering F.c.1 + F.c.2
- [x] `README.md` (tagline, commands overview, new `git-merged` section, dev shellcheck list)
- [x] `docs/specs/features.md` (Core Requirements list, Inputs tables, new FR-5c for `git-merged`, FR-9 command lists, Acceptance Criteria)
- [x] `docs/specs/tech-spec.md` (repo layout, meta-flag section, new `git-merged.sh` section, command table, Shared Flags, test layout, Homebrew formula snippet)
- [x] `docs/specs/concept.md` (solution statement + in-scope list)
- [x] `docs/specs/project-essentials.md` (command-script lists in the `lib/ui.sh` and `.sh`-extension sections)
- [x] `.github/workflows/ci.yml` (shellcheck file list — config, not a doc, but the same enumeration)
- [x] `docs/specs/env-dependencies-repo_gitbetter.md` — not in the original list; its three shellcheck invocations were already stale from F.a (missing `git-commit.sh`) and now list all five scripts
- [x] shellcheck + `bats tests/` pass
- [ ] Commit, tag `v1.8.0`, push tag → approve auto-bump PR on `homebrew-tap` — **developer's step**
  - **Out of repo:** the Homebrew formula in `pointmatic/homebrew-tap` must add `git-merged.sh` + a `bin/git-merged` wrapper at release time, or the new command won't be installed. F.b exists because this step was missed for `git-commit` — do not let the tag go out ahead of the formula fix.

---

## Future

<!--
This section captures items intentionally deferred from the active phases above:
- Stories not yet planned in detail
- Phases beyond the current scope
- Project-level out-of-scope items
The `archive_stories` mode preserves this section verbatim when archiving stories.md.
-->

- Additional gitbetter commands (e.g., `git-sync`, `git-cleanup`)
- Homebrew formula creation (initial formula in `pointmatic/homebrew-tap` repo)
- Shell completion scripts (bash-completion, zsh)
- `man` pages for each command

**Out of scope (Story D.f: v1.3.0):**

- **Auto-detect PR merge status via `gh pr view`**: when the GitHub CLI is available, call `gh pr view <branch> --json state -q .state`; if `MERGED`, default the cleanup prompt to **y**. Pure UX upgrade, doesn't change the flag or prompt shape. Added to Future section.
