#!/usr/bin/env bash
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }

instance=${1:-}
[[ $# -eq 1 && $instance =~ ^pr-[1-9][0-9]{0,3}$ ]] || fail 'Usage: sudo bash remove.sh pr-N (1 through 9999)'
[[ $(id -u) == 0 ]] || fail 'Run this remover with sudo on the Honeycomb VM.'
name=honeycomb-$instance
service=$name.service
unit=/etc/systemd/system/$service
enabled_unit=/etc/systemd/system/multi-user.target.wants/$service
deploy_dir=$(cd -- "$(dirname -- "$0")" && pwd)
source "$deploy_dir/preview-common.sh"

exec 9>/run/lock/honeycomb-pr-deploy.lock
flock 9

if [[ ! -e $unit && ! -L $enabled_unit && ! -e /opt/$name && ! -e /var/lib/$name &&
      ! -e /etc/$name.env && ! -e /etc/caddy/honeycomb-instances/$name.caddy ]] &&
    ! id "$name" >/dev/null 2>&1 && ! getent group "$name" >/dev/null; then
  printf 'No instance exists for %s.\n' "$instance"
  exit 0
fi

# Keep the instance intact if the proxy cannot be safely updated.
update_preview_caddy "$name"
if [[ -f $unit ]]; then
  systemctl disable --now "$service"
elif systemctl is-active --quiet "$service"; then
  systemctl stop "$service"
fi
rm -f -- "$unit" "$enabled_unit"
systemctl daemon-reload
systemctl reset-failed "$service" 2>/dev/null || true
if id "$name" >/dev/null 2>&1; then userdel "$name"; fi
if getent group "$name" >/dev/null; then groupdel "$name"; fi
rm -rf --one-file-system -- "/opt/$name" "/var/lib/$name"
rm -f -- "/etc/$name.env"
printf 'Removed %s.\n' "$name"
