#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C
umask 077

fail() { printf '%s\n' "$*" >&2; exit 1; }

tier=${1:-}
case $tier in
  hourly) lifetime=1440 ;;
  daily) lifetime=20160 ;;
  deployment) ;;
  *) fail 'Usage: backup.sh {hourly|daily|deployment} [BACKUP_ROOT]' ;;
esac

root=${2:-/var/backups/honeycomb}
database=${HONEYCOMB_DATABASE:?Set HONEYCOMB_DATABASE to the live SQLite file.}
if [[ $database != /* ]]; then
  database=/var/lib/honeycomb/$database
fi
if [[ ! -e $database && ! -L $database && $tier == deployment &&
      ! -e /opt/honeycomb/current && ! -L /opt/honeycomb/current ]]; then
  printf 'No SQLite database exists on this first install.\n'
  exit 0
fi
[[ -f $database ]] || fail "Honeycomb SQLite database is missing: $database"

destination=$root/$tier
install -d -m 0700 -- "$root" "$destination"
exec 9>"$root/.lock"
flock -w 120 9 || fail 'Timed out waiting for another Honeycomb backup.'

staging=$(mktemp -d -- "$destination/.incomplete.XXXXXX")
trap 'rm -rf -- "$staging"' EXIT
trap 'exit 1' HUP INT TERM
snapshot=$staging/snapshot.sqlite

# Run from the staging directory so SQLite gets a simple destination name.
(
  cd -- "$staging"
  sqlite3 -batch -bail -readonly -init /dev/null "$database" \
    '.timeout 10000' '.backup snapshot.sqlite'
)
[[ $(sqlite3 -batch -bail -readonly -init /dev/null "$snapshot" 'PRAGMA quick_check;') == ok ]] ||
  fail 'Honeycomb SQLite snapshot failed quick_check.'

published=$destination/$(date -u +%Y%m%dT%H%M%S.%NZ).sqlite
mv -T -- "$snapshot" "$published"
printf 'Saved Honeycomb backup to %s\n' "$published"

if [[ $tier == deployment ]]; then
  shopt -s nullglob
  snapshots=("$destination"/[0-9]*T[0-9]*.[0-9]*Z.sqlite)
  if (( ${#snapshots[@]} > 10 )); then
    rm -- "${snapshots[@]:0:${#snapshots[@]}-10}"
  fi
else
  find "$destination" -maxdepth 1 -type f -name '[0-9]*T[0-9]*.[0-9]*Z.sqlite' \
    -mmin "+$((lifetime - 1))" -delete
fi
