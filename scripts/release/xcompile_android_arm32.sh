#!/usr/bin/env bash
# scripts/release/xcompile_android_arm32.sh
# Cross-compile OTP for Android arm32 (armeabi-v7a). Mirrors Step 2 (arm32) of build_release.md.
#
# Inputs (env or default):
#   OTP_SRC      — OTP source checkout (default: ~/code/otp)
#   RELEASE_ROOT — install dir to populate (default: /tmp/otp-android-arm32)
#   ANDROID_NDK  — Android NDK root (default: $ANDROID_NDK_HOME or $ANDROID_HOME/ndk/27.0.12077973)
#
# Output:
#   $RELEASE_ROOT/{bin,erts-<vsn>,lib,releases,...}
#   $OTP_SRC/erts/emulator/{zstd,pcre,ryu}/obj/arm-unknown-linux-androideabi/opt/lib*.a
#   /tmp/asn1rt_nif_arm32.a (also copied into release by tarball script when present)
#
# 16 KB page size: exports LDFLAGS for 16 KB ELF alignment (Android 15+ / Play requirement).

set -euo pipefail

cd "$(dirname "$0")"
source ./_lib.sh

: "${RELEASE_ROOT:=/tmp/otp-android-arm32}"
: "${ANDROID_NDK:=${ANDROID_NDK_HOME:-${ANDROID_HOME:-$HOME/Library/Android/sdk}/ndk/27.0.12077973}}"
: "${XCOMP_CONF:=./xcomp/erl-xcomp-arm-android.conf}"

log "OTP_SRC=$OTP_SRC"
log "RELEASE_ROOT=$RELEASE_ROOT"
log "ANDROID_NDK=$ANDROID_NDK"
log "XCOMP_CONF=$XCOMP_CONF"

[ -d "$ANDROID_NDK" ] || fail "Android NDK not found at $ANDROID_NDK (set ANDROID_NDK/ANDROID_NDK_HOME)"
[ -f "$OTP_SRC/$XCOMP_CONF" ] || fail "missing xcomp config: $OTP_SRC/$XCOMP_CONF"

# NDK toolchain setup for OTP xcomp conf (expects NDK_ABI_PLAT and clang on PATH).
NDK_HOST_TAG="$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64"
NDK_BIN="$ANDROID_NDK/toolchains/llvm/prebuilt/$NDK_HOST_TAG/bin"
[ -d "$NDK_BIN" ] || fail "Android NDK LLVM toolchain bin not found at $NDK_BIN (check ANDROID_NDK/NDK host tag)"
export PATH="$NDK_BIN:$PATH"
: "${NDK_ABI_PLAT:=androideabi21}"
export NDK_ABI_PLAT
log "NDK_BIN=$NDK_BIN"
log "NDK_ABI_PLAT=$NDK_ABI_PLAT"

cd "$OTP_SRC"

# 16 KB ELF page alignment for all linked Android binaries (.so executables/NIFs).
# Required for Android 15+ 16 KB page-size compatibility.
export LDFLAGS="${LDFLAGS:+$LDFLAGS }-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384"
export DED_LDFLAGS="${DED_LDFLAGS:+$DED_LDFLAGS }-Wl,-z,max-page-size=16384 -Wl,-z,common-page-size=16384"
log "LDFLAGS=$LDFLAGS"

log "configuring for Android arm32..."
./otp_build configure --xcomp-conf="$XCOMP_CONF"

log "building (this may take a while)..."
./otp_build boot

log "installing to $RELEASE_ROOT..."
rm -rf "$RELEASE_ROOT"
make release RELEASE_ROOT="$RELEASE_ROOT"

# asn1rt_nif.a is not emitted by OTP build system for arm32; build manually.
NDK_BIN="$ANDROID_NDK/toolchains/llvm/prebuilt/$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64/bin"
ASN1_OUT="/tmp/asn1rt_nif_arm32.a"
log "building asn1rt_nif.a for arm32..."
"$NDK_BIN/armv7a-linux-androideabi21-clang" \
  -march=armv7-a -mfloat-abi=softfp -mthumb \
  -fvisibility=hidden -fno-common -fno-strict-aliasing \
  -fstack-protector-strong -O2 \
  -I "$OTP_SRC/erts/arm-unknown-linux-androideabi" \
  -I "$OTP_SRC/erts/include/arm-unknown-linux-androideabi" \
  -I "$OTP_SRC/erts/emulator/beam" \
  -I "$OTP_SRC/erts/include" \
  -DHAVE_CONFIG_H \
  -DSTATIC_ERLANG_NIF_LIBNAME=asn1rt_nif \
  -c "$OTP_SRC/lib/asn1/c_src/asn1_erl_nif.c" \
  -o /tmp/asn1rt_nif_arm32.o
"$NDK_BIN/llvm-ar" rc "$ASN1_OUT" /tmp/asn1rt_nif_arm32.o
"$NDK_BIN/llvm-ranlib" "$ASN1_OUT"
log "built $ASN1_OUT"

log "verifying outputs..."
[ -d "$RELEASE_ROOT/erts-$ERTS_VSN" ] \
    || fail "missing $RELEASE_ROOT/erts-$ERTS_VSN — 'make release' didn't produce expected layout"
[ -f "$OTP_SRC/erts/emulator/zstd/obj/arm-unknown-linux-androideabi/opt/libzstd.a" ] \
    || fail "missing libzstd.a — boot build incomplete"

# Verify 16 KB alignment of all shipped ERTS ELF binaries (including executables
# without .so suffix such as erl_child_setup/epmd/inet_gethost).
CHECKER="$(cd "$(dirname "$0")" && pwd)/check_android_16kb.py"
[ -f "$CHECKER" ] || fail "missing 16 KB alignment checker: $CHECKER"
log "checking ELF 16 KB alignment..."
python3 "$CHECKER" "$RELEASE_ROOT/erts-$ERTS_VSN/bin" || fail "16 KB alignment check failed"

log "done. Next: scripts/release/tarball_android_arm32.sh"
