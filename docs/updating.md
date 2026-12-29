# Updating what omawsl installed

`omawsl update` pulls the latest omawsl, runs any pending migrations, then shows one list of the
tools and languages that are outdated. Nothing in the list is ticked, and only what you tick is
updated: a new release can be compromised, so each update is your choice. Packages from `apt`
are updated with `apt`.

## The list

```
omawsl: 10 up to date (8 tools, 2 languages).
Pick what to update:
  • Zellij           0.43.1 → 0.44.0
  • Antigravity CLI  1.4.0 → latest unknown
  • Python           3.13.1 → 3.14.2
```

- `x` or Tab ticks a row, Enter confirms. Enter with nothing ticked, or Esc, updates nothing.
- What's already current is only counted; `omawsl doctor` shows the installed versions. If nothing is outdated, there's no list.
- `latest unknown` means the latest version couldn't be looked up, for example because GitHub
  didn't answer. Antigravity CLI publishes no version to check, so it always says this. Ticking
  the row installs the latest release.
- Without a terminal (in a script), nothing is updated: it prints which updates are waiting.

## omawsl itself

Run `omawsl update`. This is always the first thing it does: `git pull` inside your omawsl
checkout, then pending migrations.

Working on omawsl itself? `omawsl update --ref <branch>` switches a machine to a branch to
test it before merging - see [`testing-changes.md`](testing-changes.md).

## Language runtimes

Ruby, Node.js, Go, PHP, Python, Elixir, Rust, Java - all managed by [mise](https://mise.jdx.dev).
The ones you installed through omawsl are in the `omawsl update` list, and each one you tick
gets `mise upgrade <language>`. Good to know:

- If you pinned a version in mise's global config (e.g. `python = "3.13"`), the list only offers
  updates within it.
- `omawsl install language <name>` never updates: a language you already have keeps its version.
  If you installed it with mise yourself, that command adds it to the list.
- Elixir runs on Erlang, which has its own row.
- Ticking Ruby also installs the latest Rails, because gems belong to one Ruby version. Other
  packages you installed globally with `gem`, `npm` or `pip` have to be reinstalled after an
  upgrade.

Codex CLI, GitHub Copilot CLI and Neovim's `tree-sitter` each run on one exact Node.js version
that omawsl keeps in mise, whether or not you chose Node.js. Updating mise doesn't affect them.
Codex and Copilot move to the current LTS version when you update them from the list. Which
version that is comes from mise, so if a new Copilot needs a newer Node.js than it gets, run
`mise self-update`, delete `~/.local/bin/copilot` and run `omawsl install editor gh-copilot`.

**Don't run `mise prune`** if you have any of these: mise sees that Node.js as unused, and
deletes it along with them. To get one back, delete its file in `~/.local/bin` and run
`omawsl install editor <codex, gh-copilot or neovim>`.

Terraform is apt-managed, not mise. Run `sudo apt upgrade` yourself.

## Cloud CLIs

Azure CLI and GCP CLI - both apt-managed. Run `sudo apt upgrade` yourself, or re-run `omawsl
install cloud <name>` (e.g. `omawsl install cloud azure`), which re-installs the latest package
the same way the first install did. AWS CLI has no native updater of its own - see "The rest"
below.

## System packages

Everything installed via `apt` - fzf, ripgrep, bat, eza, zoxide, Docker Engine, Neovim,
LazyGit, and the rest of the always-on terminal tool set. Run `sudo apt upgrade` like you would
for anything else on the system.

**Windows-side GUI apps** (VS Code, Cursor) aren't touched by omawsl at all, ever - they run
their own update lifecycle on Windows (VS Code's built-in updater, Cursor's own auto-update),
the same way omawsl never auto-installs them in the first place.

## The rest

Ten tools have no update command of their own - no apt package, no mise tool, nothing to
run yourself. `omawsl update` checks each one that's currently installed against its real
latest release, and puts the outdated ones in the list:

- Zellij
- LazyDocker
- Starship
- opencode
- Claude Code CLI
- Codex CLI
- Antigravity CLI
- GitHub Copilot CLI
- AWS CLI
- Herdr

Updating Herdr while it's running also moves your session to the new version
(`herdr server live-handoff`). Your panes and agents keep running. If that step fails,
`omawsl update` prints the exact command to finish it yourself. Until then the old Herdr
server keeps running, and can misbehave (Alt shortcuts stopped working once).
