#!/usr/bin/env bash
set -euo pipefail

usage() {
  printf 'Usage: %s [--uploaded] SSH_HOST [PUBLIC_HOSTNAME]\n' "$0"
  printf 'Set INSTANCE to prod, dev (default), or pr-1 through pr-9999. PUBLIC_HOSTNAME is prod only.\n'
  printf 'Use --uploaded to install ~/bundle already on the VM. Omit it to build and upload a new release.\n'
}

uploaded=false
case ${1:-} in
  -h|--help) usage; exit 0 ;;
  --uploaded) uploaded=true; shift ;;
esac
ssh_host=${1:-}
domain=${2:-}
if [[ $# -lt 1 || $# -gt 2 || ! $ssh_host =~ ^[A-Za-z0-9][A-Za-z0-9_.@-]*$ || ! $domain =~ ^[A-Za-z0-9.-]*$ ]]; then
  usage >&2
  exit 1
fi
instance=${INSTANCE-dev}
if [[ $instance != prod && $instance != dev && ! $instance =~ ^pr-[1-9][0-9]{0,3}$ ]]; then
  printf 'INSTANCE must be prod, dev, or pr-1 through pr-9999.\n' >&2
  exit 1
fi
if [[ $instance != prod && $# -eq 2 ]]; then
  printf 'PUBLIC_HOSTNAME is only supported for INSTANCE=prod.\n' >&2
  exit 1
fi

deploy_dir=$(cd -- "$(dirname -- "$0")" && pwd)
honeycomb_dir=$(dirname -- "$deploy_dir")
if [[ $uploaded == false ]]; then
  (
    cd "$honeycomb_dir/../.."
    dart pub get
    dart pub global activate dart_frog_cli 1.2.14
    cd "$honeycomb_dir"
    dart pub global run dart_frog_cli:dart_frog build
    cd build
    dart build cli --target bin/server.dart --output release
  )
fi

staging=$(ssh "$ssh_host" 'mktemp -d /tmp/honeycomb-upload.XXXXXX')
if [[ ! $staging =~ ^/tmp/honeycomb-upload\.[A-Za-z0-9]+$ ]]; then
  printf 'Could not create a staging directory on %s.\n' "$ssh_host" >&2
  exit 1
fi
trap 'ssh "$ssh_host" "rm -r -- $staging" || true' EXIT
deploy_files=("$deploy_dir/install.sh")
if [[ $instance == prod ]]; then
  deploy_files+=("$deploy_dir/install-backups.sh" "$deploy_dir/backup.sh"
    "$deploy_dir/honeycomb-backup@.service" "$deploy_dir/honeycomb-backup-hourly.timer"
    "$deploy_dir/honeycomb-backup-daily.timer")
fi
scp "${deploy_files[@]}" "$ssh_host:$staging/"

if [[ $uploaded == true ]]; then
  remote_bundle='"$HOME/bundle"'
else
  scp -r "$honeycomb_dir/build/release/bundle" "$ssh_host:$staging/bundle"
  remote_bundle="'$staging/bundle'"
fi
remote_command="sudo INSTANCE='$instance' bash '$staging/install.sh' $remote_bundle"
if [[ $# -eq 2 ]]; then
  remote_command+=" '$domain'"
fi
ssh -t "$ssh_host" "$remote_command"
