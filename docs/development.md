# Development

How the code is laid out, how to change the window and the tools, how to test, and notes for the owner.

## Layout

```
catalog/            the part you actually edit -- one JSON file per category
  apps/             *.json, each an array of app entries
  tweaks/           *.json, registry / service / scheduled-task changes
  scripts/          *.json, one-off things to run
  presets.json      named bundles ("Dev machine", "Gaming rig", ...)
payloads/           .ps1 files that catalog entries pull in for anything complex
src/                the GUI itself, concatenated in filename order at build time
dist/               generated -- one build, or one release
keys/               public half of the release signing key
server/             Caddy + docker compose, and the toolbox-release script
tools/              release signing and checking, tests, offline preview
.github/workflows/  ci, release, rollback, monitor
```

On the server:

```
/srv/toolbox/
  bin/              toolbox-release, release-key.pem
  dist/             what the web server serves
    r/<version>/    one complete release, never changed once written
    r/current       the active version
    toolbox.ps1, manifest.json, <preset>/toolbox.ps1   copies of the active one
  state/            lock and activation log
  tmp/              uploads being checked
```

## Editing the GUI

`src/*.ps1` is concatenated in filename order into one file, so the numbering is
the load order:

| file | what it does |
|---|---|
| `00-Preflight.ps1` | run mode, elevation, STA and 5.1 relaunch, folder permissions, global paths |
| `10-Log.ps1` | the synchronized state shared with the worker |
| `12-Settings.ps1` | the window's saved settings |
| `13-Text.ps1` | window texts and their translation |
| `20-Util.ps1` | http fetch and content hash check, process runner, JSON helpers |
| `30-Manifest.ps1` | catalog fetch and category grouping |
| `32-Offline.ps1` | the saved copy of a release: where, how it is checked and written |
| `35-Installed.ps1` | local application inventory |
| `40-Providers.ps1` | winget / choco / scoop / direct download |
| `45-Snapshot.ps1` | local scheduled release and file hashes |
| `50-Actions.ps1` | app install + uninstall |
| `55-Tweaks.ps1` | registry, services, tasks, power state, apply and undo |
| `52-Apps.ps1` | updates and requirements between apps |
| `57-History.ps1` | operation journal, restore and retry |
| `58-Lists.ps1` | import and export of own lists, the file of own presets, status of a preset |
| `59-Plan.ps1` | the change plan: steps, requirements, conflicts, presets |
| `60-Worker.ps1` | the background runspace |
| `61-Failures.ps1` | why a step failed, the live steps and the summary of a run |
| `62-Backups.ps1` | what can be gone back to: tweak backups, restore points, saved files |
| `65-Updates.ps1` | the window's background update query |
| `69-Icons.ps1` | icon and logo path data |
| `70-Styles.ps1` | control templates |
| `70-Xaml.ps1` | window layout |
| `72-Theme.ps1` | the dark and light palettes |
| `74-Language.ps1` | translating the window in place |
| `80-Gui.ps1` | rendering the catalog, wiring buttons |
| `81-Frame.ps1` | title bar, sidebar, status bar and settings |
| `81-Settings.ps1` | settings of installs, history and the log |
| `82-Lists.ps1` | the lists of apps, tweaks and scripts |
| `82-LocalIcons.ps1` | icons of installed programs, for apps without a catalog icon |
| `83-Detail.ps1` | the app detail panel and its background queries |
| `84-Plan.ps1` | the plan page, the plan check, the bar and the start of a run |
| `85-Run.ps1` | the page of a run: progress, result, restart, closing the window meanwhile |
| `86-History.ps1` | the History page, and the records it shares with Backups |
| `87-Backups.ps1` | the Backups page: lists, restore panel, deleting |
| `88-Overview.ps1` | the Overview page: numbers, what needs attention, this PC, last runs |
| `88-Presets.ps1` | the Presets page: cards, contents panel, the editor of own presets |
| `89-Offline.ps1` | connection banner, the window without a catalog, saving the copy |
| `89-Search.ps1` | search everywhere: index, results, the layer over the window |
| `90-Headless.ps1` | the no-window renderer and id resolution |
| `99-Main.ps1` | entry point |

Installing happens in a second STA runspace, so the window never goes white. The
worker never touches a WPF object -- it pushes log lines into a concurrent queue
and a 150 ms `DispatcherTimer` on the UI thread drains it.

The files around it:

| file | what it does |
|---|---|
| `build.ps1` | builds `dist/`; `-Release -Version x.y.z` makes an unsigned release |
| `deploy.ps1` | build, sign, publish, list, rollback, activate from this PC |
| `server/toolbox-release` | accepts and activates releases on the server |
| `tools/release-lib.ps1` | release format, hashes, signatures (5.1 and pwsh) |
| `tools/new-release-key.ps1` | creates the signing key once |
| `tools/sign-release.ps1` | writes `SHA256SUMS.sig` |
| `tools/verify-release.ps1` | checks a release folder or the live site |
| `tools/start-verified.ps1` | runs Toolbox only after verification |
| `tools/release-tests.ps1`, `tools/server-release-tests.sh` | their tests |
| `tools/check-winget-ids.ps1` | checks that every winget id of the catalog exists (network, slow) |
| `tools/check-workflows.py` | YAML and expression checks for the workflows |

Adding a package manager means writing `Install-ViaX` / `Uninstall-ViaX` in
`40-Providers.ps1`, adding the type to the switch in `50-Actions.ps1`, and
listing the new function names in `$WorkerFunctions` in `60-Worker.ps1` -- that
array is what gets injected into the worker runspace.

## Testing before you deploy

```powershell
.\build.ps1
powershell -NoProfile -STA -File .\tools\smoke-test.ps1
```

The suite checks the UI, catalog, worker, built headless entry point and the
release tools. Its groups (`core`, `listing`, `headless`, `regression`,
`history`, `history-front`, `backups`, `release`, `offline`, `apps`, `apps-front`,
`apps-headless`, `apps-lists`, `plan`, `run`, `texts`, `window`, `window-lists`,
`window-plan`, `window-run`, `window-history`, `presets`, `overview`,
`settings`, `search`)
run two at a time at below normal priority, so the computer stays usable;
`-MaxParallel 4` is faster and heavier. Run a single one with `-Group history`.
It reads the installed application inventory and uses disposable HKCU keys for
registry round trips. The history tests use temporary data folders. The
regression tests also cover failed commands,
cancellation, backups and scheduled copies. Services, package changes, system
cleanup and power plans are simulated, and winget is replaced by stand-ins, one
of them a small program built for the test. The release tests use throwaway keys, a
web server on localhost (in the `offline` group one that fails on demand) and
`openssl` from Git for Windows. No SSH connection is needed.

The server script has tests of its own (Git Bash or Linux, needs Python to build
hostile archives). CI runs both suites and `shellcheck` on every push:

```bash
bash tools/server-release-tests.sh
```

To see the whole catalog without touching the server at all:

```powershell
.\tools\catalog.ps1          # names only, grouped - about 25 lines
.\tools\catalog.ps1 -Full    # ids, categories and install state
```

To exercise the true one-liner path, serve `dist\` locally from an **elevated**
prompt:

```powershell
.\build.ps1 -BaseUrl http://localhost:8080
.\tools\serve.ps1
irm http://localhost:8080 | iex
```

## Testing on a clean VM

The server does not have to be up. `TOOLBOX_BASE` takes a folder as well as a
URL, so copying `dist\` into the VM is enough. The copy must be the same build as
the script, otherwise the hash check stops it:

```powershell
$env:TOOLBOX_BASE='C:\toolbox-dist'
$env:TOOLBOX_PRESET='minimal'
powershell -NoProfile -ExecutionPolicy Bypass -File C:\toolbox-dist\toolbox.ps1
```

Once the server is live, test the real thing:

```powershell
$env:TOOLBOX_PRESET='dev'; irm https://tools.you.dev | iex
```

Take a VM snapshot first and roll back between runs -- that is the Home-edition
equivalent of Windows Sandbox, which needs Pro.

## Notes

- Run the "Create a system restore point" script before applying tweaks on a
  machine you care about.
- Logs land in `C:\ProgramData\Toolbox\toolbox-<date>.log`.
- Re-running an install is harmless: installed apps are skipped.
- Cancel finishes the task in flight and then stops -- it does not kill an
  installer mid-write.
