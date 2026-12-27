Public half of the release signing key, created by `tools\new-release-key.ps1`
and committed:

- `release.pub.xml` - used by `tools\verify-release.ps1`, `sign-release.ps1` and CI
- `release.pub.pem` - the same key for openssl; copy it to the server as
  `/srv/toolbox/bin/release-key.pem`

No private key belongs in this folder or anywhere in the repository.
