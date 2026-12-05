#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Beam requires macOS." >&2
  exit 1
fi

for cmd in git cargo swift; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "Missing dependency: $cmd" >&2
    if [[ "$cmd" == "cargo" ]]; then
      echo "Install Rust via https://rustup.rs or 'brew install rust'." >&2
    else
      echo "Install Xcode Command Line Tools with 'xcode-select --install'." >&2
    fi
    exit 1
  fi
done

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

echo "==> Cloning Beam..."
git clone --depth 1 https://github.com/emreokur/beam.git "$TMP_DIR/beam"

echo "==> Building and installing Beam.app..."
"$TMP_DIR/beam/scripts/build-app.sh" --install
