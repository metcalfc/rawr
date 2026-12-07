<p align="center">
  <img src="assets/rawr-logo.png" alt="Rawr" width="220">
</p>

# Rawr

Files, GitHub and exe.dev VMs in the [Rex](https://www.superlogical.com/rex) command palette. Press a key, filter a list, pick what to do.

Rawr is a few Lua [actions](https://www.superlogical.com/rex/docs/customize/actions) for your Rex config. They run commands with `rex.exec`, ask with [`rex.ui.pick`](https://www.superlogical.com/rex/docs/customize/custom-ui), and open what you chose in a new tab. There is nothing to build and nothing running in the background.

| Key | Action | Pick | Then |
|---|---|---|---|
| ⌥⌘1 | `files_open` | Any file in the repository | Edit, view, or open with the system app |
| ⌥⌘2 | `github_pick` | An open pull request or issue | Open in browser, read with comments; for a PR also check out, watch checks, show diff |
| ⌥⌘3 | `exedev_pick` | An exe.dev VM | SSH in a new tab, or open its website, Shelley or web terminal |
| ⌥⌘4 | `files_changes` | A changed file (staged, worktree, untracked) | Diff, edit, view |

The files and GitHub actions work on the Git repository of the focused terminal.

## Install

```sh
git clone https://github.com/metcalfc/rawr
cd rawr
./install.sh
```

`install.sh` symlinks `lua/*.lua` into your Rex config directory (`~/.config/rex`, or next to `$REX_CONFIG`) and prints the lines to add to `init.lua`:

```lua
require("files")
require("github")
require("exedev")
rex.bind("cmd+alt+1", "files_open")
rex.bind("cmd+alt+2", "github_pick")
rex.bind("cmd+alt+3", "exedev_pick")
rex.bind("cmd+alt+4", "files_changes")
```

Then run `rex config reload`. Use `./install.sh --copy` to copy instead of link. Bind other keys if you like; every action is also in the palette.

### Requirements

- Rex with prompts in the palette (control API revision 17 or later)
- `git`; `gh`, signed in, for the GitHub action; `ssh` access to exe.dev for the VM action
- `$EDITOR` and `$PAGER` from your login shell are used for editing and viewing

## Run without the palette

Every action takes its answers as arguments, so scripts can skip the prompts:

```sh
rex do exedev_pick vm=my-vm action=ssh
rex do github_pick number=42 action=checkout
rex do files_changes path=README.md action=diff
```

## Notes

- **Which directory.** The actions use the directory your shell reports with OSC 7. If it doesn't, they fall back to asking `lsof` where the terminal's shell is, which works for a shell prompt but not for a program that hides it. Turning on OSC 7 in your shell makes this reliable.
- **Big repositories.** A palette list holds 2,000 items, so `files_open` shows the first 2,000 files and says so.
- **Checkout** refuses when the worktree has uncommitted changes, and runs `gh pr checkout` in a tab so you can see it.
- **exe.dev** honours `EXE_HOST` and `EXE_SSH_KEY` from the Rex server's environment.

## Earlier versions

Up to [v0.3.0](https://github.com/metcalfc/rawr/releases/tag/v0.3.0), Rawr was a set of Go programs (`ghrawr`, `filerawr`, `exerawr`, `rawr`) that ran in native resource panes, plus the `rawrkit` library. They are still available from that tag.

## Artwork

See [docs/BRANDING.md](docs/BRANDING.md).
