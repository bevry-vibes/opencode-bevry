#!/usr/bin/env bash
# Verifies opencode-link binary portability floors on Linux (ELF) and macOS (Mach-O).
#
# Usage:
#   bash scripts/check-compat.sh elf <path> [max-glibc]      # default 2.28
#   bash scripts/check-compat.sh macho <path> [max-minos]    # default 14.4
set -euo pipefail

if [[ $# -lt 2 || $# -gt 3 ]]; then
  echo "usage: $0 <elf|macho> <path> [max-version]" >&2
  exit 2
fi

KIND="$1"
BIN="$2"

if [[ ! -f "$BIN" ]]; then
  echo "error: binary not found: $BIN" >&2
  exit 1
fi

case "$KIND" in
  elf)
    MAX_GLIBC="${3:-2.28}"
    dyn="$(readelf -d "$BIN")"
    needed="$(grep -E '\(NEEDED\)' <<< "$dyn" || true)"
    printf '%s\n' "$needed"

    if grep -qiE 'libcrypto|libssl|libstdc\+\+\.so\.6' <<< "$needed"; then
      echo "error: $BIN dynamically links a forbidden library (libcrypto/libssl/libstdc++)" >&2
      exit 1
    fi

    # DT_RELRSZ=0x23, DT_RELR=0x24, DT_RELRENT=0x25 (also match raw hex for older readelf).
    if grep -qE '\(RELR(SZ|ENT)?\)|^[[:space:]]*0x0+2[345][[:space:]]' <<< "$dyn"; then
      echo "error: $BIN contains DT_RELR packed relocations (requires glibc 2.36+)" >&2
      grep -E '\(RELR(SZ|ENT)?\)|^[[:space:]]*0x0+2[345][[:space:]]' <<< "$dyn" >&2 || true
      exit 1
    fi

    sections="$(readelf -SW "$BIN")"
    if grep -qE '[[:space:]]RELR[[:space:]]' <<< "$sections"; then
      echo "error: $BIN contains an SHT_RELR section (requires glibc 2.36+)" >&2
      grep -E '[[:space:]]RELR[[:space:]]' <<< "$sections" >&2 || true
      exit 1
    fi

    ver_info="$(readelf -V "$BIN")"
    if grep -q 'GLIBC_ABI_DT_RELR' <<< "$ver_info"; then
      echo "error: $BIN requires GLIBC_ABI_DT_RELR (requires glibc 2.36+)" >&2
      exit 1
    fi

    non_numeric="$(grep -oE 'GLIBC_[A-Za-z0-9_.]+' <<< "$ver_info" | grep -vE '^GLIBC_[0-9]+(\.[0-9]+)+$' | sort -u || true)"
    if [[ -n "$non_numeric" ]]; then
      echo "error: $BIN has non-numeric GLIBC version requirements: $non_numeric" >&2
      exit 1
    fi

    max_found="$(grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' <<< "$ver_info" | sed 's/^GLIBC_//' | sort -Vu | tail -n 1 || true)"
    if [[ -z "$max_found" ]]; then
      echo "error: $BIN has no GLIBC_* version entries (cannot verify glibc floor)" >&2
      exit 1
    fi

    highest="$(printf '%s\n%s\n' "$MAX_GLIBC" "$max_found" | sort -V | tail -n 1)"
    if [[ "$highest" != "$MAX_GLIBC" ]]; then
      echo "error: $BIN requires GLIBC_${max_found}, exceeding GLIBC_${MAX_GLIBC}" >&2
      objdump -T "$BIN" 2>/dev/null | grep -E "GLIBC_${max_found}\\b" >&2 || true
      exit 1
    fi

    echo "elf compat ok: $BIN (max GLIBC_${max_found} <= GLIBC_${MAX_GLIBC}, no DT_RELR/GLIBC_ABI_DT_RELR)"
    ;;

  macho)
    MAX_MINOS="${3:-14.4}"
    build_info="$(vtool -show-build "$BIN")"
    printf '%s\n' "$build_info"
    minos="$(awk '$1 == "minos" { print $2 }' <<< "$build_info" | sort -Vu | tail -n 1)"
    if [[ -z "$minos" ]]; then
      echo "error: $BIN has no LC_BUILD_VERSION minos in vtool -show-build" >&2
      exit 1
    fi
    highest="$(printf '%s\n%s\n' "$MAX_MINOS" "$minos" | sort -V | tail -n 1)"
    if [[ "$highest" != "$MAX_MINOS" ]]; then
      echo "error: $BIN has minos ${minos}, exceeding ${MAX_MINOS}" >&2
      exit 1
    fi
    echo "macho compat ok: $BIN (minos ${minos} <= ${MAX_MINOS})"
    ;;

  *)
    echo "error: unknown kind '$KIND' (expected elf or macho)" >&2
    exit 2
    ;;
esac
