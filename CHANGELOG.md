# Changelog

What each version changed, and the steps an owner has to do, newest first.

## Upgrading to 2.0.1

Set `version` to `2.0.1` in the private `toolbox.config.json` and publish. The
server needs no change.

* An app that could not be uninstalled keeps what it requires; the step says who
  still needs it, and Retry runs both again. Console uninstalls go in the same safe
  order.
* "Up to date" is said only after a successful update check; otherwise "Installed"
  with the reason.
* When Windows does not give the list of Store apps, preinstalled apps are
  "Unknown" instead of "Not on this PC".
* The README is short; the details are in docs/.

## Upgrading to 2.0.0

Set `version` in your private `toolbox.config.json` to `2.0.0` and publish. The
server needs no change. History from 1.2 on stays readable and restorable, and the
console modes work as before.

The window is new:

* **Nothing runs at once any more.** Every button fills one [change plan](docs/using.md#the-change-plan),
  which shows risk, reversibility and restarts, finds conflicts and creates a restore
  point first.
* **[The run](docs/using.md#the-run)** shows every step, and afterwards why something failed and what
  to try.
* **[Overview](docs/using.md#the-overview)**, **Presets** with [your own](docs/using.md#your-own-presets),
  **[Backups](docs/using.md#backups)** and a History that says what can still be undone, down to
  single tweaks.
* **Ctrl+K** [searches everywhere](docs/using.md#search-everywhere). Slovak and English, dark and
  light, and more settings.
* It [keeps working without internet](docs/using.md#without-internet) from a checked copy of the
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
see [Releases](docs/releases.md). Do these once, in this order:

1. Set `version` in your private `toolbox.config.json` to `1.3.0`.
2. Create the signing key and commit the public half ([Releases](docs/releases.md#first-setup)).
3. Install the server script and the public key ([Server setup](docs/server.md#server-setup)). Until then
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

* Every run is now recorded and can be restored, see [History and restore](docs/using.md#history-and-restore).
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
