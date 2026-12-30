# Catalog

How to add apps, tweaks, scripts, presets, icons and Slovak texts to the catalog.

In this file:

- [Adding things](#adding-things)
- [An app](#an-app)
- [Already-installed detection](#already-installed-detection)
- [Debloat entries](#debloat-entries)
- [A tweak](#a-tweak)
- [A script](#a-script)
- [Risk, restart, states and reversible](#risk-restart-states-and-reversible)
- [Slovak texts](#slovak-texts)
- [App icons](#app-icons)
- [A preset](#a-preset)

## Adding things

### An app

Drop it into any file under `catalog/apps/` (or make a new file -- every `.json`
in the folder is merged):

```json
{
  "id": "obsidian",
  "name": "Obsidian",
  "category": "Notes",
  "description": "Markdown notes",
  "install": [
    { "type": "winget", "id": "Obsidian.Obsidian" },
    { "type": "choco",  "id": "obsidian" }
  ]
}
```

`install` is a fallback chain, tried top to bottom until one works, so the choco
line only runs if winget failed. `uninstall` is optional -- without it the same
ids are reused for removal. A new `category` string creates a new group in the
GUI by itself.

Install step types:

| type | fields | notes |
|---|---|---|
| `winget` | `id`, `args` | bootstraps App Installer if winget is missing |
| `choco` | `id`, `args` | installs Chocolatey on first use |
| `scoop` | `id`, `args` | per-user; installed with `-RunAsAdmin` |
| `download` | `url`, `args`, `file` | .msi/.exe/.msix/.zip, silent switches applied |
| `script` | `path` | runs a payload, for anything the above cannot express |
| `appx` | `id` | **uninstall only** - preinstalled Store apps, wildcards allowed |

Deleting an app is deleting its JSON object. Nothing else references it except
presets, and the build warns about presets pointing at ids that no longer exist.

`"requires": ["winfsp"]` names apps (by id) that must be there first. Installing
the app adds the missing ones in front of it; if one fails, the apps that need it
are not attempted. Uninstalling a required app warns when an installed app needs
it. When the plan uninstalls both and the app that needs it cannot be uninstalled,
the required one is kept (see [The run](using.md#the-run)). `build.ps1` fails on unknown
ids, self references and cycles.

`"fix": "install-wsl"` names a script (by id) that may help when the app fails to
install. It is only offered, never run. `build.ps1` fails on an unknown one.

### Already-installed detection

The Apps page shows the installed version and the state of every app, and the
**Installed** and **Not installed** chips filter by it. The headless listing
marks installed apps with `*`.

It is one pass over Add/Remove Programs (both HKLM hives plus HKCU) taken after
the window is up, so startup stays instant, and repeated after every install so
the markers never go stale.

When the list of Store apps cannot be read, an app with `appx` that is not found
another way is **Unknown**, not absent: it is in neither chip, a planned removal of
it stays, the Overview says why, and the listing marks it with `?`. The next scan
that reads the list settles it.

Matching is on the **whole** catalog name, which is why `Git` does not report
itself installed just because `GitHub Desktop` is there. When that is not enough,
add a `detect` block:

```json
"detect": { "name": "^Node" }
"detect": { "command": "wt" }
"detect": { "path": "%ProgramFiles%/Foo/foo.exe" }
"detect": { "appx": "Microsoft.WindowsTerminal" }
```

| key | use it when |
|---|---|
| `name` | the ARP display name differs from your catalog name (`Node.js LTS` vs `Node.js`) |
| `command` | the app is only identifiable by something on `PATH` |
| `path` | a known install location is the only reliable signal |
| `appx` | MSIX/Store packages, which never appear in Add/Remove Programs |

`appx` costs roughly 300 ms per entry because it queries the Appx stack, so use
it only where nothing else works. The other three are free.

**Install skips what detection finds**, so a `detect` rule that matches too much
keeps an app from being installed. **Reinstall** (`TOOLBOX_REINSTALL='1'`) runs
the installer regardless, with `--force` for winget and Chocolatey, which would
otherwise only look for an upgrade. When detection cannot tell, the app is
installed.

### Debloat entries

Preinstalled Store apps never appear in Add/Remove Programs, so they need the
`appx` type. They live in the `Debloat` category as removal-only entries -- an
`uninstall` chain and a `detect` block, no `install`:

```json
{
  "id": "bloat-bing",
  "name": "Bing News, Weather and Search",
  "category": "Debloat",
  "detect": { "appx": "Microsoft.BingNews" },
  "uninstall": [ { "type": "appx", "id": "Microsoft.Bing*" } ]
}
```

The wildcard matters: `uninstall` is a fallback chain that stops at the first
success, so one step with `Microsoft.Bing*` removes News, Weather and Search,
whereas three separate steps would remove only the first. Removal also drops the
*provisioned* copy, so a new user profile does not get the app back.

Reinstalling means the Microsoft Store -- selecting a debloat entry and pressing
Install logs a message saying so rather than failing silently.

**Not included on purpose:** OEM software. On an ASUS machine, Armoury Crate and
the AURA services drive fan curves, RGB and hotkeys; removing them wholesale
breaks hardware behaviour. Uninstall those by hand once you know what each does.

### A tweak

```json
{
  "id": "disable-startup-sound",
  "name": "Disable the startup sound",
  "category": "Appearance",
  "registry": [
    { "path": "HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Policies\\System",
      "name": "DisableStartupSound", "type": "DWord", "value": 1 }
  ]
}
```

Also available on a tweak: `services`
(`[{ "name": "DiagTrack", "startup": "Disabled" }]`), `tasks` (scheduled task
paths to disable), and `apply` / `undo` payload paths for anything else.

For state that only a payload can change, add `"capture": ["powerplan"]` or
`"capture": ["hibernation"]`. Toolbox records that state itself and restores it;
the `undo` payload then only covers machines that have no backup.

**Undo works without you writing it.** Before a tweak touches anything, the
previous value of every key, service, task and captured state is written to
`C:\ProgramData\Toolbox\backups\<id>.json`. "Undo selected" restores from that
file and deletes values that did not exist before. Only the first apply is
recorded, so re-applying never overwrites the pristine original.

Backslashes in JSON must be doubled. If an editor eats them, run
`.\tools\normalize-catalog.ps1` -- it fixes every file and is safe to re-run.

### A script

```json
{
  "id": "my-dev-setup",
  "name": "My dev environment bootstrap",
  "category": "Personal",
  "run": "payloads/my-dev-setup.ps1"
}
```

Throw on failure. Use Invoke-CheckedCli to reject unexpected exit codes.
Payloads run inside the worker runspace, so `Write-Log`, `Invoke-Cli`,
`Get-WingetPath` and friends are available:

```powershell
Write-Log '  doing the thing' 'dim'
Invoke-CheckedCli -FilePath 'git' -Arguments 'clone https://github.com/me/dotfiles' | Out-Null
Write-Log '  done' 'ok'
```

`payloads/my-dev-setup.ps1` is already stubbed with git identity, an SSH key and
folder creation -- edit that rather than starting from scratch.

### Risk, restart, states and reversible

Tweaks and scripts describe what they change with a few fields. `build.ps1`
refuses an entry without them.

| field | on | values |
|---|---|---|
| `risk` | tweaks, scripts | `low`, `advanced`, `high` |
| `restart` | tweaks, scripts | `no`, `explorer` (restarts the shell), `signout`, `yes` |
| `states` | tweaks | `{ "off": "Hidden", "on": "Visible" }`, the two words for the state |
| `reversible` | scripts | `no`, `partly`, `unneeded` (nothing to undo) |

```json
"risk": "low", "restart": "explorer", "states": { "off": "Hidden", "on": "Visible" }
```

Slovak goes into `sk` next to the English: `"sk": { "states": { "off": "Skryté", "on": "Viditeľné" } }`.
A tweak needs both words in both languages.

Toolbox works out whether a tweak is **on**, **off** or **partly** by reading what
it would set: its registry values, services and scheduled tasks. A service or task
that this Windows does not have is ignored. A tweak with nothing to check has no
state at all. Payload-only tweaks say what to look for:

```json
"detect": { "hibernation": false }
"detect": { "powerplan": ["e9a42b02-d5df-448d-aa00-03f14749eb61"] }
```

The check only reads, so it also works without administrator rights.

### Slovak texts

An entry can carry its Slovak text in an `sk` block, placed after `description`
(or after `category` when there is no description): `{ "description": "..." }`
for an app, and `{ "name": "...", "description": "..." }` for a tweak or a
script. Apps keep their brand names, so they get no `name`. The window shows the
block when the language is Slovak and the English fields otherwise; an entry
without the block simply stays English. The window's own labels live in
`catalog/texts/sk.json`, keyed by the English text, with `"one|many"` keys for
plural forms as three strings. `build.ps1` refuses a malformed `sk` block or
texts file, but a missing translation is not an error.

### App icons

An app can show a logo: put a PNG at `catalog/icons/<app id>.png`, for example
`catalog/icons/git.png` for `"id": "git"`. Make it 64 x 64 and at most 24 KB. An
app without one shows its initials instead; once it is installed, the window
shows the icon of the program on that PC, which is read from there and never
downloaded, saved or distributed. `build.ps1` refuses a file whose name
is not an app id, a file that is not a PNG, and one over 24 KB.

### A preset

`catalog/presets.json` maps a name to lists of ids. Adding one on the **Presets** page
puts what is not in place yet into the plan and opens it, so you can adjust it before
anything runs. The optional `icon` is a name from `src/69-Icons.ps1`; the build refuses
any other.
