# Console mode

Running Toolbox without the window, with the TOOLBOX_* environment variables.

## Headless mode

`iex` cannot take parameters, so the one-liner is configured with environment
variables instead:

| variable | effect |
|---|---|
| `TOOLBOX_PRESET` | run a preset by id or name, no GUI (`dev`, or `dev,gaming`); also one of your own |
| `TOOLBOX_APPS` | comma-separated app ids, on top of any preset |
| `TOOLBOX_TWEAKS` | comma-separated tweak ids |
| `TOOLBOX_SCRIPTS` | comma-separated script ids |
| `TOOLBOX_ACTION` | `install` (default), `uninstall` (reverses apps and tweaks) or `update` (apps only) |
| `TOOLBOX_REINSTALL` | `1` also installs apps that are already installed |
| `TOOLBOX_UPDATES` | `1` lists catalog apps with updates and changes nothing |
| `TOOLBOX_RETRY` | retry what failed in an operation, by id, or `last` |
| `TOOLBOX_IMPORT` | a list file, used like a preset |
| `TOOLBOX_EXPORT` | write the installed catalog apps to a new list file |
| `TOOLBOX_DRYRUN` | `1` logs what would happen and changes nothing |
| `TOOLBOX_LIST` | `1` prints every id and install state; `short` prints just the names |
| `TOOLBOX_HISTORY` | `1` lists the recorded operations |
| `TOOLBOX_RESTORE` | restore an operation by id, or `last` |
| `TOOLBOX_RESTORE_APPS` | `1` lets a restore also uninstall / reinstall apps |
| `TOOLBOX_BASE` | another copy of the same release -- a URL, or a folder |

With `uninstall`, an app goes before what it requires, in whatever order the ids
are given.

```powershell
# what is in here? (names only, instant - skips the install scan)
$env:TOOLBOX_LIST='short'; irm https://tools.you.dev | iex

# the same with ids and install state
$env:TOOLBOX_LIST='1'; irm https://tools.you.dev | iex

# set up a fresh machine and walk away
$env:TOOLBOX_PRESET='dev'; irm https://tools.you.dev | iex

# a couple of things, without touching the machine
$env:TOOLBOX_APPS='vscode,git'; $env:TOOLBOX_DRYRUN='1'; irm https://tools.you.dev | iex

# undo what a preset did
$env:TOOLBOX_PRESET='gaming'; $env:TOOLBOX_ACTION='uninstall'; irm https://tools.you.dev | iex
```

Setting any selection variable skips the window entirely -- the same worker runs
the same plan and logs to the console instead. Order is always apps, then
tweaks, then scripts, so a personal script can rely on the thing it configures
already being there.

Exit codes: `0` everything worked, `1` at least one task failed, `2` an id
matched nothing or the action was invalid. Invalid actions and combinations
abort the entire run. Apps that were skipped count as success.
IDs are deduplicated case-insensitively. A run also exits `1` when another
Toolbox operation is already running on the machine.

For history and restore: `0` listed, restored, or nothing left to restore; `1`
something could not be restored or the record is unreadable; `2` unknown id or no
operation for `last`. `TOOLBOX_RETRY` follows the same rules and also answers `2`
for the id of a restore. `TOOLBOX_EXPORT` answers `2` if the file exists (it is
never overwritten) and `1` if it cannot be written.

Variables that contradict each other are refused with exit code `2`, a message
that names them, and nothing done:

- `TOOLBOX_UPDATES`, `TOOLBOX_EXPORT`, `TOOLBOX_RESTORE` and `TOOLBOX_RETRY` each
  stand alone: not with one another, a preset, ids, a list or `TOOLBOX_ACTION`.
- `TOOLBOX_ACTION='update'` needs apps, a preset or a list, and does not take
  `TOOLBOX_TWEAKS` or `TOOLBOX_SCRIPTS`.
- `TOOLBOX_APPS='all'` is only for `update`.

`TOOLBOX_LIST` and `TOOLBOX_HISTORY` are the exception: they change nothing and
ignore the other variables, as they always have (history wins over the list).
Only a misspelt `TOOLBOX_ACTION` is refused there too. `TOOLBOX_REINSTALL`,
`TOOLBOX_RESTORE_APPS` and `TOOLBOX_DRYRUN` only modify a run, so they are
accepted everywhere.

Four details worth knowing:

- **Listing, history, the update list, export and dry runs never ask for
  elevation**, since none of them changes the system. Everything else relaunches elevated first.
- **The elevated relaunch re-emits your variables.** `Start-Process -Verb RunAs`
  goes through ShellExecute and the elevated child gets a fresh environment
  block, so nothing set in your shell would otherwise survive. Preflight rebuilds
  every `TOOLBOX_*` variable into the command the new process runs, as quoted
  text that cannot become code. A name with anything but letters, digits and `_`
  after `TOOLBOX_` is left out.
- **A relaunched headless run waits for a keypress** before closing -- otherwise
  the new console window would vanish and take the log with it. Already-elevated
  runs (an unattended `SetupComplete.cmd`, say) exit silently with a code.
- **PowerShell 7 hands over to Windows PowerShell 5.1** for everything except the
  catalog listing and dry runs of a selection. An already elevated console run, the
  history and a dry-run restore continue in the same console and return the same
  exit code, without a keypress. The window opens in a 5.1 process of its own.
  Antivirus software can refuse that hand-over for the one-liner ("Access is
  denied", exit code `1`, nothing changed); start it from `powershell.exe` then.
