# Toolbox

Toolbox is a personal, WinUtil-style installer for Windows. You pick apps and tweaks, Toolbox shows them as a plan, and it runs the plan when you say so.
The catalog is a set of JSON files that you edit and publish from your own Linux server.

## Start

```powershell
irm https://tools.romansafranko.com | iex
```

Always include `https://`. Without it the one-liner fails on Windows PowerShell 5.1; see [troubleshooting](docs/troubleshooting.md#why-https-is-needed).

## What it can do

- Install and uninstall apps, from winget, Chocolatey, Scoop or a direct download.
- Apply and undo system tweaks, and run your own scripts.
- Show a change plan first, with a restore point before it runs (on by default).
- Install ready-made presets, and make your own.
- Keep a history of every run, with undo and retry.
- Back up tweaks, restore points and app lists.
- Check for app updates.
- Keep working from a saved copy when the server is offline.
- Show Slovak or English, in a dark or light theme.

## Console

Set the variables, then run the one-liner. They stay set, so use a new PowerShell window for each example.
The console shows no plan and makes no restore point by itself. Every variable is in [docs/console.md](docs/console.md).

```powershell
$env:TOOLBOX_LIST='short'; irm https://tools.romansafranko.com | iex                 # what is there
$env:TOOLBOX_PRESET='dev'; irm https://tools.romansafranko.com | iex                # set up a fresh PC
$env:TOOLBOX_APPS='vscode,git'; $env:TOOLBOX_DRYRUN='1'; irm https://tools.romansafranko.com | iex   # preview only
$env:TOOLBOX_PRESET='gaming'; $env:TOOLBOX_ACTION='uninstall'; irm https://tools.romansafranko.com | iex  # undo a preset
```

## How it works

The one-liner downloads one PowerShell file, relaunches it elevated, pulls the catalog as JSON and opens the window.
Nothing is compiled. Toolbox is PowerShell and WPF, which ship with Windows, so nothing is installed on the PC.
The server only holds static files behind Caddy.
Each release is signed, and the server accepts it only when the signature and every file check out.

## Common tasks

| task | command | details |
|---|---|---|
| Add an app | add a JSON object to `catalog/apps/`, then `.\build.ps1` | [Catalog](docs/catalog.md#an-app) |
| Add a tweak | add a JSON object to `catalog/tweaks/`, then `.\build.ps1` | [Catalog](docs/catalog.md#a-tweak) |
| Publish a release | `git tag v2.0.1` and `git push origin v2.0.1` | [Releases](docs/releases.md#publishing) |
| Roll back | `.\deploy.ps1 -Rollback` | [Releases](docs/releases.md#rolling-back) |
| Set up a server | `docker compose up -d` in `server/` | [Server](docs/server.md#server-setup) |
| Run the tests | `.\build.ps1`, then `powershell -NoProfile -STA -File .\tools\smoke-test.ps1` | [Development](docs/development.md#testing-before-you-deploy) |
| Change the window | edit `src/*.ps1`, then `.\build.ps1` | [Development](docs/development.md#editing-the-gui) |

## Documentation

| file | what it covers |
|---|---|
| [docs/using.md](docs/using.md) | the window, the change plan, presets, history, backups, updates, offline use |
| [docs/console.md](docs/console.md) | running without the window, the `TOOLBOX_*` variables, exit codes |
| [docs/catalog.md](docs/catalog.md) | adding apps, tweaks, scripts, presets, icons and Slovak texts |
| [docs/server.md](docs/server.md) | setup, the Linux server, keeping it private, monitoring |
| [docs/releases.md](docs/releases.md) | signing, publishing, rolling back, the signing key |
| [docs/development.md](docs/development.md) | code layout, editing the window, tests, the clean VM, notes |
| [docs/troubleshooting.md](docs/troubleshooting.md) | error messages and why `https://` is needed |
| [CHANGELOG.md](CHANGELOG.md) | what each version changed, and what an owner has to do |

Third-party logos and their licences are listed in [THIRD-PARTY.md](THIRD-PARTY.md).
