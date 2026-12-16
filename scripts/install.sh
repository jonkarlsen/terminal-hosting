#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/host.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$ROOT/host.env"
  set +a
fi

TERMINAL_HOST="${TERMINAL_HOST:-}"
TERMINAL_PORT="${TERMINAL_PORT:-80}"
TERMINAL_EXTRA_HOSTS="${TERMINAL_EXTRA_HOSTS:-}"
LAN_USER="${LAN_USER:-opencode}"
ZELLIJ_BIN="${ZELLIJ_BIN:-}"
TOKEN_DIR="${TOKEN_DIR:-$HOME/.local/share/terminal-hosting}"
TOKEN_FILE="$TOKEN_DIR/zellij-autologin-token"
SYSTEMD_UNIT="$HOME/.config/systemd/user/zellij-web.service"

if [ "$(id -u)" -eq 0 ]; then
  echo "Run as your normal user; the script calls sudo only for host files." >&2
  exit 1
fi
if [ -z "$TERMINAL_HOST" ]; then
  echo "Set TERMINAL_HOST in host.env (see README.md)." >&2
  exit 1
fi
case "$TERMINAL_HOST" in
  *[!A-Za-z0-9.-]*|.*|*..*) echo "Invalid TERMINAL_HOST: $TERMINAL_HOST" >&2; exit 1 ;;
esac
case "$TERMINAL_PORT" in
  ''|*[!0-9]*) echo "Invalid TERMINAL_PORT: $TERMINAL_PORT" >&2; exit 1 ;;
esac
for extra in $TERMINAL_EXTRA_HOSTS; do
  case "$extra" in
    *[!A-Za-z0-9.-]*|.*|*..*) echo "Invalid hostname in TERMINAL_EXTRA_HOSTS: $extra" >&2; exit 1 ;;
  esac
done
if [ -z "$ZELLIJ_BIN" ]; then
  if [ -x "$HOME/.local/bin/zellij" ]; then
    ZELLIJ_BIN="$HOME/.local/bin/zellij"
  elif command -v zellij >/dev/null 2>&1; then
    ZELLIJ_BIN="$(command -v zellij)"
  else
    echo "Zellij not found; install it to ~/.local/bin/zellij or set ZELLIJ_BIN." >&2
    exit 1
  fi
fi
if ! "$ZELLIJ_BIN" web --help >/dev/null 2>&1; then
  echo "$ZELLIJ_BIN has no web-server support (zellij-no-web?)." >&2
  exit 1
fi

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT

# 1. Zellij config and persistent web server.
install -d "$HOME/.config/zellij"
install -m 644 "$ROOT/zellij/config.kdl" "$HOME/.config/zellij/config.kdl"
install -d "$HOME/.config/systemd/user"
install -m 644 "$ROOT/systemd/zellij-web.service" "$SYSTEMD_UNIT"
systemctl --user daemon-reload
systemctl --user enable zellij-web.service
if ! systemctl --user is-active --quiet zellij-web.service; then
  "$ZELLIJ_BIN" web --stop >/dev/null 2>&1 || true
  systemctl --user start zellij-web.service
fi

# 2. One local Zellij login token, stored outside git and never printed.
install -d -m 700 "$TOKEN_DIR"
if [ ! -s "$TOKEN_FILE" ]; then
  output="$("$ZELLIJ_BIN" web --create-token)"
  token="$(printf '%s\n' "$output" | sed -nE 's/^token_[0-9]+: ([0-9a-fA-F-]{36})$/\1/p' | tail -n 1)"
  if [ -z "$token" ]; then
    echo "Could not create a Zellij web login token." >&2
    exit 1
  fi
  umask 077
  printf '%s' "$token" > "$TOKEN_FILE"
fi
token="$(cat "$TOKEN_FILE")"

# 3. Auto-login page/script used by nginx when the session cookie is absent.
cat > "$tmp" <<'HTML'
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Zellij</title>
  <style>
    body { font-family: system-ui, sans-serif; display: grid; place-items: center; min-height: 100vh; margin: 0; background: #111; color: #eee; }
    p { opacity: .8; }
  </style>
</head>
<body>
  <p id="status">Signing in…</p>
  <script src="/_zellij_autologin.js"></script>
</body>
</html>
HTML
sudo install -m 644 "$tmp" /var/www/html/zellij-autologin.html

cat > "$tmp" <<JS
(() => {
  const token = ${token@Q};
  const status = document.getElementById("status");
  fetch("/command/login", {
    method: "POST",
    credentials: "include",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ auth_token: token, remember_me: true }),
  }).then((res) => {
    if (res.ok) {
      window.location.reload();
      return;
    }
    if (status) status.textContent = "Zellij login failed (" + res.status + ").";
  }).catch(() => {
    if (status) status.textContent = "Unable to reach the terminal server.";
  });
})();
JS
sudo install -m 644 "$tmp" /var/www/html/zellij-autologin.js

# 4. Nginx LAN Basic auth snippet and separate htpasswd file.
cat > "$tmp" <<'EOF'
auth_basic "Terminal (LAN)";
auth_basic_user_file /var/www/html/terminal.htpasswd;
EOF
sudo install -m 600 "$tmp" /etc/nginx/snippets/terminal-auth.conf

if [ ! -f /var/www/html/terminal.htpasswd ]; then
  if [ -n "${LAN_PASSWORD:-}" ]; then
    password="$LAN_PASSWORD"
  else
    password="$(openssl rand -hex 4)"
    echo "Generated LAN login: user=$LAN_USER password=$password"
  fi
  hash="$(openssl passwd -apr1 "$password")"
  printf '%s:%s\n' "$LAN_USER" "$hash" > "$tmp"
  sudo install -m 644 "$tmp" /var/www/html/terminal.htpasswd
else
  echo "Keeping existing /var/www/html/terminal.htpasswd"
fi

# 5. Render host-specific nginx site and reload nginx.
python3 - "$ROOT/nginx/terminal.conf.in" "$ROOT/nginx/terminal.local.conf" "$TERMINAL_PORT" "$TERMINAL_HOST $TERMINAL_EXTRA_HOSTS" <<'PY'
import sys
from pathlib import Path
template, target, port, names = sys.argv[1:5]
text = Path(template).read_text()
text = text.replace("@TERMINAL_PORT@", port).replace("@TERMINAL_SERVER_NAMES@", names.strip())
Path(target).write_text(text)
PY
sudo ln -sfn "$ROOT/nginx/terminal.local.conf" /etc/nginx/sites-enabled/terminal
sudo nginx -t
sudo systemctl reload nginx

echo "Terminal hosting installed."
