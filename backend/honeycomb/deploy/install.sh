#!/usr/bin/env bash
set -euo pipefail

fail() { printf '%s\n' "$*" >&2; exit 1; }

bundle=${1:-}
domain=${2:-}
[[ $# -ge 1 && $# -le 2 ]] || fail 'Usage: sudo [INSTANCE=prod|dev|pr-N] bash install.sh BUNDLE_DIR [PUBLIC_HOSTNAME]'
instance=${INSTANCE-dev}
case $instance in
  prod) name=honeycomb; port=8080 ;;
  dev)  name=honeycomb-dev; port=8081 ;;
  *) [[ $instance =~ ^pr-([1-9][0-9]{0,3})$ ]] || fail 'INSTANCE must be prod, dev, or pr-1 through pr-9999.'
     name=honeycomb-$instance; port=$((9000 + BASH_REMATCH[1])) ;;
esac
[[ $instance != dev || $# -eq 1 ]] || fail 'PUBLIC_HOSTNAME is not supported for INSTANCE=dev.'
[[ $(id -u) == 0 ]] || fail 'Run this installer with sudo on the Honeycomb VM.'
[[ -x "$bundle/bin/server" && -f "$bundle/lib/libdartaotserver.so" ]] ||
  fail "Expected the compiled Linux bundle (bin/server and lib/) in $bundle."
if [[ -n $domain && ! $domain =~ ^([A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?\.)+[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$ ]]; then
  fail 'Pass a public hostname without https://, a port, or a path.'
fi

umask 022
base=/opt/$name
current=$base/current
env_file=/etc/$name.env
state_dir=/var/lib/$name
service=$name.service
if [[ $instance == pr-* ]]; then
  deploy_dir=$(cd -- "$(dirname -- "$0")" && pwd)
  source "$deploy_dir/preview-common.sh"
  validate_preview_hostname "$instance" "$domain"
  exec 9>/run/lock/honeycomb-pr-deploy.lock
else
  exec 9>"/run/lock/$name-deploy.lock"
fi
if [[ $instance == pr-* ]]; then
  flock 9
else
  flock -n 9 || fail "Another $name install is running."
fi

if [[ $instance == pr-* ]]; then
  if [[ ! -d $base ]]; then
    count=0
    for existing in /opt/honeycomb-pr-*; do
      if [[ -d $existing && ${existing##*/} =~ ^honeycomb-pr-[1-9][0-9]{0,3}$ ]]; then
        count=$((count + 1))
      fi
    done
    (( count < 5 )) || fail 'Five PR instances already exist. Remove one before deploying another.'
  fi

  # Copy only authentication settings; unknown variables and all integration
  # credentials (including device credentials) stay on dev.
  source_env=$env_file
  if [[ ! -e $source_env ]]; then source_env=/etc/honeycomb-dev.env; fi
  [[ -f $source_env ]] || fail 'Missing /etc/honeycomb-dev.env; configure the dev Auth0 settings first.'
  preview_env=$(mktemp "$env_file.XXXXXX")
  previous_preview_env=
  trap 'rm -f -- "$preview_env"; if [[ -n $previous_preview_env ]]; then rm -f -- "$previous_preview_env"; fi' EXIT
  grep -E '^(AUTH0_ISSUER|AUTH0_AUDIENCE|HONEYCOMB_BOOTSTRAP_SUBJECT)=' "$source_env" > "$preview_env" || true
  for key in AUTH0_ISSUER AUTH0_AUDIENCE HONEYCOMB_BOOTSTRAP_SUBJECT; do
    value=$(sed -n "s/^$key=//p" "$preview_env")
    [[ $(grep -c "^$key=" "$preview_env") == 1 && $value =~ ^[[:graph:]]+$ &&
       $value != *\\* && $value != *\"* && $value != *\'* ]] ||
      fail "Incomplete or invalid $source_env: set $key once using a plain nonempty value."
  done
  grep -Eq '^AUTH0_ISSUER=https://[^[:space:]]+/$' "$preview_env" ||
    fail "Set AUTH0_ISSUER in $source_env to an HTTPS issuer with a trailing slash."
  printf 'HONEYCOMB_DATABASE=%s/honeycomb.sqlite\n' "$state_dir" >> "$preview_env"
  if [[ -f $env_file ]]; then
    previous_preview_env=$(mktemp "$env_file.XXXXXX")
    cp "$preview_env" "$previous_preview_env"
    grep -E '^HONEYCOMB_PUBLIC_API_URL=https://[A-Za-z0-9.-]+(/pr-[1-9][0-9]{0,3})?/api/$' "$env_file" >> "$previous_preview_env" || true
  fi
  printf 'HONEYCOMB_PUBLIC_API_URL=https://%s/%s/api/\n' "$domain" "$instance" >> "$preview_env"
elif [[ ! -e $env_file ]]; then
  install -m 600 /dev/null "$env_file"
  cat > "$env_file" <<ENV
AUTH0_ISSUER=
AUTH0_AUDIENCE=
HONEYCOMB_BOOTSTRAP_SUBJECT=
HONEYCOMB_DATABASE=$state_dir/honeycomb.sqlite

# Set the credentials for any integrations you use.
# TBA_API_KEY=
# NEXUS_API_KEY=
# NEXUS_WEBHOOK_TOKEN=
# AUTH0_MANAGEMENT_CLIENT_ID=
# AUTH0_MANAGEMENT_CLIENT_SECRET=
# AUTH0_WEBHOOK_TOKEN=
# BEARIMETRIC_AUTH0_CLIENT_ID=
# BEARIMETRIC_AUTH0_CLIENT_SECRET=
ENV
  if [[ -n $domain ]]; then
    printf 'HONEYCOMB_PUBLIC_API_URL=https://%s/api/\n' "$domain" >> "$env_file"
  elif [[ $instance == prod ]]; then
    printf '# HONEYCOMB_PUBLIC_API_URL=https://your-hostname/api/\n' >> "$env_file"
  fi
fi

has_auth_config() {
  grep -Eq '^AUTH0_ISSUER=.+$' "$env_file" && grep -Eq '^AUTH0_AUDIENCE=.+$' "$env_file"
}

if [[ $instance != pr-* ]] && ! has_auth_config; then
  printf 'Enter AUTH0_ISSUER, AUTH0_AUDIENCE and your bootstrap Auth0 subject in %s.\n' "$env_file"
  if [[ -t 0 ]]; then
    editor=${EDITOR:-nano}
    command -v "$editor" >/dev/null || editor=vi
    "$editor" "$env_file"
  fi
  has_auth_config || fail "Fill in $env_file with sudoedit, then run the install again."
fi

packages=()
command -v curl >/dev/null || packages+=(curl)
command -v sqlite3 >/dev/null || packages+=(sqlite3)
if [[ -n $domain ]] && ! command -v caddy >/dev/null; then
  packages+=(caddy)
fi
if (( ${#packages[@]} )); then
  [[ $instance != pr-* ]] || fail "Install required VM packages first: ${packages[*]}"
  apt-get update
  apt-get install -y "${packages[@]}"
fi

if [[ $instance == prod ]]; then
  deploy_dir=$(cd -- "$(dirname -- "$0")" && pwd)
  bash "$deploy_dir/install-backups.sh"
  systemctl start honeycomb-backup@deployment.service ||
    fail 'Pre-deployment SQLite backup failed. See journalctl -u honeycomb-backup@deployment.service.'
fi

if ! id "$name" >/dev/null 2>&1; then
  useradd --system --user-group --home-dir "$state_dir" --shell /usr/sbin/nologin "$name"
fi
install -d -m 755 "$base/releases"

# Apply fixed settings after systemd reads EnvironmentFile.
server_env="PORT=$port"
if [[ $instance != prod ]]; then
  server_env+=" HOST=127.0.0.1 HONEYCOMB_DATABASE=$state_dir/honeycomb.sqlite"
fi
if [[ $instance == pr-* ]]; then
  server_env="-u TBA_API_KEY -u NEXUS_API_KEY -u NEXUS_WEBHOOK_TOKEN -u AUTH0_MANAGEMENT_CLIENT_ID -u AUTH0_MANAGEMENT_CLIENT_SECRET -u AUTH0_WEBHOOK_TOKEN -u BEARIMETRIC_AUTH0_CLIENT_ID -u BEARIMETRIC_AUTH0_CLIENT_SECRET $server_env"
fi
cat > "/etc/systemd/system/$service" <<UNIT
[Unit]
Description=Honeycomb Grove server
After=network-online.target
Wants=network-online.target

[Service]
User=$name
Group=$name
StateDirectory=$name
StateDirectoryMode=0750
WorkingDirectory=$state_dir
Environment=HOST=127.0.0.1
EnvironmentFile=$env_file
ExecStart=/usr/bin/env $server_env $current/bin/server
Restart=on-failure
RestartSec=2
LimitNOFILE=65536
NoNewPrivileges=yes
PrivateTmp=yes
ProtectSystem=strict
ProtectHome=yes
ProtectControlGroups=yes
ProtectKernelModules=yes
ProtectKernelTunables=yes
RestrictSUIDSGID=yes
LockPersonality=yes
ReadWritePaths=$state_dir

[Install]
WantedBy=multi-user.target
UNIT

if [[ $instance == prod && -n $domain ]]; then
  exec 8>/run/lock/honeycomb-caddy.lock
  flock 8
  caddyfile=/etc/caddy/Caddyfile
  fragment=/etc/caddy/honeycomb.caddy
  backup=$(mktemp -d)
  cp "$caddyfile" "$backup/Caddyfile"
  if [[ -f $fragment ]]; then cp "$fragment" "$backup/honeycomb.caddy"; fi
  if [[ -f $backup/honeycomb.caddy ]] &&
      grep -Fxq '        import /etc/caddy/honeycomb-instances/*.caddy' "$backup/honeycomb.caddy"; then
    printf '%s {\n    route {\n        import /etc/caddy/honeycomb-instances/*.caddy\n        handle /pr-* {\n            respond 404\n        }\n        handle {\n            reverse_proxy 127.0.0.1:8080\n        }\n    }\n}\n' "$domain" > "$fragment"
  else
    printf '%s {\n    reverse_proxy 127.0.0.1:8080\n}\n' "$domain" > "$fragment"
  fi
  if ! grep -Fxq 'import /etc/caddy/honeycomb.caddy' "$caddyfile"; then
    printf '\nimport /etc/caddy/honeycomb.caddy\n' >> "$caddyfile"
  fi
  if ! caddy validate --config "$caddyfile" --adapter caddyfile; then
    cp "$backup/Caddyfile" "$caddyfile"
    if [[ -f $backup/honeycomb.caddy ]]; then
      cp "$backup/honeycomb.caddy" "$fragment"
    else
      rm -f "$fragment"
    fi
    rm -r "$backup"
    fail 'Caddy configuration failed validation. The previous configuration was restored.'
  fi
  rm -r "$backup"
  systemctl enable --now caddy
  systemctl reload caddy
  exec 8>&-
fi

release=$(mktemp -d "$base/releases/$(date -u +%Y%m%dT%H%M%SZ)-XXXXXX")
cp -R -- "$bundle/." "$release/"
chmod -R a+rX,go-w "$release"
previous=$(readlink "$current" || true)

activate() {
  ln -sfnT "$1" "$base/.next"
  mv -Tf "$base/.next" "$current"
}

grove_ready() {
  local status
  for (( attempt=0; attempt<20; attempt++ )); do
    status=$(curl --silent --noproxy '*' --http1.1 --max-time 1 --output /dev/null --write-out '%{http_code}' \
      -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
      -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: MDEyMzQ1Njc4OWFiY2RlZg==' \
      "http://127.0.0.1:$port/api/grove/ws" || true)
    if [[ $status == 101 ]]; then return 0; fi
    sleep 1
  done
  return 1
}

systemctl daemon-reload
if [[ $instance == pr-* ]]; then mv -T "$preview_env" "$env_file"; fi
activate "$release"
if systemctl restart "$service" && grove_ready &&
    { [[ $instance != pr-* ]] || update_preview_caddy "$name" "$domain" "$port"; }; then
  systemctl enable "$service"
  printf '%s is running from %s.\n' "$service" "$release"
  if [[ $instance == pr-* ]]; then
    printf 'Public URL: https://%s/%s/api/\n' "$domain" "$instance"
  elif [[ -n $domain ]]; then
    printf 'Public URL: https://%s\n' "$domain"
  fi
else
  journalctl -u "$service" -n 20 --no-pager >&2 || true
  check='Grove check'
  if [[ $instance == pr-* ]]; then check='Grove or Caddy check'; fi
  if [[ -n $previous ]]; then
    if [[ $instance == pr-* && -n ${previous_preview_env:-} ]]; then
      mv -T "$previous_preview_env" "$env_file"
    fi
    activate "$previous"
    systemctl restart "$service"
    fail "The new release failed its $check. Restarted $previous."
  fi
  systemctl stop "$service" || true
  rm -f "$current"
  fail "Honeycomb failed its $check. Review $env_file and run the install again."
fi
