# Releases

How a release is signed, published, checked and rolled back, and how the signing key is set up.

In this file:

- [Publishing](#publishing)
- [Rolling back](#rolling-back)
- [What the signature protects, and what it does not](#what-the-signature-protects-and-what-it-does-not)
- [Starting with a check: start-verified.ps1](#starting-with-a-check-start-verifiedps1)
- [First setup](#first-setup)
- [Losing or replacing the key](#losing-or-replacing-the-key)

A release is one folder: `RELEASE` (the version), `toolbox.ps1`,
`manifest.json`, `payloads/`, the preset scripts, `SHA256SUMS` and
`SHA256SUMS.sig` (RSA 3072, SHA-256). The server accepts it only when the
signature and every file check out, keeps the newest ten, and switches between
them file by file. A running `toolbox.ps1` reads content only from
`<baseUrl>/r/<its version>/`, so it never mixes two releases, also in the middle
of an activation.

Versions look like `1.3.0` or `1.3.0-rc.1`. There is no staging: a pre-release
goes live like any other.

## Publishing

```powershell
git tag v2.0.1
git push origin v2.0.1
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

## Rolling back

Run the **rollback** workflow (empty id = the previously active release, needs
approval), or `.\deploy.ps1 -Rollback` / `.\deploy.ps1 -Activate 1.3.0`.
Rolling back twice goes two releases back.

## What the signature protects, and what it does not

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

## Starting with a check: start-verified.ps1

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

## First setup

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

## Losing or replacing the key

The private key cannot be recovered from GitHub. If it is lost or may have
leaked, move `release.key` and the two files in `keys\` away, run
`new-release-key.ps1` again (with `-SetGitHubSecret`), commit, install the new
`release-key.pem` on the server, replace your copy of `start-verified.ps1` and
publish a new version. Stored releases signed by the old key can no longer be
activated. One-liner users are not affected.
