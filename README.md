# gitbetter

[![License](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)

Streamline repetitive git workflows — commit, push, tag, and clean up merged branches — into single, interactive commands.

## Install

```bash
brew install pointmatic/tap/gitbetter
```

## Commands

Quick overview:

```bash
gitbetter            # list all commands
gitbetter --help     # same as above
gitbetter --version  # print version and homepage
```

Every command supports `--help` and `--version`:

```bash
git-push --help
git-commit --help
git-merged --help
git-tag --version
```

### git-push

Stage, commit, push, and optionally clean up a branch — all in one command.

```bash
git-push "commit message"                # stage, commit, push to current branch
git-push "commit message" feature-xyz    # switch to branch, push, offer PR cleanup
git-push --amend "updated message"       # amend last commit, force-push safely
git-push "wip" feature-xyz --keep        # push without prompting for branch cleanup
```

Every step is previewed and confirmed before execution. Pre-commit hook changes are detected and can be folded back in automatically.

Before staging, `git-push` does a read-only `git fetch` against the upstream and warns if the remote has new commits you haven't seen. It never auto-pulls — you decide whether to rebase or push anyway.

After pushing from a non-`main` branch, `git-push` shows the Actions and Compare URLs and asks a single question: *"Merge complete? Clean up (switch to main, pull, delete branch)?"*. The default is **no** (keep the branch). Pass `--keep` (or `-k`) to skip the prompt entirely — handy for multi-commit feature branches.

If the push is rejected, `git-push` offers three explicit recovery options:

1. **Retry with `--force-with-lease`** — safe force push; fixes divergence from earlier history rewrites.
2. **Roll back commit** — undoes the commit (`git reset --soft HEAD~1`) so your changes stay staged, ready to retry with a branch name.
3. **Abort** — leave everything as-is and resolve manually.

The default is **Roll back** when the remote rejects with a branch-protection error (e.g. `GH006`) or when you're pushing to `main` without a `branch_name`; otherwise the default is **Abort**. Amend mode (`--amend`) bypasses the menu and auto-uses `--force-with-lease`.

If the repo contains a `.project-guide.yml` marker at its root, `git-push` automatically excludes `docs/project-guide/` from every `git add -A` and prints a one-line note under the **Staging** banner explaining the exclusion. The marker is the [`project-guide`](https://github.com/pointmatic/project-guide) tool's own root-level config file; the directory it manages is operational/dev material that shouldn't be committed alongside source. Repos without the marker behave exactly as before.

When the cleanup flow deletes a branch, `git-push` records a tombstone entry in `.git/gitbetter-deleted-branches`. If you later try to create a new branch with the same name (`git-push "msg" feat/x`), the script warns you and asks for confirmation — defaulting to abort — so you don't accidentally reuse the name of a retired branch and start it from a stale point.

### git-commit

Identical to `git-push` — same flags, params, and interactive flow — but **never pushes**. The commit stays local, so no GitHub Actions minutes are burned on every commit. Push in batches later with `git-push` when you're ready.

```bash
git-commit "commit message"                # stage, commit locally — no push
git-commit "commit message" feature-xyz    # switch to branch, commit locally
git-commit --amend "updated message"       # amend last commit, no force-push
git-commit "wip" feature-xyz --keep        # interface parity with git-push
```

The remote divergence check still runs, but is advisory only ("Commit anyway?"). There is no push-rejection recovery menu (nothing is pushed) and no branch cleanup prompt (cleanup requires a pushed, merged branch).

### git-merged

Clean up a merged branch: switch to `main`, pull, and delete the branch.

```bash
git-merged                  # clean up the branch you're on
git-merged feature-xyz      # clean up a branch from anywhere
```

This is the same cleanup `git-push` offers behind its *"Merge complete?"* prompt, available as a standalone command — for when you declined that prompt, or when the PR merged long after your last push. It runs `git switch main`, `git fetch --prune`, `git pull --ff-only`, and `git branch -D <branch>`, and records the same tombstone entry, so a later `git-push "msg" feature-xyz` still warns you before reusing the retired name.

`git-merged` does **not** verify that the branch was actually merged — it deletes the local branch with `-D` after a single confirmation. The prompt says so. Anything on the branch that never landed on `main` is gone.

### git-tag

Validate a semver tag, show the latest tag for context, and push to origin.

```bash
git-tag v1.0.0              # validate, create, and push tag
git-tag v1.0.0 main         # push tag to specific branch
git-tag v2.1.1 --prefix npm # create and push npm-v2.1.1
git-tag v1.0.0 main --prefix ios
git-tag --delete v1.0.0     # delete the tag locally and on origin
git-tag --delete v2.1.1 --prefix npm
```

Tags are validated against `vX.Y.Z` format. The most recent tag is displayed (sorted numerically, not lexicographically) so you always know where you are. Before creating the tag, `git-tag` probes `origin` and refuses to proceed if the tag already exists remotely — no silent overwrites.

Use `--prefix NAME` in monorepos or multi-artifact projects to namespace tags by component (e.g., `npm-v2.1.1`, `ios-v1.0.0`, `backend-v3.2.0`). The separator is always `-`; the prefix value must match `[a-zA-Z0-9][a-zA-Z0-9._-]*`. When `--prefix` is set, the "Latest" display filters to the same prefix family so you see relevant version history only.

Use `--delete` to remove a tag that went out by mistake. `git-tag` looks for the tag locally and on `origin`, reports where it found it, and asks before deleting — the prompt defaults to **no**. Whatever exists is deleted: both copies, or just the one. The remote tag goes first, so if `origin` rejects the deletion your local tag is still there and you can re-run. If `origin` can't be reached, the report says the remote could not be checked (rather than "not found") and only the local tag is offered. `--delete` works with `--prefix` and takes no branch name.

## Requirements

- Bash ≥ 4.0
- Git ≥ 2.30
- macOS or Linux

## Development

Run the test suite locally:

```bash
shellcheck gitbetter.sh git-push.sh git-commit.sh git-merged.sh git-tag.sh lib/ui.sh
bats tests/
```

BATS can be installed via Homebrew: `brew install bats-core`. Helper libraries `bats-support` and `bats-assert` are cloned into `tests/test_helper/` by the CI workflow; install them locally the same way if you want to run the full suite offline.

## Changelog

See [CHANGELOG.md](CHANGELOG.md) for release history.

## For Maintainers

### Homebrew formula auto-bump

Pushing a tag matching `v*` triggers `.github/workflows/update-homebrew.yml`, which updates the `gitbetter` formula in `pointmatic/homebrew-tap` via [`dawidd6/action-homebrew-bump-formula`](https://github.com/dawidd6/action-homebrew-bump-formula).

**Required repository secret:** `HOMEBREW_TAP_TOKEN` — a GitHub personal access token (fine-grained or classic) with `contents: write` permission on `pointmatic/homebrew-tap`. Set it under **Settings → Secrets and variables → Actions**.

## License

[Apache-2.0](LICENSE) — Copyright (c) 2026 Pointmatic
