#!/bin/bash
set -euo pipefail

# Install as the dedicated SSH account's forced command, owned by root.
if [[ ! ${SSH_ORIGINAL_COMMAND:-} =~ ^(deploy|remove)\ (pr-[1-9][0-9]{0,3})$ ]]; then
  printf 'Only deploy pr-N or remove pr-N is allowed.\n' >&2
  exit 1
fi
exec /usr/bin/sudo -n /usr/local/libexec/honeycomb-preview/preview-command.sh "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
