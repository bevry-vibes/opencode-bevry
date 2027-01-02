#!/usr/bin/env bash
# Builds opencode-link inside a pinned AlmaLinux 8 (glibc 2.28) container with
# BLOOD_NO_RELR=1 and BLOOD_CPU=generic for broad Linux portability.
#
# Usage: bash packages/worker/scripts/build-linux.sh <out-binary>
set -euo pipefail

if [[ $# -ne 1 ]]; then
  echo "usage: $0 <out-binary>" >&2
  exit 2
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_BIN="$1"

# Pinned AlmaLinux 8 (glibc 2.28) digests matching anomalyco/blood v0.0.30
# tools/prepare-almalinux8-sysroot.sh.
case "$(uname -m)" in
  x86_64)
    PLATFORM="linux/amd64"
    IMAGE="almalinux:8@sha256:768bedc30fe0a536adb0a65d2eddb7caad364e514fbddd0ae9e026975f590342"
    ;;
  aarch64)
    PLATFORM="linux/arm64"
    IMAGE="almalinux:8@sha256:34a85f19e05e28243249d45dd3842621741a43b110865ca80575c9b4e083cc29"
    ;;
  *)
    echo "error: unsupported Linux architecture: $(uname -m)" >&2
    exit 1
    ;;
esac

BLOOD_BIN="$(command -v "${BLOOD:-blood}")"
BLOOD_DIR="$(cd "$(dirname "$BLOOD_BIN")" && pwd)"
PKG_CACHE="${BLOOD_PKG_CACHE:-${XDG_CACHE_HOME:-$HOME/.cache}/blood/v1/pkgs}"

mkdir -p "$(dirname "$OUT_BIN")" "$ROOT_DIR/.build"
STAGE_DIR="$(mktemp -d "$ROOT_DIR/.build/al8-out.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

PKG_MOUNT=()
if [[ -d "$PKG_CACHE" ]]; then
  PKG_MOUNT=(-v "$PKG_CACHE:/host-pkgs:ro")
fi

docker run --rm --platform "$PLATFORM" \
  -e HOST_UID="$(id -u)" \
  -e HOST_GID="$(id -g)" \
  -e BLOOD_DEV_JIT=0 \
  -e BLOOD_NO_RELR=1 \
  -e BLOOD_CPU=generic \
  -v "$BLOOD_DIR:/opt/blood:ro" \
  -v "$ROOT_DIR:/src:ro" \
  -v "$STAGE_DIR:/out" \
  "${PKG_MOUNT[@]}" \
  "$IMAGE" bash -euo pipefail -c '
    trap "chown -R \"\$HOST_UID:\$HOST_GID\" /out 2>/dev/null || true" EXIT
    dnf install -y -q \
      --setopt=install_weak_deps=False \
      --setopt=fastestmirror=True \
      --setopt=retries=6 \
      clang lld binutils glibc-devel gcc ca-certificates curl tar gzip >/dev/null
    clang --version | sed -n "1p"
    ld.lld --version | sed -n "1p"
    ldd --version | sed -n "1p"

    mkdir -p -m 0700 /root/.cache/blood/v1 /root/blood-db
    if [[ -d /host-pkgs ]]; then
      cp -r --no-preserve=ownership /host-pkgs /root/.cache/blood/v1/pkgs
      chmod 0700 /root/.cache/blood /root/.cache/blood/v1 /root/.cache/blood/v1/pkgs
    fi

    export PATH="/opt/blood:$PATH"
    cd /src
    blood --no-color --db /root/blood-db build worker_app.main --release -o /out/opencode-link
    chmod +x /out/opencode-link

    # Verify it links and boots on real glibc 2.28.
    ldd_out="$(ldd -r /out/opencode-link 2>&1)"
    printf "%s\n" "$ldd_out"
    if grep -q "undefined symbol:" <<< "$ldd_out"; then
      echo "error: undefined symbols when loading opencode-link on AlmaLinux 8" >&2
      exit 1
    fi
    /out/opencode-link version --json
  '

install -m 0755 "$STAGE_DIR/opencode-link" "$OUT_BIN"
