#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [ -f "$ROOT/host.env" ]; then
  set -a
  # shellcheck disable=SC1091
  . "$ROOT/host.env"
  set +a
fi

: "${TERMINAL_HOST:?Set TERMINAL_HOST in host.env}"
: "${LAN_IP:?Set LAN_IP in host.env}"
: "${CLOUDFLARE_API_TOKEN:?Set CLOUDFLARE_API_TOKEN in host.env}"

exec python3 - "$TERMINAL_HOST" "$LAN_IP" "$CLOUDFLARE_API_TOKEN" "${CLOUDFLARE_ZONE_ID:-}" <<'PY'
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

host, ip, token, zone_id = sys.argv[1:5]
base = "https://api.cloudflare.com/client/v4"

def request(method, path, payload=None):
    data = json.dumps(payload).encode() if payload is not None else None
    req = urllib.request.Request(
        base + path,
        data=data,
        method=method,
        headers={
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
            "Accept": "application/json",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=20) as response:
            body = json.load(response)
    except urllib.error.HTTPError as error:
        try:
            body = json.load(error)
            message = body.get("errors") or body
        except Exception:
            message = error.reason
        raise SystemExit(f"Cloudflare API error ({error.code}): {message}")
    if not body.get("success"):
        raise SystemExit(f"Cloudflare API error: {body.get('errors')}")
    return body["result"]

if not zone_id:
    zone = host.split(".", 1)[1]
    zones = request("GET", "/zones?" + urllib.parse.urlencode({"name": zone}))
    match = next((item for item in zones if item.get("name") == zone), None)
    if not match:
        raise SystemExit(f"Cloudflare zone not found: {zone}")
    zone_id = match["id"]

query = urllib.parse.urlencode({"type": "A", "name": host})
records = request("GET", f"/zones/{zone_id}/dns_records?{query}")
existing = next((item for item in records if item.get("type") == "A" and item.get("name") == host), None)
payload = {
    "type": "A",
    "name": host,
    "content": ip,
    "ttl": 1,
    "proxied": False,
    "comment": "LAN terminal host",
}
if existing:
    request("PUT", f"/zones/{zone_id}/dns_records/{existing['id']}", payload)
    print(f"Updated DNS A record: {host} -> {ip}")
else:
    request("POST", f"/zones/{zone_id}/dns_records", payload)
    print(f"Created DNS A record: {host} -> {ip}")
PY
