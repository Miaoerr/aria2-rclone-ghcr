#!/bin/sh
set -eu

CONF_DIR=/aria2/conf
CONF="${CONF_DIR}/aria2.conf"
SESSION="${CONF_DIR}/aria2.session"
TEMPLATE=/usr/local/share/aria2/aria2.conf.template
DOWNLOAD_DIR=/data/Download/Aria2
SECRET_FILE=/run/secrets/aria2_rpc_secret

if [ ! -r "$SECRET_FILE" ]; then
	echo "ERROR: RPC secret file is missing or unreadable: $SECRET_FILE" >&2
	exit 1
fi

# Generated secrets are hexadecimal; accept common token-safe punctuation too.
secret="$(tr -d '\r\n' < "$SECRET_FILE")"
case "$secret" in
	''|*[!A-Za-z0-9._~-]*)
		echo "ERROR: RPC secret contains unsupported characters" >&2
		exit 1
		;;
esac
if [ "${#secret}" -lt 32 ]; then
	echo "ERROR: RPC secret must contain at least 32 characters" >&2
	exit 1
fi

mkdir -p "$CONF_DIR" "$DOWNLOAD_DIR" /tmp/caddy/data /tmp/caddy/config /tmp/caddy/cache
touch "$SESSION"

# Rewrite on every start so a changed secret always replaces the old value.
# The template ends with a newline and rpc-secret is deliberately its own line.
umask 077
tmp="${CONF}.tmp.$$"
trap 'rm -f "$tmp"' EXIT HUP INT TERM
{
	cat "$TEMPLATE"
	printf '\n# Injected at container start; do not reuse the bundled-file bug.\nrpc-secret=%s\n' "$secret"
} > "$tmp"
chmod 0600 "$tmp"
mv -f "$tmp" "$CONF"
trap - EXIT HUP INT TERM
unset secret

export HOME=/tmp
export XDG_DATA_HOME=/tmp/caddy/data
export XDG_CONFIG_HOME=/tmp/caddy/config
export XDG_CACHE_HOME=/tmp/caddy/cache

caddy run --config /etc/caddy/Caddyfile --adapter caddyfile &
exec aria2c --conf-path="$CONF"
