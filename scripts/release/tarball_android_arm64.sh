#!/usr/bin/env bash
# scripts/release/tarball_android_arm64.sh
# Stage and tar the Android arm64 OTP runtime. Mirrors
# Step 2 (arm64) of build_release.md.
#
# Inputs (env or default):
#   OTP_SRC        — OTP source checkout (default: ~/code/otp)
#   OTP_RELEASE    — Android arm64 install dir (default: /tmp/otp-android)
#   HASH, OUT_DIR — see _lib.sh
#
# Output:
#   $OUT_DIR/otp-android-$HASH.$OTP_ARCHIVE_EXT

set -euo pipefail

cd "$(dirname "$0")"
source ./_lib.sh

: "${OTP_RELEASE:=/tmp/otp-android}"

[ -d "$OTP_RELEASE" ] || fail "missing $OTP_RELEASE — cross-compile Android arm64 first"

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

log "OTP_SRC=$OTP_SRC, OTP_RELEASE=$OTP_RELEASE, ERTS_VSN=$ERTS_VSN, HASH=$HASH"

cp -r "$OTP_RELEASE/." "$STAGE"

# Extra static libs.
ERTS_LIB="$STAGE/erts-$ERTS_VSN/lib"
cp "$OTP_SRC/erts/emulator/zstd/obj/aarch64-unknown-linux-android/opt/libzstd.a"  "$ERTS_LIB/"
cp "$OTP_SRC/erts/emulator/pcre/obj/aarch64-unknown-linux-android/opt/libepcre.a" "$ERTS_LIB/"
cp "$OTP_SRC/erts/emulator/ryu/obj/aarch64-unknown-linux-android/opt/libryu.a"    "$ERTS_LIB/"
cp "$OTP_SRC/lib/asn1/priv/lib/aarch64-unknown-linux-android/asn1rt_nif.a"        "$ERTS_LIB/"

# Required headers.
ERTS_INC="$STAGE/erts-$ERTS_VSN/include"
mkdir -p "$ERTS_INC"
cp "$OTP_SRC/erts/emulator/beam/erl_nif.h"                                          "$ERTS_INC/"
cp "$OTP_SRC/erts/emulator/beam/erl_nif_api_funcs.h"                                "$ERTS_INC/"
cp "$OTP_SRC/erts/emulator/beam/erl_drv_nif.h"                                      "$ERTS_INC/"
cp "$OTP_SRC/erts/include/aarch64-unknown-linux-android/erl_int_sizes_config.h"     "$ERTS_INC/"
cp "$OTP_SRC/erts/include/erl_fixed_size_int_types.h"                               "$ERTS_INC/"

bundle_elixir_stdlib "$STAGE"

TARBALL="$OUT_DIR/otp-android-$HASH.$OTP_ARCHIVE_EXT"
BASE=$(basename "$STAGE")
log "creating $TARBALL..."
tar_create "$TARBALL" -C "$(dirname "$STAGE")" "$BASE"

log "verifying contents..."
verify_present() {
    tar_list "$TARBALL" | grep -q "$1" || fail "missing $1"
}
verify_present "erts-$ERTS_VSN"
verify_present "lib/elixir/ebin/elixir.app"

log "done: $TARBALL ($(du -h "$TARBALL" | cut -f1))"
