# Setup and server

Getting the repository ready on your PC, and setting up the Linux server that serves Toolbox.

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
  "version": "2.0.1",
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

## Monitoring

The **monitor** workflow runs every six hours and on demand:

```powershell
.\tools\verify-release.ps1 -Url https://tools.example.com
```

It checks the signature and every file of the active release, and that the root
files are the same ones. GitHub mails you when it fails. It also fails until the
first signed release is published. GitHub pauses scheduled workflows in a
repository without activity for 60 days.
