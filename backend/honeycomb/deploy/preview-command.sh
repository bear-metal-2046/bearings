#!/bin/bash
set -euo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin LC_ALL=C

fail() { printf '%s\n' "$*" >&2; exit 1; }

action=${1:-}
instance=${2:-}
[[ $# -eq 2 && $instance =~ ^pr-[1-9][0-9]{0,3}$ ]] || fail 'Invalid preview command.'
[[ $(id -u) == 0 ]] || fail 'The preview command requires sudo.'
cd /
deploy_dir=/usr/local/libexec/honeycomb-preview
case $action in
  remove) exec /usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin /bin/bash "$deploy_dir/remove.sh" "$instance" ;;
  deploy) ;;
  *) fail 'Invalid preview command.' ;;
esac

# Protocol: hostname on the first line, then an uncompressed tar bundle.
IFS= read -r -t 30 -n 254 domain || fail 'Missing preview hostname.'
source "$deploy_dir/preview-common.sh"
validate_preview_hostname "$instance" "$domain"
umask 077
staging=$(mktemp -d /var/tmp/honeycomb-preview.XXXXXX)
trap 'rm -rf -- "$staging"' EXIT

# Never extract a PR archive with tar as root. Copy only regular files and
# directories into a fresh root-owned directory, with fixed permissions.
(
  ulimit -v 1048576
  timeout 300 /usr/bin/python3 -I - "$staging" 3<&0 <<'PY'
import os
import pathlib
import re
import shutil
import sys
import tarfile

root = pathlib.Path(sys.argv[1])
total = 0
with os.fdopen(3, "rb") as stream, tarfile.open(fileobj=stream, mode="r|") as archive:
    for index, member in enumerate(archive, 1):
        if index > 10000:
            raise ValueError("Too many bundle entries")
        name = member.name
        if name.startswith("./"):
            name = name[2:]
        if name in ("", ".") and member.isdir():
            continue
        parts = name.split("/")
        if any(not re.fullmatch(r"[A-Za-z0-9_.+-]+", part)
               or part in (".", "..") for part in parts):
            raise ValueError("Unsafe bundle path")
        destination = root.joinpath(*parts)
        if member.isdir():
            destination.mkdir(parents=True, exist_ok=True)
        elif member.isfile() and not member.issparse():
            total += member.size
            if total > 512 * 1024 * 1024:
                raise ValueError("Bundle exceeds 512 MiB")
            destination.parent.mkdir(parents=True, exist_ok=True)
            with archive.extractfile(member) as source, destination.open("xb") as target:
                shutil.copyfileobj(source, target)
            destination.chmod(0o755 if name == "bin/server" else 0o644)
        else:
            raise ValueError("Unsupported bundle entry")
PY
) || fail 'Invalid or oversized Honeycomb bundle.'
/usr/bin/env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin INSTANCE="$instance" \
  /bin/bash "$deploy_dir/install.sh" "$staging" "$domain"
