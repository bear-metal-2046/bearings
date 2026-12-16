#!/usr/bin/env bash
set -euo pipefail

deploy_dir=$(cd -- "$(dirname -- "$0")" && pwd)
install -d -m 0700 /var/backups/honeycomb
install -m 0755 "$deploy_dir/backup.sh" /usr/local/sbin/honeycomb-backup
install -m 0644 -t /etc/systemd/system/ \
  "$deploy_dir/honeycomb-backup@.service" \
  "$deploy_dir/honeycomb-backup-hourly.timer" \
  "$deploy_dir/honeycomb-backup-daily.timer"
systemctl daemon-reload
systemctl enable --now honeycomb-backup-hourly.timer honeycomb-backup-daily.timer
