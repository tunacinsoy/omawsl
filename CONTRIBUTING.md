# Contributing

`master` is what every `omawsl update` pulls, so merging is shipping. Nothing reaches `master` until its exact head commit has been tested on **both** a personal and a corporate machine. GitHub enforces this for everyone, admins and AI tools included.

## The flow

1. Work on a branch, push it, open a PR. The template adds the two sections below.
2. **Personal machine (automated).** From a checkout of the branch, with the head commit pushed:

   ```bash
   tests/machine/run
   ```

   This runs every check in `tests/machine/*.bats` against the real machine, inside a sandbox: a temporary copy of the commit, a throwaway `HOME`, no sudo, no Windows side. A before/after fingerprint fails the run if anything real changed. When all pass, it marks the commit `machine/personal` on GitHub. `--no-report` runs without marking.
3. **Corporate machine (by hand).** Work through the PR's `## Corporate machine` checklist on the corporate laptop. Tick each item as you go, and fill in `Tested commit:` with the commit you tested. The `corporate-checklist` check passes once every box is ticked and that commit is the PR's head.
4. Merge. Any new push, or a branch that has fallen behind `master`, means re-testing both machines. The checks only count for the exact commit that lands.

## Releases

Merging a PR makes a GitHub release when its title says it changes what users get. The `pr-title` check (`.github/scripts/release.sh`) holds every PR to this:

| Title starts with | Merging makes |
|---|---|
| `feat:` | a minor release: v1.2.0 → v1.3.0 |
| `fix:`, `perf:`, `revert:` | a patch release: v1.2.0 → v1.2.1 |
| a `!` before the colon, e.g. `feat!:` | a major release: v1.2.0 → v2.0.0 |
| `docs:`, `test:`, `chore:`, `ci:`, `refactor:`, `build:`, `style:` | no release |

An optional scope (`feat(herdr): ...`) and a leading series number (`[3/5] fix: ...`) are fine.

A PR that makes a release fills in the template's `## Release notes` section: what users get, in 1-4 short bullets. On merge, `.github/workflows/release.yml` tags the merge commit with the next `vX.Y.Z` and publishes it as `omawsl X.Y.Z`, with that section, word for word, as the notes. Releases run one at a time; if a release run ever fails or is cancelled, re-run it from the Actions tab and it releases that merge as the next version.

The `version` file isn't the release number: it's the timestamp of the newest migration, which `omawsl migrate` reads.

## Adding a feature

- **Machine checks:** add `tests/machine/<feature>.bats` for what the feature brings: real downloads, real binaries, real shell start-up. The runner's sandbox keeps them safe. A check never needs sudo, and anything it writes goes to the throwaway `HOME`.
- **Corporate items:** add them to the PR's checklist between `omawsl doctor` and the switch back. The corporate laptop isn't ours, so every item:
  - uses only omawsl's own commands (`omawsl ...`) and opening a new terminal;
  - never hand-edits VPN, proxy, `.bashrc`/`.profile` or other existing config;
  - needs no sudo, and no network access beyond what omawsl already does;
  - says **Do / Expect / Undo**.

## Windows stays Windows

omawsl is a solution for WSL, not for Windows: it **never starts a Windows program** from WSL. No `cmd.exe`, no `powershell.exe`, no Windows `code`. This holds for features, migrations, diagnostics and test steps alike.

- **Why:** on a corporate laptop, everything on the Windows side is managed by IT. A Linux process starting PowerShell looks like an attack to security tools, and anything IT has blocked there is IT's call, not something to work around.
- **Allowed:** writing color settings into the settings files of apps you already have installed (Windows Terminal, VS Code, Cursor), backed up first, and reading files under `/mnt/c` to find them.
- **Instead of running a Windows program:** do it inside Linux, or tell the user what to do on Windows themselves.

`tests/no_windows_programs_test.bats` fails if a script starts `cmd.exe` or PowerShell.

## The ruleset

`.github/rulesets/master.json` is the rule GitHub enforces on `master`:
- changes arrive only through PRs;
- both checks above, and `pr-title` (see Releases), are required on an up-to-date branch;
- there is no bypass.

It was applied once with:

```bash
gh api -X POST repos/tunacinsoy/omawsl/rulesets --input .github/rulesets/master.json
```

To change it, edit the JSON in a PR, then update the live ruleset by id: `gh api repos/tunacinsoy/omawsl/rulesets` lists it.

`corporate-checklist` is pinned to GitHub Actions (app id 15368), so a status posted by hand under that name doesn't count.

**Trust model:** GitHub can't know that a person really did a corporate step, only that the box is ticked. The gate stops accidental and automated merges, not deliberate false ticks.

**For people and AI tools alike:** Never edit the gate's own files (`.github/scripts/check-corporate-checklist.sh`, `.github/workflows/corporate-checklist.yml`, `.github/rulesets/master.json`, `tests/machine/run`) to get a red check to pass, and never post `machine/personal` or `corporate-checklist` by hand. A red check means a machine hasn't been tested yet. Test it, or ask the maintainer.
