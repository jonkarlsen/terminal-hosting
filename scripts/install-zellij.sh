#!/usr/bin/env bash
set -euo pipefail

VERSION="${ZELLIJ_VERSION:-0.46.1}"
BIN_DIR="${ZELLIJ_BIN_DIR:-$HOME/.local/bin}"
BIN="$BIN_DIR/zellij"

if [ "${FORCE:-0}" != "1" ] && [ -x "$BIN" ] && "$BIN" web --help >/dev/null 2>&1; then
  echo "Zellij already installed: $("$BIN" --version)"
  exit 0
fi

case "$(uname -s):$(uname -m)" in
  Linux:x86_64|Linux:amd64) ARCH=x86_64 ;;
  Linux:aarch64|Linux:arm64) ARCH=aarch64 ;;
  *) echo "Unsupported platform: $(uname -s) $(uname -m)" >&2; exit 1 ;;
esac

name="zellij-${ARCH}-unknown-linux-musl"
base="https://github.com/zellij-org/zellij/releases/download/v${VERSION}"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "Downloading Zellij v${VERSION} (${ARCH})..."
curl -fsSL "$base/${name}.tar.gz" -o "$tmp/${name}.tar.gz"
curl -fsSL "$base/${name}.sha256sum" -o "$tmp/${name}.sha256sum"
tar -xzf "$tmp/${name}.tar.gz" -C "$tmp"

expected="$(awk '{print $1}' "$tmp/${name}.sha256sum")"
actual="$(sha256sum "$tmp/zellij" | awk '{print $1}')"
if [ "$expected" != "$actual" ]; then
  echo "Checksum mismatch for Zellij binary." >&2
  exit 1
fi

install -d "$BIN_DIR"
install -m 755 "$tmp/zellij" "$BIN"
"$BIN" --version
