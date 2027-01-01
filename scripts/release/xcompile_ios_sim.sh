#!/usr/bin/env bash
# scripts/release/xcompile_ios_sim.sh
# Cross-compile OTP for iOS arm64 simulator. Mirrors the iOS device xcompile flow,
# but targets the simulator (no iOS device sandbox fork/EPMD patches needed).
#
# Inputs (env or default):
#   OTP_SRC      — OTP source checkout (default: ~/code/otp)
#   RELEASE_ROOT — install dir to populate (default: /tmp/otp-ios-sim)
#
# Output:
#   $RELEASE_ROOT/{bin,erts-<vsn>,lib,releases,...}
#   $OTP_SRC/erts/aarch64-apple-iossimulator/config.h (and other configure output)
#   $OTP_SRC/erts/emulator/{zstd,pcre,ryu}/obj/aarch64-apple-iossimulator/opt/lib*.a
#   $OTP_SRC/lib/asn1/priv/lib/aarch64-apple-iossimulator/asn1rt_nif.a

set -euo pipefail

cd "$(dirname "$0")"
source ./_lib.sh

: "${RELEASE_ROOT:=/tmp/otp-ios-sim}"
: "${XCOMP_CONF:=./xcomp/erl-xcomp-arm64-iossimulator.conf}"

log "OTP_SRC=$OTP_SRC"
log "RELEASE_ROOT=$RELEASE_ROOT"
log "XCOMP_CONF=$XCOMP_CONF"

# Sanity: iPhoneSimulator SDK must be installed.
if ! xcrun --sdk iphonesimulator --show-sdk-path >/dev/null 2>&1; then
    fail "iPhoneSimulator SDK not found — install Xcode + run 'xcode-select --install'"
fi

[ -f "$OTP_SRC/$XCOMP_CONF" ] || fail "missing xcomp config: $OTP_SRC/$XCOMP_CONF"

cd "$OTP_SRC"

# iOS doesn't allow shared libraries; emit static libbeam.a instead of .so.
export RELEASE_LIBBEAM=yes

# Configure for the iOS arm64 simulator target. --without-ssl skips OpenSSL
# (Dala ships an Elixir-side crypto shim for HTTP-only Phoenix on-device).
log "configuring for aarch64-apple-iossimulator..."
./otp_build configure \
    --xcomp-conf="$XCOMP_CONF" \
    --without-ssl

# Build everything for the target.
log "building (this may take a while)..."
./otp_build boot

# Assemble install tree.
log "installing to $RELEASE_ROOT..."
rm -rf "$RELEASE_ROOT"
make release RELEASE_ROOT="$RELEASE_ROOT"

# Verify the artifacts we'll need downstream actually exist.
log "verifying outputs..."
[ -f "$OTP_SRC/erts/aarch64-apple-iossimulator/config.h" ] \
    || fail "missing $OTP_SRC/erts/aarch64-apple-iossimulator/config.h"
[ -d "$RELEASE_ROOT/erts-$ERTS_VSN" ] \
    || fail "missing $RELEASE_ROOT/erts-$ERTS_VSN — 'make release' didn't produce expected layout"
[ -f "$OTP_SRC/erts/emulator/zstd/obj/aarch64-apple-iossimulator/opt/libzstd.a" ] \
    || fail "missing libzstd.a — boot build incomplete"

log "done. Next: scripts/release/tarball_ios_sim.sh"
