# Troubleshooting

Why the one-liner can fail, and what the usual error messages mean.

## Why https:// is needed

> **Always include `https://` in the one-liner.** PowerShell 5.1 -- the one on a
> fresh Windows box -- is built on .NET's `HttpWebRequest`, which refuses to
> follow a redirect that changes scheme. A bare `irm tools.example.com` resolves
> to `http://`, hits Caddy's HTTP-to-HTTPS redirect, and dies with
> "(308) Permanent Redirect". PowerShell 7 follows it fine, which is exactly why
> it is easy to miss.

## Error messages


| symptom | cause |
|---|---|
| `(308) Permanent Redirect` | the one-liner is missing `https://` -- see [Why https:// is needed](#why-https-is-needed) |
| `Unexpected token '187'` | the served `toolbox.ps1` has a UTF-8 BOM; rebuild, `build.ps1` strips it |
| `Invalid JSON primitive: i` | same BOM, on `manifest.json` |
| `curl : A parameter cannot be found that matches 'sSI'` | in PowerShell `curl` is an alias for `Invoke-WebRequest`; use `curl.exe` |
| 404 from a working Caddy | `dist/` is empty on the server -- run `.\deploy.ps1` |
| `... does not match this Toolbox build` | the file on the server differs from the release; run `verify-release.ps1 -Url` |
| the one-liner cannot be reached | start the saved copy, see [Without internet](using.md#without-internet) |
| `release x.y.z already exists with different content` | a version is published once; raise it |
| no `Content-Type` on `/` | the Caddyfile `header` lines must sit inside the `route` block, after `try_files` |
