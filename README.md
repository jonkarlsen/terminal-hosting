# terminal-hosting

Self-hosted Zellij web terminal on a LAN-only subdomain, with a persistent
systemd user service, nginx Basic auth, and automatic Zellij login.

Each repo is self-contained: this repo owns its own nginx site, auth snippet,
htpasswd file, install script and Zellij token. It does not include or read
anything from another hosting repo. Locally, `host.env` can contain the same
`LAN_USER` / `LAN_PASSWORD` values as another host if you want matching logins.

No secrets are committed here.

## Files

- `nginx/terminal.conf.in` — nginx server template, rendered locally to
  `nginx/terminal.local.conf` and symlinked into `/etc/nginx/sites-enabled/terminal`.
- `systemd/zellij-web.service` — user service for `zellij web --start` on
  `127.0.0.1:8082`.
- `scripts/install.sh` — installs the service, renders nginx config, writes the
  auto-login shim, auth snippet and htpasswd.
- `scripts/dns.sh` — creates or updates the LAN A record through the Cloudflare
  API.
- `Makefile` — `make install`, `make dns`, `make check`.

## Local config

Create `host.env` on the server (gitignored, `chmod 600`):

```bash
TERMINAL_HOST=terminal.example.com
# Optional: serve on another port and/or answer additional hostnames
# TERMINAL_PORT=8088
# TERMINAL_EXTRA_HOSTS=hostname.example.com
LAN_IP=192.0.2.10
LAN_USER=opencode
LAN_PASSWORD=change-me
# For `make dns`:
CLOUDFLARE_API_TOKEN=...
# Optional if zone lookup is not desired:
# CLOUDFLARE_ZONE_ID=...
```

Cloudflare API token permissions: **Zone → DNS → Edit**, optionally
**Zone → Zone → Read** for zone lookup, limited to that zone.

Install Zellij with web-server support (not `zellij-no-web`) at
`~/.local/bin/zellij`, or set `ZELLIJ_BIN`.

## Install

On the server, as the normal user:

```bash
make install
```

This starts and enables `zellij-web.service`, creates a local Zellij login token
stored at `~/.local/share/terminal-hosting/zellij-autologin-token` (never in
git), installs the nginx auto-login shim, and reloads nginx after `nginx -t`.

Then create the DNS record with Cloudflare:

```bash
make dns
```

Open `http://<TERMINAL_HOST>/`. The browser gets the LAN Basic auth prompt;
after that nginx's auto-login page exchanges the stored Zellij token for a
Zellij session cookie, so Zellij's own token prompt is skipped. Use a session
URL such as `http://<TERMINAL_HOST>/main` to create/attach/resurrect a session.

To allow sessions started from a local terminal to be shared in the browser,
set `web_sharing "on"` in `~/.config/zellij/config.kdl` and restart Zellij.

## What stays local (not in git)

- `host.env`
- `nginx/terminal.local.conf`
- `/etc/nginx/snippets/terminal-auth.conf`
- `/var/www/html/terminal.htpasswd`
- `/var/www/html/zellij-autologin.html` / `.js` (contains the local Zellij token)
- `~/.local/share/terminal-hosting/zellij-autologin-token`
