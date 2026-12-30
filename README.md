# Toolbox

A personal, WinUtil-style installer for Windows, served from your own Linux box.

```powershell
irm https://tools.romansafranko.com | iex
```

That downloads one PowerShell file, relaunches itself elevated, pulls your
catalog as JSON, and opens a GUI. Put things in the plan, run it, walk away.

The window opens with the **Overview**: how many catalog apps, updates, active tweaks
and backups there are, what needs attention, the hardware and the last runs. See
[The Overview](#the-overview).

The other pages have one list each. **Apps** has a table with filter chips (all,
installed, not installed, favourites, preinstalled), a category, sortable columns
and, per ticked app, only the actions that fit: install, update, uninstall.
Every row has a button for its one main action.
Clicking a name opens a panel with the same actions for that app, a favourite
star, and where it comes from. **System tweaks** shows for every entry what it is
set to now, its risk, whether it can be undone and whether a restart is needed;
a row opens into its id and the exact registry values, services, tasks and
scripts.
**Scripts** has the same rows. Nothing is ticked when the window opens, and
**Presets and lists** on the Apps page opens the presets, imports a list or exports
what is ticked. **Presets** shows ready-made sets with what of them is missing on this
PC, and holds [your own](#your-own-presets).

None of these buttons runs anything. They fill the **change plan**: the bar at the
bottom counts it, **Review plan** opens it, and one button there runs it, apps
first, then tweaks, then scripts. See [The change plan](#the-change-plan).

> **Always include `https://` in the one-liner.** PowerShell 5.1 -- the one on a
> fresh Windows box -- is built on .NET's `HttpWebRequest`, which refuses to
> follow a redirect that changes scheme. A bare `irm tools.example.com` resolves
> to `http://`, hits Caddy's HTTP-to-HTTPS redirect, and dies with
> "(308) Permanent Redirect". PowerShell 7 follows it fine, which is exactly why
> it is easy to miss.


Nothing is compiled and nothing is installed on the Windows side -- the GUI is
WPF, which ships with Windows. The only thing on the server is a static file
directory behind Caddy.

## Upgrading to 2.0.0

Set `version` in your private `toolbox.config.json` to `2.0.0` and publish. The
server needs no change. History from 1.2 on stays readable and restorable, and the
console modes work as before.

The window is new:

* **Nothing runs at once any more.** Every button fills one [change plan](#the-change-plan),
  which shows risk, reversibility and restarts, finds conflicts and creates a restore
  point first.
* **[The run](#the-run)** shows every step, and afterwards why something failed and what
  to try.
* **[Overview](#the-overview)**, **Presets** with [your own](#your-own-presets),
  **[Backups](#backups)** and a History that says what can still be undone, down to
  single tweaks.
* **Ctrl+K** [searches everywhere](#search-everywhere). Slovak and English, dark and
  light, and more settings.
* It [keeps working without internet](#without-internet) from a checked copy of the
  release.

Behaviour that changed, also in the console:

* **Reinstall really reinstalls**: winget and Chocolatey are called with `--force`.
  Before, they only looked for an upgrade and reported success.
* **Installers cannot close Toolbox** in the middle of a run. For the time of a run it
  sets the Windows Installer policy `DisableAutomaticApplicationShutdown`; an installer
  may ask for a restart instead of closing a program.
* **"Flush DNS + reset network stack"** no longer counts as failed because of the one
  value that Windows protects.
* Payloads and the catalog come from the saved copy when the server does not answer.

## Upgrading to 1.4.0

Set `version` in your private `toolbox.config.json` to `1.4.0` and publish. The
server needs no change. History from 1.2 and 1.3 stays readable and restorable.

Behaviour that changed:

* **Install skips apps that are already installed.** Tick **Reinstall** or set
  `TOOLBOX_REINSTALL='1'` to run their installers anyway. A scheduled re-apply
  registered with 1.4 therefore no longer upgrades them as a side effect; use
  **Updates** for that.
* **Install adds what an app requires** (SSHFS-Win brings WinFsp).
* `dbeaver` has the new winget id `DBeaver.DBeaver.Community`, and `git` and
  `python3` have stricter detection, so that `Git LFS` or Python 3.14 do not
  count as them.

New: **Updates**, **Retry failed**, the restart notice, **Own lists**, the
presets Privacy, Office PC, Laptop and Technician, and the apps LibreOffice,
Thunderbird, SumatraPDF, CPU-Z and CrystalDiskMark.

## Upgrading to 1.3.0

Releases are now versioned, signed and published by GitHub (or `deploy.ps1`),
see **Releases**. Do these once, in this order:

1. Set `version` in your private `toolbox.config.json` to `1.3.0`.
2. Create the signing key and commit the public half (**Releases**, *First setup*).
3. Install the server script and the public key (**Server setup**). Until then
   nothing can be published; the old files keep being served.
4. Publish `1.3.0`, by tag or with `.\deploy.ps1`.

* `toolbox.ps1` now carries the hash of the catalog and of every payload and
  refuses anything else. After changing either, publish a new version.
* `build.sh` is gone: it could not produce these releases.
* `deploy.ps1` no longer copies files with `scp`. Removed presets are retired by
  the server script; the root `payloads/` folder of 1.2 stays for sessions that
  were already open.
* Scheduled re-apply copies made by 1.1 and 1.2 keep working as they are.
  Register again to move them to 1.3.0.

## Upgrading to 1.2.0

Update the version in your private `toolbox.config.json`, rebuild and deploy.

* Every run is now recorded and can be restored, see **History and restore**.
  Runs made by 1.0 and 1.1 are not in the history; **Undo selected** still works
  for them from their backup files.
* The first elevated run locks down `%ProgramData%\Toolbox`: owner
  Administrators, full control for SYSTEM and Administrators, read only for
  everybody else. History files that are already there at that point could have
  been planted by any user, so they are renamed to `*.untrusted-*` and not listed.
  Backups from 1.0 and 1.1 cannot be told apart from planted ones and stay usable.
* Started from PowerShell 7, Toolbox now continues in Windows PowerShell 5.1.
* The Ultimate Performance and hibernation tweaks now record the previous state,
  so Undo returns to it instead of assuming one. A power plan recorded by 1.1 is
  still the one Undo returns to.

## Upgrading to 1.1.0

Update the version in your private `toolbox.config.json` before rebuilding.
The example targets `tools.example.com` and must be customized before deployment.

* The optional **Schedule a monthly re-apply** action now saves a local release
  under `%ProgramFiles%\Toolbox\Reapply`. It checks SHA-256 hashes before each
  run. Registration still requires a trusted source. Hashes detect subsequent
  changes to the saved files and do not authenticate the publisher. Package
  managers can still use the network. Re-register after upgrading to replace the
  old `Toolbox re-apply` task. Existing tasks keep their old commands until then.
* **Clean temp folders** only removes loose files older than seven days in the
  local user and Windows Temp directories. It skips subfolders and links.
* **Undo** keeps the backup if a restore step fails. Older task backups have
  no original enabled flag, so those tasks stay unchanged with a warning.
  Previous versions did not record the prior context menu or power plan.
  Toolbox cannot reconstruct those values retrospectively.
* `deploy.ps1` moves obsolete preset shortcuts and payloads referenced by the
  previous manifest to `$HOME/.toolbox-retired/` on the host. It leaves
  unrelated files alone and publishes the manifest last.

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

## Setup

```powershell
git clone <this repo> toolbox
cd toolbox
copy toolbox.config.example.json toolbox.config.json   # then set baseUrl
.\build.ps1
powershell -NoProfile -STA -File .\tools\preview.ps1   # look at it, no deploy
.\deploy.ps1                                           # build, sign, publish
```

Two files are yours and are gitignored, each with an `.example` beside it:
`toolbox.config.json` (your domain and deploy target) and `server/.env` (the
domain Caddy serves).

Before using it as your own, edit `payloads/my-dev-setup.ps1` -- it ships with a
placeholder git identity and refuses to configure git until you change it.

Your host goes in `toolbox.config.json`:

```json
{
  "baseUrl": "https://tools.example.com",
  "version": "2.0.0",
  "deploy": { "host": "you@your-server", "path": "/srv/toolbox/dist" }
}
```

`baseUrl` is baked into the built script, so the GUI knows where to fetch the
catalog and payloads from. Change it, rebuild, redeploy. GitHub builds do not
see this file: they use the repository variable `BASE_URL`.

## Server setup

On the Linux box:

```bash
git clone <this repo> /srv/toolbox && cd /srv/toolbox
cp server/.env.example server/.env      # set TOOLBOX_DOMAIN
mkdir -p dist bin
cd server && docker compose up -d
```

Then the release script and the public key (`keys/release.pub.pem`, after you
created and committed it). Run these again when either changes:

```bash
install -m 755 server/toolbox-release bin/toolbox-release
install -m 644 keys/release.pub.pem bin/release-key.pem
```

It needs bash, GNU tar, openssl, flock, find and diff. The account that
publishes must be able to write `/srv/toolbox` (`dist`, `state`, `tmp`),
including files an earlier `scp` left there. Caddy and the compose file need no
change. `deploy.path` stays `/srv/toolbox/dist`, and the script expects its
default root, `/srv/toolbox`.

For GitHub give it a key of its own that can do nothing else, in
`~/.ssh/authorized_keys` (one line):

```
restrict,command="/srv/toolbox/bin/toolbox-release --ssh" ssh-ed25519 AAAA... toolbox-github
```

That key can run `publish <id>`, `activate <id>`, `rollback` and `list`.

Point an A record at the box. Caddy gets the certificate itself. The Caddyfile
maps `/` to `toolbox.ps1` and forces `text/plain`, which is what makes the bare
`irm https://tools.example.com | iex` work.

### Keeping it private

The repository and the releases are public here. If your catalog must not be,
bind Caddy to a Tailscale / WireGuard address, or add a
`@home remote_ip 1.2.3.4` matcher in the Caddyfile. Basic auth technically works
but breaks the one-liner, since `irm` would need credentials passed in.

## Releases

A release is one folder: `RELEASE` (the version), `toolbox.ps1`,
`manifest.json`, `payloads/`, the preset scripts, `SHA256SUMS` and
`SHA256SUMS.sig` (RSA 3072, SHA-256). The server accepts it only when the
signature and every file check out, keeps the newest ten, and switches between
them file by file. A running `toolbox.ps1` reads content only from
`<baseUrl>/r/<its version>/`, so it never mixes two releases, also in the middle
of an activation.

Versions look like `1.3.0` or `1.3.0-rc.1`. There is no staging: a pre-release
goes live like any other.

### Publishing

```powershell
git tag v2.0.0
git push origin v2.0.0
```

The tag must be on `main`. GitHub tests, builds, then waits: **approve the
`production` deployment**. After that it signs, publishes, checks the live site
and creates a GitHub release with a zip, `SHA256SUMS` and the signature.

A version can be published once. To retry after a failure use *Re-run failed
jobs*, which keeps the built files; a new build of the same version differs
(timestamps) and is refused, so pick the next version instead.

From your PC, without GitHub:

```powershell
.\deploy.ps1                 # version from toolbox.config.json
.\deploy.ps1 -SkipBuild      # send the same dist\ again after a failed upload
.\deploy.ps1 -List
```

### Rolling back

Run the **rollback** workflow (empty id = the previously active release, needs
approval), or `.\deploy.ps1 -Rollback` / `.\deploy.ps1 -Activate 1.3.0`.
Rolling back twice goes two releases back.

### What the signature protects, and what it does not

It protects against a half-updated or damaged server, mixed versions, a changed
catalog or payload, and a stolen deploy SSH key: that key can publish only what
the release key signed. It can still activate an **older** signed release.

It does **not** protect a plain `irm https://host | iex`. That runs whatever the
server sends, and a server that is compromised can send a different
`toolbox.ps1` with different hashes in it. HTTPS and your control of the box are
all that stands there. `-Url` verification and the monitor notice it later, and
only if the server shows them the same thing.

Also outside its reach: what winget, Chocolatey, Scoop and direct downloads
install, and anyone who can push to `main` and get a release approved.

### Starting with a check: start-verified.ps1

Keep a copy of `tools\start-verified.ps1` (after the key was created, it holds
the public key) on your PC and run it from an elevated Windows PowerShell 5.1.
Windows blocks local scripts by default, so allow them for that window first:

```powershell
Set-ExecutionPolicy -Scope Process Bypass
$env:TOOLBOX_PRESET='dev'; .\start-verified.ps1
.\start-verified.ps1 -BaseUrl https://tools.example.com
```

It verifies the active release, stores its `toolbox.ps1` under
`%ProgramFiles%\Toolbox\Releases\<version>\` and runs that file, which then
checks the catalog and payloads itself. A release older than the newest one
stored there is refused; after an intended rollback add `-AllowOlder`.

### First setup

1. `.\tools\new-release-key.ps1` creates the key once. The private half is
   DPAPI-protected in `%LOCALAPPDATA%\Toolbox-release\release.key`: only your
   Windows account on this PC can read it. Commit `keys\release.pub.xml`,
   `keys\release.pub.pem` and the changed `tools\start-verified.ps1`.
2. On GitHub, *Settings -> Environments -> New environment* `production`: add
   yourself as required reviewer and limit deployment to the branch `main` and
   tags `v*`. Protect the `v*` tags with a ruleset as well.
3. Environment secrets: `RELEASE_KEY` (`.\tools\new-release-key.ps1
   -SetGitHubSecret`), `DEPLOY_SSH_KEY` (private half of the restricted key) and
   `DEPLOY_KNOWN_HOSTS` (the server's line from `ssh-keyscan`, compare its
   fingerprint on the server itself).
4. Environment variables: `DEPLOY_HOST` (name or IPv4, port 22) and
   `DEPLOY_USER`. Repository variable: `BASE_URL` (https).

### Losing or replacing the key

The private key cannot be recovered from GitHub. If it is lost or may have
leaked, move `release.key` and the two files in `keys\` away, run
`new-release-key.ps1` again (with `-SetGitHubSecret`), commit, install the new
`release-key.pem` on the server, replace your copy of `start-verified.ps1` and
publish a new version. Stored releases signed by the old key can no longer be
activated. One-liner users are not affected.

## Monitoring

The **monitor** workflow runs every six hours and on demand:

```powershell
.\tools\verify-release.ps1 -Url https://tools.example.com
```

It checks the signature and every file of the active release, and that the root
files are the same ones. GitHub mails you when it fails. It also fails until the
first signed release is published. GitHub pauses scheduled workflows in a
repository without activity for 60 days.

## Without internet

After the window opened with the catalog from the server, it saves that release in
the background: the catalog, every payload and `toolbox.ps1`, each one checked
first. When the server is gone later, Toolbox goes on with this copy and a banner
says so. Tweaks and scripts work, installs still need the internet.

The one-liner itself needs the server. Without it start the saved script:

```powershell
powershell -ExecutionPolicy Bypass -File C:\ProgramData\Toolbox\offline\toolbox.ps1
```

It asks for administrator rights as usual, prefers the server when that answers,
and takes the `TOOLBOX_*` variables below. It is the release that ran last on this
PC, so use the one-liner again when you are back online.

* The copy is used only when the server gives no answer or an error, and only files
  that match the hashes inside the running script. A file with **wrong content**
  from the server is never replaced by the copy: Toolbox says that it does not
  match and stops, because somebody may have changed it.
* The folder is locked to administrators like the rest of the data folder. One
  that was there before is renamed to `offline.untrusted-*`; a link is refused.
* The console modes use the copy too (one line says so) and never save one, nor
  does a dry run or a folder in `TOOLBOX_BASE`.
* Without a server and without a copy the window still opens, with **Try again** in
  place of the Overview: History, Backups and Settings work, in English, and the
  button loads the catalog without a restart.
* "Offline" is what Windows says about the network. A virtual adapter (VMware,
  Hyper-V) counts as one, and then the banner says that the server does not respond.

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

### Testing on a clean VM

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

## History and restore

Every run is recorded as one operation in
`C:\ProgramData\Toolbox\history\<id>.json`. The state of each thing is written
there before it is changed, so a run that was cut off can be restored too. Dry
runs record nothing, and only one operation runs at a time.

The **History** page lists them, newest first, with what each did and what can
still be undone; a row opens into its steps. The window compares the runs with the
PC in the background, so the numbers appear a moment later. **Undo** opens the
run on the **Backups** page, where you pick the tweaks to put back: registry
values, services (including delayed start), scheduled tasks, power plan and
hibernation from before that run. **Uninstall** and **Install again** put the apps
of the run into the change plan. Only the newest 50 are read, **Show older** adds
more. Headless:

```powershell
$env:TOOLBOX_HISTORY='1'; irm https://tools.you.dev | iex
$env:TOOLBOX_RESTORE='last'; irm https://tools.you.dev | iex
$env:TOOLBOX_RESTORE='20261227-143200-1a2b'; $env:TOOLBOX_DRYRUN='1'; irm https://tools.you.dev | iex
```

`last` is the newest run that is not fully restored. Clear `TOOLBOX_HISTORY` and
`TOOLBOX_RESTORE` when you are done if you keep the same PowerShell window.

* A setting that something changed *after* that run is left alone, reported as
  a failure, and can be retried.
* A restore is an operation of its own, so it can be restored as well.
* Apps stay unless you ask. With them, only apps that were not detected before
  the run and were detected after it are uninstalled, and apps the run removed
  are reinstalled. Removed Store apps have to come from the Microsoft Store.
  If only apps are left, a restore without them says so and changes nothing.
* Scripts cannot be restored.
* Per-user (`HKCU`) settings can only be restored by the account that made them.
* Files that cannot be read are listed as such and only deleted when you ask.
* Every action also records how long it took, the source it used, its exit code
  and, when it failed, the reason. The listing shows the cause of a failure.

## Backups

The **Backups** page shows what you can go back to:

* the state of tweaks before each run. Deleting one also removes it from History;
  **Undo** on the System tweaks page still works;
* the restore points of Windows. Windows itself restores them, Toolbox only opens
  its tool;
* the drivers and app lists that the two export scripts saved in your profile.
  **Install again** plans the apps of a list that the catalog has and the PC does
  not. A deleted one goes to the Recycle Bin.

The buttons at the top add a restore point, the drivers or an app list to the
change plan.

## Updates

The window asks `winget upgrade` in the background once it is up, and again after
every run with apps. Apps with an update show the new version in amber, and the
**Updates** page lists only them; its number is on the sidebar. **Update all**
puts them in the plan, or tick some and use **Update**. A run stops the query first, and
so does closing the window. The window never waits for that; the run itself starts
working only after the old `winget` is gone.

An installed app says **Up to date** only when the last successful check covered
it. Otherwise it says **Installed**, and its tooltip and detail panel say why: the
check failed or is still to come, the PC is offline, or the app has no `winget`
step. Updates found earlier stay listed when a later check fails.

```powershell
$env:TOOLBOX_UPDATES='1'; irm https://tools.you.dev | iex
$env:TOOLBOX_ACTION='update'; $env:TOOLBOX_APPS='all'; irm https://tools.you.dev | iex
$env:TOOLBOX_ACTION='update'; $env:TOOLBOX_PRESET='dev'; irm https://tools.you.dev | iex
```

`all` is accepted only for `update`. Tweaks and scripts of a preset or list are
ignored, with a message.

* Only the `winget` step of an app counts. An app without one has no update
  information, and an update never falls back to Chocolatey, which would install
  a second copy.
* winget is not installed just to look. Without it no updates are shown.
* "No applicable update" counts as success.
* An update is recorded with the versions before and after. It cannot be
  restored. Older Toolbox versions show such a history entry without its verb.

## Retry and restart

**Retry** on the History page (or `TOOLBOX_RETRY`) runs what failed or was
never reached in an operation, after a cancel or a crash too, as a new operation
`Retry: <title>`. It uses the current catalog entries; one that is gone counts as
failed. `last` is the newest run with something to retry that no retry has taken
over yet. Restores are repeated with **Undo** instead.

When an installer says that a restart is needed to finish, the run ends by naming
those apps. The window also shows **Restart pending** while Windows itself is
waiting for one. Toolbox never restarts the computer.

## Your own presets

The **Presets** page has a card for every preset: **Add to plan** adds what is not in
place yet, **Contents** lists everything with its state and lets you leave items out
this time. A script is never counted as missing, because nothing tells whether it has
run. **New**, **Create from this PC** (the installed catalog apps and the tweaks that are
on), **Duplicate** and **Import** open the editor; nothing is saved before **Save
preset**, and leaving with changes asks.

Own presets are ids only and belong to the Windows account: they are in
`presets-<SID>.json` in the data folder, which only administrators can change. At most
100, with names of up to 60 characters. Two may share a name, for example after
importing the same list again; the editor points it out, and the id tells them apart. A
file that is damaged counts as none and is renamed to `*.damaged-*` at the next save.
Ids the catalog no longer has stay in the preset, marked as not in this catalog.

`TOOLBOX_LIST` shows your presets with their ids, and `TOOLBOX_PRESET` takes the id or
the name. A preset of the catalog wins when both have the same name; a name with a comma
needs the id.

```powershell
$env:TOOLBOX_PRESET='own.1a2b3c4d'; irm https://tools.you.dev | iex
```

## Own lists

**Export** (under **Presets and lists**) saves what is ticked on all pages, with
nothing ticked the installs, tweaks and scripts of the plan, and with an empty
plan it offers the installed catalog apps. **Import** there adds the list to the plan;
on the Presets page it becomes a preset of your own. Neither runs anything.

```json
{ "schema": 1, "name": "Kitchen PC", "apps": ["firefox", "7zip"], "tweaks": [], "scripts": [] }
```

```powershell
$env:TOOLBOX_EXPORT='kitchen.json'; irm https://tools.you.dev | iex
$env:TOOLBOX_IMPORT='kitchen.json'; irm https://tools.you.dev | iex
```

A list holds ids only, so it cannot carry code. It is limited to 1 MB, ids the
catalog does not know are reported and skipped, and anything else that is not of
this shape is refused. `TOOLBOX_IMPORT` works like a preset: with `install`,
`uninstall`, `update`, a dry run, other presets and ids.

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
the required one is kept (see [The run](#the-run)). `build.ps1` fails on unknown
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

## The change plan

The plan page lists every step with its risk, whether it can be undone and whether
it needs a restart. An app that others in the plan need is added by itself, and
removing it asks first. The **plan check** beside it looks for

* conflicts: an app stays that needs one you uninstall. The plan does not start
  until one of the offered choices is taken;
* a missing network, when the plan installs or updates something. Also stops it;
* winget and its server (one request for the headers of one file, at most every
  five minutes while the page is open), free space under 10 GB, a restart,
  missing administrator rights. These only warn.

**Create a restore point first** starts from the setting and can be changed for one
plan. When Windows cannot create it, nothing has run yet: try again, go on without
it, or cancel. A step with a higher risk has to be accepted, and again when another
one joins. The plan is locked while it runs, is emptied once its first step has
begun, and stays when it never got that far. After a scan, what is already so
leaves the plan.

### The run

Every run of the window opens a page with one row per step. **Stop after this task**
lets the current step finish and leaves out the rest. Other pages stay usable, and
**Show progress** in the bar leads back. Afterwards the page has the counts and,
for each failed step, the cause, what to try and the exit code. From there you can
retry what failed, undo the tweaks of the run, copy an error (without your account
and PC name) and restart when something needs it. Toolbox never forces a restart:
a program with unsaved work can hold it up. The result stays until **Close** or the
next run. A run that did not begin keeps the plan and goes back to it.

When an uninstall fails and the app is still there (or that cannot be told), the
later uninstalls of everything it requires, directly or indirectly, are skipped,
and the step says which app still needs it. **Retry** runs them again with the
failed one, and a restore leaves them restorable.

Closing the window during a run asks first: go on, or stop after the current step
and close then. Signing out or shutting down Windows is not held up.

## The window

The sidebar leads to the Overview, Apps, Updates, System tweaks, Scripts, Presets,
History, Backups and Settings; it collapses to icons below 1100 px, or with the menu
button. Settings holds the theme (dark, light or the Windows one), the language (English or Slovak, changed
without a restart), the start screen, compact lists, whether a plan starts with a
restore point and asks about a higher risk, a catalog connection check
and the log folder. They are saved per Windows account in the data folder, as is
the window size. The detailed log opens from the status bar.

These settings are for runs of the window; the console does not use them:

* **Preferred package manager**: whether winget or Chocolatey is tried first. The
  other one stays the fallback, and updates always go through winget.
* **Add dependencies**: when off, a missing one is a conflict in the plan. An app
  whose dependency turns out to be missing during the run fails and says so.
* **Skip installed apps**: when off, presets and lists install them again.
* **Retry after a failure**: up to two more tries of an app when the network, a
  server, the winget source or another installation got in the way, 10 and 20
  seconds later (30 and 60 for another installation). Tweaks, scripts and the
  restore point are never tried again.
* **Keep history**: records older than 90 days or a year are deleted after the start
  and after a run. Choosing less asks first. A record with a tweak that can still be
  restored always stays, and so does one that cannot be read.
* **Diagnostic mode**: the log gets every command with its arguments, its whole output
  and its exit code.

### Search everywhere

`Ctrl+K`, or the field in the title bar, finds apps, tweaks, scripts, presets, pages
and actions by their Slovak or English names, ids and descriptions; accents do not
matter. The arrows, Home and End choose, Enter opens, Esc closes. `uninstall git`
finds that action directly. An action only joins the plan, nothing runs from here.

A text of the window is written in English and that text is its key in
`catalog/texts/sk.json`; the `window` test group fails on a missing or unused one.

### The Overview

The page the window opens with; **Settings > Start screen** chooses another one, and
a choice made in an older version stays.

* A number is a dash until it is known, and a strip at the top says what is still
  being read or could not be read. **Refresh** reads everything again.
* *Needs attention* lists only what is true now: updates, a restart Windows waits
  for, a last run that failed, a restore point that is missing or older than 30 days,
  System protection switched off, less than 10 GB free on the system drive, and
  preinstalled apps. Each line opens the page that helps.
* The buttons add to the plan or open a page. Nothing runs from here.
* *This PC* shows the processor, graphics, memory and fixed drives. Names and sizes
  only: no serial number or other identifier is read, and nothing is measured live.
* A PC without any history and with fewer than five catalog apps counts as a fresh
  one: three presets take the place of the numbers, your own ones first.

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

## Notes

- Run the "Create a system restore point" script before applying tweaks on a
  machine you care about.
- Logs land in `C:\ProgramData\Toolbox\toolbox-<date>.log`.
- Re-running an install is harmless: installed apps are skipped.
- Cancel finishes the task in flight and then stops -- it does not kill an
  installer mid-write.

## Troubleshooting

| symptom | cause |
|---|---|
| `(308) Permanent Redirect` | the one-liner is missing `https://` -- see the note at the top |
| `Unexpected token '187'` | the served `toolbox.ps1` has a UTF-8 BOM; rebuild, `build.ps1` strips it |
| `Invalid JSON primitive: i` | same BOM, on `manifest.json` |
| `curl : A parameter cannot be found that matches 'sSI'` | in PowerShell `curl` is an alias for `Invoke-WebRequest`; use `curl.exe` |
| 404 from a working Caddy | `dist/` is empty on the server -- run `.\deploy.ps1` |
| `... does not match this Toolbox build` | the file on the server differs from the release; run `verify-release.ps1 -Url` |
| the one-liner cannot be reached | start the saved copy, see **Without internet** |
| `release x.y.z already exists with different content` | a version is published once; raise it |
| no `Content-Type` on `/` | the Caddyfile `header` lines must sit inside the `route` block, after `try_files` |
