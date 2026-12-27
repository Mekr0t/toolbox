#!/usr/bin/env bash
# Tests server/toolbox-release against a temporary ROOT with throwaway keys.
# Runs on Linux (CI) and in Git Bash.
# Checks are eval'd strings and indirectly called functions; ls output is only
# ever matched against names this script created.
# shellcheck disable=SC2016,SC2317,SC2329,SC2010,SC2012
set -uo pipefail
export LC_ALL=C

HERE=$(cd "$(dirname "$0")" && pwd)
SCRIPT=$HERE/../server/toolbox-release
T=$(mktemp -d)
trap 'rm -rf -- "$T"' EXIT

# Git Bash has no flock. The stub fails while $T/held exists.
mkdir "$T/stubs"
REAL_FLOCK=1
if ! command -v flock >/dev/null 2>&1; then
    REAL_FLOCK=0
    printf '#!/bin/sh\n[ ! -e "%s/held" ]\n' "$T" >"$T/stubs/flock"
    chmod +x "$T/stubs/flock"
    export PATH="$T/stubs:$PATH"
    echo 'note: no flock here, using a stub'
fi

PYTHON=
for candidate in python3 python; do
    if "$candidate" -c 'import tarfile' >/dev/null 2>&1; then PYTHON=$candidate; break; fi
done
[[ -n $PYTHON ]] || { echo 'python is needed to craft hostile archives'; exit 1; }

openssl genrsa -out "$T/key.pem" 3072 2>/dev/null
openssl genrsa -out "$T/other.pem" 3072 2>/dev/null
openssl rsa -in "$T/key.pem" -pubout -out "$T/key.pub.pem" 2>/dev/null

passed=0
failed=0
ok() { passed=$((passed + 1)); printf '  PASS  %s\n' "$1"; }
bad() {
    failed=$((failed + 1))
    printf '  FAIL  %s\n' "$1"
    [[ -f $T/out ]] && sed 's/^/        /' "$T/out"
}
check() {
    local name=$1
    shift
    if "$@"; then ok "$name"; else bad "$name"; fi
}

new_root() {
    ROOT=$T/root-$1
    mkdir -p "$ROOT/dist" "$ROOT/bin"
    cp "$T/key.pub.pem" "$ROOT/bin/release-key.pem"
    export ROOT
}

# make_release <dir> <id> [preset...]
make_release() {
    local dir=$1 id=$2 preset
    shift 2
    rm -rf -- "$dir"
    mkdir -p "$dir/payloads"
    printf '%s' "$id" >"$dir/RELEASE"
    printf '# toolbox %s\n' "$id" >"$dir/toolbox.ps1"
    printf '{"version":"%s"}\n' "$id" >"$dir/manifest.json"
    printf '# payload %s\n' "$id" >"$dir/payloads/a.ps1"
    for preset in "$@"; do
        mkdir "$dir/$preset"
        printf "\$env:TOOLBOX_PRESET = '%s'\n# %s\n" "$preset" "$id" >"$dir/$preset/toolbox.ps1"
    done
    sums "$dir"
    sign "$dir" "$T/key.pem"
}
sums() {
    (cd "$1" && find . -type f ! -name SHA256SUMS ! -name SHA256SUMS.sig | sed 's|^\./||' | sort |
        while IFS= read -r f; do h=$(sha256sum <"$f"); printf '%s  %s\n' "${h:0:64}" "$f"; done >SHA256SUMS)
}
sign() { openssl dgst -sha256 -sign "$2" "$1/SHA256SUMS" | openssl base64 -A >"$1/SHA256SUMS.sig"; }
pack() { (cd "$1" && find . -type f | sed 's|^\./||' | sort >"$T/list") && tar --format=ustar -cf "$2" -C "$1" -T "$T/list"; }

run() { bash "$SCRIPT" "$@" >"$T/out" 2>&1; }
publish() { bash "$SCRIPT" publish "$1" <"$2" >"$T/out" 2>&1; }
# publish_dir <id> <release folder>
publish_dir() { pack "$2" "$T/up.tar" && publish "$1" "$T/up.tar"; }
says() { grep -q -- "$1" "$T/out"; }

snapshot() {
    (cd "$ROOT/dist" && find . | sort && find . -type f -exec sha256sum {} + | sort)
}
# refused <message> <command...>: fails with that message and leaves dist as it was
refused() {
    local message=$1 before
    shift
    before=$(snapshot)
    if "$@"; then echo 'it succeeded' >>"$T/out"; return 1; fi
    says "$message" || return 1
    [[ $(snapshot) == "$before" ]] || { echo 'dist changed' >>"$T/out"; return 1; }
    [[ -z $(ls -A "$ROOT/tmp" 2>/dev/null) ]] || { echo 'temp files left' >>"$T/out"; return 1; }
}
active() { cat "$ROOT/dist/r/current"; }
same() { cmp -s "$1" "$2"; }

R=$T/rel

echo 'toolbox-release tests'

# --- publish ------------------------------------------------------------------
new_root main
make_release "$R" 1.0.0 dev gaming
check 'publish activates a signed release' publish_dir 1.0.0 "$R"
check '  r/<id> holds the release, r/current the id' eval \
    'same "$R/payloads/a.ps1" "$ROOT/dist/r/1.0.0/payloads/a.ps1" && [[ $(active) == 1.0.0 ]]'
check '  the root has manifest, script and presets' eval \
    'same "$R/toolbox.ps1" "$ROOT/dist/toolbox.ps1" && same "$R/manifest.json" "$ROOT/dist/manifest.json" && same "$R/dev/toolbox.ps1" "$ROOT/dist/dev/toolbox.ps1" && same "$R/gaming/toolbox.ps1" "$ROOT/dist/gaming/toolbox.ps1"'
check '  no temp files are left' eval '[[ -z $(find "$ROOT/dist" -name ".tmp.*") && -z $(ls -A "$ROOT/tmp") ]]'
check 'same id, identical content, is accepted' publish 1.0.0 "$T/up.tar"
check '  and says so' says 'identical'

make_release "$R" 1.0.0 dev gaming
printf 'changed\n' >>"$R/toolbox.ps1"; sums "$R"; sign "$R" "$T/key.pem"
check 'same id, different content, is refused' refused 'different content' publish_dir 1.0.0 "$R"

make_release "$R" 1.1.0 dev
rm "$R/SHA256SUMS.sig"
check 'unsigned release is refused' refused 'not signed' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 dev
sign "$R" "$T/other.pem"
check 'wrong key is refused' refused 'signature does not verify' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 dev
printf 'x\n' >"$R/SHA256SUMS.sig"
check 'garbage signature is refused' refused 'signature' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 dev
printf 'evil\n' >>"$R/payloads/a.ps1"
check 'changed file is refused' refused 'do not match SHA256SUMS' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 dev
printf 'evil\n' >"$R/payloads/b.ps1"
check 'extra file is refused' refused 'do not match SHA256SUMS' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 dev
mkdir "$R/empty"
tar --format=ustar -cf "$T/up.tar" -C "$R" $(cd "$R" && ls -A)
check 'an extra empty directory is refused' refused 'empty directory' publish 1.1.0 "$T/up.tar"
make_release "$R" 1.1.0 dev
rm "$R/payloads/a.ps1"
check 'missing file is refused' refused 'do not match SHA256SUMS' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 dev
check 'id mismatch is refused' refused 'RELEASE is not 1.2.0' publish_dir 1.2.0 "$R"
make_release "$R" 1.1.0 dev
printf 'x\n' >"$R/evil.sh"; sums "$R"; sign "$R" "$T/key.pem"
check 'a signed file with a name outside the layout is refused' refused 'file name that is not allowed' publish_dir 1.1.0 "$R"
make_release "$R" 1.1.0 r
check 'a preset called r is refused' refused 'not allowed' publish_dir 1.1.0 "$R"

for id in 1.0 'v1.1.0' '../x' '1.1.0;id' '1.1.0-RC1' '1.1.0 ' "1.1.0
"; do
    check "bad id is refused: $(printf '%q' "$id")" refused 'invalid release id' publish "$id" "$T/up.tar"
done

# --- hostile archives ---------------------------------------------------------
cat >"$T/craft.py" <<'PY'
# craft.py <good tar> <out tar> <kind>: the good members plus one hostile one
import io, sys, tarfile
source, target, kind = sys.argv[1:4]
with tarfile.open(source) as old, tarfile.open(target, 'w', format=tarfile.USTAR_FORMAT) as new:
    for member in old.getmembers():
        new.addfile(member, old.extractfile(member))
    info = tarfile.TarInfo('payloads/x.ps1')
    data = b'evil\n'
    if kind == 'symlink':
        info.type, info.linkname, data = tarfile.SYMTYPE, '/etc/passwd', b''
    elif kind == 'hardlink':
        info.type, info.linkname, data = tarfile.LNKTYPE, 'toolbox.ps1', b''
    elif kind == 'fifo':
        info.type, data = tarfile.FIFOTYPE, b''
    elif kind == 'device':
        info.type, data = tarfile.CHRTYPE, b''
    elif kind == 'absolute':
        info.name = '/tmp/toolbox-release-test-escape'
    elif kind == 'dotdot':
        info.name = '../escape'
    elif kind == 'inner-dotdot':
        info.name = 'payloads/../../escape'
    elif kind == 'dotslash':
        info.name = './payloads/x.ps1'
    elif kind == 'newline':
        info.name = 'payloads/x\ny.ps1'
    elif kind == 'duplicate':
        info.name = 'toolbox.ps1'
    info.size = len(data)
    new.addfile(info, io.BytesIO(data))
PY
native() { if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else printf '%s' "$1"; fi; }
make_release "$R" 1.1.0 dev
pack "$R" "$T/good.tar"
hostile() {
    "$PYTHON" "$(native "$T/craft.py")" "$(native "$T/good.tar")" "$(native "$T/bad.tar")" "$1" || return 1
    check "archive with $1 is refused" refused "$2" publish 1.1.0 "$T/bad.tar"
}
hostile symlink 'link or special file'
hostile hardlink 'link or special file'
hostile fifo 'link or special file'
hostile device 'link or special file'
hostile absolute 'name that is not allowed'
hostile dotdot 'name that is not allowed'
hostile inner-dotdot 'name that is not allowed'
hostile dotslash 'name that is not allowed'
hostile newline 'name that is not allowed'
hostile duplicate 'name twice'
check 'nothing escaped the release folder' eval \
    '[[ ! -e /tmp/toolbox-release-test-escape && -z $(find "$T" -name escape) ]]'
gzip -c "$T/good.tar" >"$T/bad.tar"
check 'compressed input is refused' refused 'not a tar archive' publish 1.1.0 "$T/bad.tar"
printf 'not a tar\n' >"$T/bad.tar"
check 'garbage input is refused' refused 'not a tar archive' publish 1.1.0 "$T/bad.tar"
: >"$T/bad.tar"
check 'empty input is refused' refused 'no input' publish 1.1.0 "$T/bad.tar"
size=$(wc -c <"$T/good.tar")
check 'oversized input is refused' refused 'larger than' env MAX_BYTES=$((size - 1)) bash -c \
    'bash "$1" publish 1.1.0 <"$2" >"$3" 2>&1' _ "$SCRIPT" "$T/good.tar" "$T/out"
check 'the default limit is 20 MB' eval 'head -c 21000000 /dev/zero >"$T/bad.tar" && refused "larger than 20971520" publish 1.1.0 "$T/bad.tar"'
# A sparse member is a small upload that unpacks to far more than the limit.
make_release "$R" 1.1.0
truncate -s 30M "$R/payloads/big.ps1"
(cd "$R" && tar --format=gnu --sparse --hole-detection=raw -cf "$T/bad.tar" payloads/big.ps1)
check 'unpacked size over the limit is refused' eval \
    '(($(wc -c <"$T/bad.tar") < 1000000)) && refused "size limit" publish 1.1.0 "$T/bad.tar"'
check 'no key on the server: refused' eval \
    'mv "$ROOT/bin/release-key.pem" "$T/aside" && refused "no public key" publish 1.1.0 "$T/good.tar"; r=$?; mv "$T/aside" "$ROOT/bin/release-key.pem"; [[ $r == 0 ]]'

# --- activate, rollback, presets -----------------------------------------------
new_root flow
make_release "$R" 1.0.0 dev gaming; publish_dir 1.0.0 "$R"
mkdir -p "$ROOT/dist/payloads" "$ROOT/dist/keepme"
printf 'old\n' >"$ROOT/dist/payloads/old.ps1"
printf 'mine\n' >"$ROOT/dist/keepme/toolbox.ps1"
printf 'mine\n' >"$ROOT/dist/gaming/notes.txt"
make_release "$R" 1.1.0 dev extra
check 'a newer release activates' publish_dir 1.1.0 "$R"
check '  a removed preset loses its script, other files stay' eval \
    '[[ ! -e $ROOT/dist/gaming/toolbox.ps1 && -f $ROOT/dist/gaming/notes.txt && -f $ROOT/dist/extra/toolbox.ps1 ]]'
check '  old payloads/ and unrelated folders are left alone' eval \
    '[[ -f $ROOT/dist/payloads/old.ps1 && -f $ROOT/dist/keepme/toolbox.ps1 ]]'
rm "$ROOT/dist/gaming/notes.txt"
make_release "$R" 1.2.0 dev; publish_dir 1.2.0 "$R"
check '  an empty removed preset folder goes' eval '[[ ! -e $ROOT/dist/extra && $(active) == 1.2.0 ]]'
check 'list marks the active release' eval 'run list && says "1.2.0 (active)" && says "^1.0.0$"'
check 'rollback activates the previous release' eval \
    'run rollback && [[ $(active) == 1.1.0 && -f $ROOT/dist/extra/toolbox.ps1 ]] && grep -q "1.1.0" "$ROOT/dist/manifest.json"'
check '  again goes further back, not forward' eval 'run rollback && [[ $(active) == 1.0.0 && -f $ROOT/dist/gaming/toolbox.ps1 ]]'
check '  with nothing left it refuses' refused 'no previous release' run rollback
check 'activate switches to a stored release' eval 'run activate 1.2.0 && [[ $(active) == 1.2.0 ]]'
check '  rollback returns to the one before' eval 'run rollback && [[ $(active) == 1.0.0 ]]'
check 'activate of an unknown release is refused' refused 'no such release' run activate 9.9.9
printf 'tampered\n' >>"$ROOT/dist/r/1.2.0/payloads/a.ps1"
check 'activate re-verifies the stored release' refused 'do not match SHA256SUMS' run activate 1.2.0
ln -s "$T/key.pem" "$ROOT/dist/r/1.1.0/payloads/link.ps1" 2>/dev/null
if [[ -L $ROOT/dist/r/1.1.0/payloads/link.ps1 ]]; then
    check 'activate refuses a link inside a stored release' refused 'contains a link' run activate 1.1.0
else
    rm -f "$ROOT/dist/r/1.1.0/payloads/link.ps1"
    echo '  SKIP  link inside a stored release (no symlinks here)'
fi

# Dies while retiring a preset; the repeated run has to finish the job.
new_root interrupted
make_release "$R" 1.0.0 dev old; publish_dir 1.0.0 "$R"
make_release "$R" 1.1.0 dev
mkdir "$T/broken"
printf '#!/bin/sh\ncase "$*" in *dist/old/toolbox.ps1) exit 1;; esac\nexec "%s" "$@"\n' "$(command -v rm)" >"$T/broken/rm"
chmod +x "$T/broken/rm"
check 'an activation that dies while retiring a preset is not recorded' eval \
    '! PATH="$T/broken:$PATH" publish_dir 1.1.0 "$R" && [[ $(active) == 1.0.0 && -e $ROOT/dist/old ]]'
check '  and repeating it retires the preset' eval \
    'publish_dir 1.1.0 "$R" && [[ $(active) == 1.1.0 && ! -e $ROOT/dist/old ]]'

# A dist left by the 1.2 layout: no r/current yet.
new_root legacy
mkdir -p "$ROOT/dist/retired" "$ROOT/dist/dev" "$ROOT/dist/s" "$ROOT/dist/payloads"
printf "\$env:TOOLBOX_PRESET = 'retired'\n" >"$ROOT/dist/retired/toolbox.ps1"
printf "\$env:TOOLBOX_PRESET = 'dev'\n" >"$ROOT/dist/dev/toolbox.ps1"
printf 'mine\n' >"$ROOT/dist/s/toolbox.ps1"
make_release "$R" 1.3.0 dev
check 'first release over the old layout retires only generated preset scripts' eval \
    'publish_dir 1.3.0 "$R" && [[ ! -e $ROOT/dist/retired && -f $ROOT/dist/s/toolbox.ps1 ]] && same "$R/dev/toolbox.ps1" "$ROOT/dist/dev/toolbox.ps1"'

# --- pruning ---------------------------------------------------------------------
new_root prune
export KEEP=3
for n in 1 2 3 4 5; do
    make_release "$R" 2.0.$n; publish_dir 2.0.$n "$R" || bad "publish 2.0.$n"
    sleep 0.05
done
check 'only the newest releases are kept' eval '[[ $(ls "$ROOT/dist/r" | tr "\n" " ") == "2.0.3 2.0.4 2.0.5 current " ]]'
run activate 2.0.3
export KEEP=1
make_release "$R" 2.0.6; publish_dir 2.0.6 "$R"
check 'the active and the previous release are never pruned' eval \
    '[[ $(ls "$ROOT/dist/r" | tr "\n" " ") == "2.0.3 2.0.6 current " ]] && run rollback && [[ $(active) == 2.0.3 ]]'
unset KEEP
new_root keep10
for n in 01 02 03 04 05 06 07 08 09 10 11 12; do
    make_release "$R" 3.0.$n; publish_dir 3.0.$n "$R" || bad "publish 3.0.$n"
done
check 'ten releases are kept by default' eval '[[ $(ls "$ROOT/dist/r" | grep -c "^3\.") == 10 && ! -e $ROOT/dist/r/3.0.01 ]]'

# --- lock ------------------------------------------------------------------------
new_root lock
make_release "$R" 1.0.0; publish_dir 1.0.0 "$R"
make_release "$R" 1.1.0; pack "$R" "$T/up.tar"
if [[ $REAL_FLOCK == 1 ]]; then
    (exec 9>>"$ROOT/state/lock"; flock 9; touch "$T/held"; sleep 6) &
    while [[ ! -e $T/held ]]; do sleep 0.1; done
else
    touch "$T/held"
fi
export LOCK_WAIT=1
check 'publish waits for the lock and gives up' refused 'another release operation' publish 1.1.0 "$T/up.tar"
check 'activate respects the lock' refused 'another release operation' run activate 1.0.0
check 'rollback respects the lock' refused 'another release operation' run rollback
wait
rm -f "$T/held"
unset LOCK_WAIT
check 'and works once it is free' publish 1.1.0 "$T/up.tar"

# --- forced command --------------------------------------------------------------
new_root ssh
SSHSCRIPT=$T/toolbox-release-ssh
sed -e "s|^DEFAULT_ROOT=.*|DEFAULT_ROOT=$ROOT|" -e "s|^SSH_PATH=.*|SSH_PATH=\"$PATH\"|" "$SCRIPT" >"$SSHSCRIPT"
forced() { SSH_ORIGINAL_COMMAND=$1 bash "$SSHSCRIPT" --ssh >"$T/out" 2>&1; }
make_release "$R" 1.0.0; pack "$R" "$T/up.tar"
check 'ssh: publish' eval 'forced "publish 1.0.0" <"$T/up.tar" && [[ $(active) == 1.0.0 ]]'
make_release "$R" 1.0.1-rc.1; pack "$R" "$T/up.tar"
check 'ssh: publish a pre-release, activate, rollback, list' eval \
    'forced "publish 1.0.1-rc.1" <"$T/up.tar" && forced "activate 1.0.0" && forced rollback && [[ $(active) == 1.0.1-rc.1 ]] && forced list && says "1.0.0"'
check 'ssh: ROOT and limits cannot come from the environment' eval \
    'ROOT=$T/nowhere MAX_BYTES=1 forced list && says "1.0.1-rc.1 (active)"'
for request in 'publish 1.0.0; id' 'publish $(id)' 'publish `id`' "publish 1.0.0
id" "list
rm -rf /" 'publish  1.0.0' ' list' 'list ' 'list; id' 'activate 1.0.0 && id' 'activate ../1.0.0' \
    'publish' 'rollback 1.0.0' 'publish 1.0.0 extra' '/srv/toolbox/bin/toolbox-release list' 'bash' '' '--ssh' 'activate *'; do
    check "ssh refuses $(printf '%q' "$request")" refused 'refused:' forced "$request"
done
check 'ssh: an over-long id is refused' refused 'invalid release id' forced "activate 1.0.0-$(printf 'a%.0s' {1..80})"
check 'a second argument next to --ssh is not the forced mode' refused 'unknown command' run --ssh list

# --- the PowerShell signer and this script agree ---------------------------------
PS=
for candidate in pwsh powershell; do
    if command -v "$candidate" >/dev/null 2>&1; then PS=$candidate; break; fi
done
if [[ -n $PS ]]; then
    new_root interop
    make_release "$R" 4.0.0 dev
    rm "$R/SHA256SUMS" "$R/SHA256SUMS.sig"
    cat >"$T/sign.ps1" <<'PS1'
param($Lib, $Release, $Pem)
$ErrorActionPreference = 'Stop'
. $Lib
$rsa = New-RsaProvider -KeySize 3072
$private = $rsa.ToXmlString($true)
[IO.File]::WriteAllText($Pem, (ConvertTo-PublicPem $rsa.ToXmlString($false)))
Write-ReleaseSums $Release
$signature = New-DataSignature -Data ([IO.File]::ReadAllBytes((Join-Path $Release 'SHA256SUMS'))) -PrivateXml $private
[IO.File]::WriteAllText((Join-Path $Release 'SHA256SUMS.sig'), $signature)
PS1
    "$PS" -NoProfile -ExecutionPolicy Bypass -File "$(native "$T/sign.ps1")" "$(native "$HERE/release-lib.ps1")" \
        "$(native "$R")" "$(native "$ROOT/bin/release-key.pem")" >"$T/out" 2>&1
    check "a release signed by release-lib.ps1 ($PS) publishes" publish_dir 4.0.0 "$R"
else
    echo '  SKIP  interop with release-lib.ps1 (no PowerShell)'
fi

echo "$passed passed, $failed failed"
[[ $failed -eq 0 ]]
