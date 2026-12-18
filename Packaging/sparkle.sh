#!/bin/zsh
# Unpack a pinned official distribution into a private, temporary build directory.
set -euo pipefail
out="$1"
mkdir -p "$out"
archive="${DROP2READ_SPARKLE_ARCHIVE:-$out/Sparkle.tar.xz}"
if [[ -z "${DROP2READ_SPARKLE_ARCHIVE:-}" ]]; then
    curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 --max-time 180 \
        https://github.com/sparkle-project/Sparkle/releases/download/2.11.0/Sparkle-2.11.0.tar.xz -o "$archive"
fi
digest=34940e60a4f8a0b1c3bcbb8a6ecc15a0708b55d0b667e9a3bfc732df354bb89e
[[ "$(shasum -a 256 < "$archive" | cut -d' ' -f1)" == "$digest" ]] || {
    print -u2 'Sparkle SHA-256 mismatch'
    exit 1
}
tar -xf "$archive" -C "$out" Sparkle.framework LICENSE bin
codesign --verify --deep --strict --all-architectures "$out/Sparkle.framework"
