#!/usr/bin/env bash

# The server's trusted configuration limits what the preview key can publish.
validate_preview_hostname() {
  local LC_ALL=C
  local instance=$1 domain=$2 base_domain part
  [[ $instance =~ ^pr-[1-9][0-9]{0,3}$ ]] || fail 'Invalid preview instance.'
  [[ -r /etc/honeycomb-preview-domain ]] || fail 'Configure /etc/honeycomb-preview-domain first.'
  base_domain=$(< /etc/honeycomb-preview-domain)
  [[ $base_domain =~ ^[a-z0-9-]+(\.[a-z0-9-]+)+$ && ${#domain} -le 253 ]] ||
    fail 'Invalid preview base domain or hostname.'
  [[ $domain == "$base_domain" ]] || fail 'Preview hostname must match the configured production hostname.'
  local -a labels
  IFS=. read -r -a labels <<< "$base_domain"
  for part in "${labels[@]}"; do
    [[ ${#part} -le 63 && $part =~ ^[a-z0-9]([a-z0-9-]*[a-z0-9])?$ ]] ||
      fail 'Invalid preview base domain label.'
  done
}

# Serialize all Caddy changes, and restore the site and route if validation or reload fails.
update_preview_caddy() (
  set -e
  local name=$1 domain=${2:-} port=${3:-}
  local caddyfile=/etc/caddy/Caddyfile
  local production=/etc/caddy/honeycomb.caddy
  local directory=/etc/caddy/honeycomb-instances
  local fragment=$directory/$name.caddy
  exec 8>/run/lock/honeycomb-caddy.lock || return 1
  flock 8 || return 1
  if [[ -z $domain && ! -e $fragment ]]; then return 0; fi

  local original configured
  if [[ -n $domain ]]; then
    original=$(printf '%s {\n    reverse_proxy 127.0.0.1:8080\n}' "$domain") || return 1
    configured=$(printf '%s {\n    route {\n        import %s/*.caddy\n        handle /pr-* {\n            respond 404\n        }\n        handle {\n            reverse_proxy 127.0.0.1:8080\n        }\n    }\n}' "$domain" "$directory") || return 1
    if [[ ! -f $production || $(< "$production") != "$original" && $(< "$production") != "$configured" ]]; then
      printf 'Production Caddy site differs from the generated Honeycomb configuration; review it manually.\n' >&2
      return 1
    fi
    if ! grep -Fxq 'import /etc/caddy/honeycomb.caddy' "$caddyfile" ||
        grep -Eq '^[[:space:]]*import /etc/caddy/honeycomb-instances/\*\.caddy[[:space:]]*$' "$caddyfile"; then
      printf 'Production Caddyfile imports must be reviewed before enabling path previews.\n' >&2
      return 1
    fi
  fi

  local backup
  backup=$(mktemp -d) || return 1
  trap 'rm -r -- "$backup"' EXIT
  cp -p "$production" "$backup/production" || return 1
  if [[ -e $fragment ]]; then cp -p "$fragment" "$backup/fragment" || return 1; fi

  apply_caddy_change() {
    if [[ -n $domain ]]; then
      install -d -m 755 "$directory" || return 1
      printf 'handle_path /%s/* {\n    reverse_proxy 127.0.0.1:%s\n}\n' "${name#honeycomb-}" "$port" > "$fragment" || return 1
      printf '%s\n' "$configured" > "$production" || return 1
    else
      rm -f -- "$fragment" || return 1
    fi
    caddy validate --config "$caddyfile" --adapter caddyfile &&
      systemctl reload caddy
  }

  if ! apply_caddy_change; then
    cp -p "$backup/production" "$production" || return 1
    if [[ -f $backup/fragment ]]; then
      cp -p "$backup/fragment" "$fragment" || return 1
    else
      rm -f -- "$fragment" || return 1
    fi
    systemctl reload caddy || true
    printf 'Preview Caddy change failed; previous configuration files restored.\n' >&2
    return 1
  fi
)
