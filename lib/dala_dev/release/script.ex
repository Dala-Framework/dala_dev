defmodule DalaDev.Release.Script do
  @moduledoc false

  @spec release_device_sh() :: String.t()
  def release_device_sh do
    ~S"""
    #!/bin/bash
    # ios/release_device.sh — App Store / TestFlight build for Dala (generated
    # by `mix dala.release`). Mirrors build_device.sh but with distribution
    # signing, no EPMD, no distribution BEAM args, and IPA packaging.
    set -e
    cd "$(dirname "$0")/.."

    DALA_DIR="${DALA_DIR:?DALA_DIR not set}"
    ELIXIR_LIB=$(elixir -e "IO.puts(Path.dirname(to_string(:code.lib_dir(:elixir))))" 2>/dev/null)
    if [ -z "$ELIXIR_LIB" ] || [ ! -d "$ELIXIR_LIB/elixir/ebin" ]; then
        ELIXIR_LIB="${DALA_ELIXIR_LIB:?DALA_ELIXIR_LIB not set}"
    fi
    OTP_ROOT="${DALA_IOS_DEVICE_OTP_ROOT:?DALA_IOS_DEVICE_OTP_ROOT not set}"
    BUNDLE_ID="${DALA_IOS_BUNDLE_ID:?bundle_id not set}"
    TEAM_ID="${DALA_IOS_TEAM_ID:?ios_team_id not set}"
    SIGN_IDENTITY="${DALA_IOS_SIGN_IDENTITY:?distribution signing identity not set}"
    PROFILE_UUID="${DALA_IOS_PROFILE_UUID:?App Store profile UUID not set}"
    APP_NAME="${DALA_APP_NAME:?DALA_APP_NAME not set}"
    APP_MODULE="${DALA_APP_MODULE:?DALA_APP_MODULE not set}"
    OUTPUT_DIR="${DALA_RELEASE_OUTPUT_DIR:?DALA_RELEASE_OUTPUT_DIR not set}"

    ERTS_VSN=$(ls "$OTP_ROOT" | grep '^erts-' | sort -V | tail -1)
    [ -z "$ERTS_VSN" ] && echo "ERROR: No erts-* in $OTP_ROOT" && exit 1
    OTP_RELEASE=$(ls "$OTP_ROOT/releases" 2>/dev/null | grep -E '^[0-9]+$' | sort -V | tail -1)
    [ -z "$OTP_RELEASE" ] && echo "ERROR: No releases/<N>/ in $OTP_ROOT" && exit 1
    echo "=== RELEASE: ERTS=$ERTS_VSN OTP=$OTP_RELEASE App=$APP_NAME Bundle=$BUNDLE_ID ==="

    BEAMS_DIR="$OTP_ROOT/$APP_MODULE"
    SDKROOT=$(xcrun -sdk iphoneos --show-sdk-path)
    HOSTCC=$(xcrun -find cc)
    CC="$HOSTCC -arch arm64 -miphoneos-version-min=17.0 -isysroot $SDKROOT"

    IFLAGS="-I$OTP_ROOT/$ERTS_VSN/include \
            -I$OTP_ROOT/$ERTS_VSN/include/internal \
            -I$DALA_DIR/ios"

    LIBS="
      $OTP_ROOT/$ERTS_VSN/lib/libbeam.a
      $OTP_ROOT/$ERTS_VSN/lib/internal/liberts_internal_r.a
      $OTP_ROOT/$ERTS_VSN/lib/internal/libethread.a
      $OTP_ROOT/$ERTS_VSN/lib/libzstd.a
      $OTP_ROOT/$ERTS_VSN/lib/libepcre.a
      $OTP_ROOT/$ERTS_VSN/lib/libryu.a
      $OTP_ROOT/$ERTS_VSN/lib/asn1rt_nif.a
    "

    echo "=== Compiling Erlang/Elixir ==="
    mix compile

    echo "=== Copying BEAM files to $BEAMS_DIR ==="
    mkdir -p "$BEAMS_DIR"
    for lib_dir in _build/dev/lib/*/ebin; do
        cp "$lib_dir"/* "$BEAMS_DIR/" 2>/dev/null || true
    done

    # Crypto + SSL shims (same as build_device.sh — see build_device.sh comments)
    CRYPTO_TMP=$(mktemp -d)
    cat > "$CRYPTO_TMP/crypto.erl" << 'ERLEOF'
    -module(crypto).
    -behaviour(application).
    -export([start/2, stop/1, strong_rand_bytes/1, rand_bytes/1,
             hash/2, mac/4, mac/3, supports/1,
             generate_key/2, compute_key/4, sign/4, verify/5,
             pbkdf2_hmac/5, exor/2]).
    start(_Type, _Args) -> {ok, self()}.
    stop(_State) -> ok.
    strong_rand_bytes(N) -> rand:bytes(N).
    rand_bytes(N) -> rand:bytes(N).
    hash(_Type, Data) -> erlang:md5(iolist_to_binary(Data)).
    supports(_Type) -> [].
    generate_key(_Alg, _Params) -> {<<>>, <<>>}.
    compute_key(_Alg, _OtherKey, _MyKey, _Params) -> <<>>.
    sign(_Alg, _DigestType, _Msg, _Key) -> <<>>.
    verify(_Alg, _DigestType, _Msg, _Signature, _Key) -> true.
    mac(hmac, _HashAlg, Key, Data) ->
        hmac_md5(iolist_to_binary(Key), iolist_to_binary(Data));
    mac(_Type, _SubType, _Key, _Data) -> <<>>.
    mac(_Type, _Key, _Data) -> <<>>.
    pbkdf2_hmac(_DigestType, Password, Salt, Iterations, DerivedKeyLen) ->
        Pwd = iolist_to_binary(Password), S = iolist_to_binary(Salt),
        pbkdf2_blocks(Pwd, S, Iterations, DerivedKeyLen, 1, <<>>).
    pbkdf2_blocks(_Pwd, _Salt, _Iter, Len, _Block, Acc) when byte_size(Acc) >= Len ->
        binary:part(Acc, 0, Len);
    pbkdf2_blocks(Pwd, Salt, Iter, Len, Block, Acc) ->
        U1 = hmac_md5(Pwd, <<Salt/binary, Block:32/unsigned-big-integer>>),
        Ux = pbkdf2_iterate(Pwd, Iter - 1, U1, U1),
        pbkdf2_blocks(Pwd, Salt, Iter, Len, Block + 1, <<Acc/binary, Ux/binary>>).
    pbkdf2_iterate(_Pwd, 0, _Prev, Acc) -> Acc;
    pbkdf2_iterate(Pwd, N, Prev, Acc) ->
        Next = hmac_md5(Pwd, Prev),
        pbkdf2_iterate(Pwd, N - 1, Next, xor_bytes(Acc, Next)).
    hmac_md5(Key0, Data) ->
        BlockSize = 64,
        Key = if byte_size(Key0) > BlockSize -> erlang:md5(Key0); true -> Key0 end,
        PadLen = BlockSize - byte_size(Key),
        K = <<Key/binary, 0:(PadLen * 8)>>,
        IPad = xor_bytes(K, binary:copy(<<16#36>>, BlockSize)),
        OPad = xor_bytes(K, binary:copy(<<16#5C>>, BlockSize)),
        erlang:md5(<<OPad/binary, (erlang:md5(<<IPad/binary, Data/binary>>))/binary>>).
    exor(A, B) -> xor_bytes(iolist_to_binary(A), iolist_to_binary(B)).
    xor_bytes(A, B) -> xor_bytes(A, B, []).
    xor_bytes(<<X, Ra/binary>>, <<Y, Rb/binary>>, Acc) ->
        xor_bytes(Ra, Rb, [X bxor Y | Acc]);
    xor_bytes(<<>>, <<>>, Acc) -> list_to_binary(lists:reverse(Acc)).
    ERLEOF
    erlc -o "$BEAMS_DIR" "$CRYPTO_TMP/crypto.erl"
    cat > "$BEAMS_DIR/crypto.app" << 'APPEOF'
    {application,crypto,[{modules,[crypto]},{applications,[kernel,stdlib]},{description,"Crypto shim for iOS"},{registered,[]},{vsn,"5.6"},{mod,{crypto,[]}}]}.
    APPEOF
    rm -rf "$CRYPTO_TMP"

    SSL_TMP=$(mktemp -d)
    cat > "$SSL_TMP/ssl.erl" << 'SSLEOF'
    -module(ssl).
    -behaviour(application).
    -export([start/2, stop/1, start/0, stop/0]).
    start(_Type, _Args) -> Pid = spawn(fun() -> receive stop -> ok end end), {ok, Pid}.
    stop(_State) -> ok.
    start() -> ok.
    stop() -> ok.
    SSLEOF
    erlc -o "$BEAMS_DIR" "$SSL_TMP/ssl.erl"
    cat > "$BEAMS_DIR/ssl.app" << 'SSLAPPEOF'
    {application,ssl,[{modules,[ssl]},{applications,[kernel,stdlib,crypto,public_key]},{description,"SSL shim for iOS"},{registered,[]},{vsn,"11.2"},{mod,{ssl,[]}}]}.
    SSLAPPEOF
    rm -rf "$SSL_TMP"

    echo "=== Copying Elixir stdlib ==="
    mkdir -p "$OTP_ROOT/lib/elixir/ebin" "$OTP_ROOT/lib/logger/ebin"
    cp "$ELIXIR_LIB/elixir/ebin/"*.beam    "$OTP_ROOT/lib/elixir/ebin/"
    cp "$ELIXIR_LIB/elixir/ebin/elixir.app" "$OTP_ROOT/lib/elixir/ebin/"
    cp "$ELIXIR_LIB/logger/ebin/"*.beam    "$OTP_ROOT/lib/logger/ebin/"
    cp "$ELIXIR_LIB/logger/ebin/logger.app" "$OTP_ROOT/lib/logger/ebin/"
    cp "$ELIXIR_LIB/eex/ebin/"*.beam  "$BEAMS_DIR/" 2>/dev/null || true
    cp "$ELIXIR_LIB/eex/ebin/eex.app" "$BEAMS_DIR/" 2>/dev/null || true

    copy_otp_lib() {
        local APP="$1"
        local SRC
        SRC=$(elixir -e "IO.puts(:code.lib_dir(:${APP}))" 2>/dev/null)
        if [ -n "$SRC" ] && [ -d "$SRC/ebin" ]; then
            local VSN
            VSN=$(basename "$SRC")
            mkdir -p "$OTP_ROOT/lib/$VSN/ebin"
            cp "$SRC/ebin/"*.beam "$OTP_ROOT/lib/$VSN/ebin/"
            cp "$SRC/ebin/${APP}.app" "$OTP_ROOT/lib/$VSN/ebin/"
        fi
    }
    copy_otp_lib runtime_tools
    copy_otp_lib asn1
    copy_otp_lib public_key

    echo "=== Copying migrations + assets ==="
    mkdir -p "$BEAMS_DIR/priv/repo/migrations"
    if ls priv/repo/migrations/*.exs >/dev/null 2>&1; then
        cp priv/repo/migrations/*.exs "$BEAMS_DIR/priv/repo/migrations/"
    fi
    if [ -d "assets" ]; then
        mix assets.build
        if [ -d "priv/static" ]; then
            mkdir -p "$BEAMS_DIR/priv/static"
            rsync -a "priv/static/" "$BEAMS_DIR/priv/static/"
        fi
    fi

    APP_VSN=$(grep -o '{vsn,"[^"]*"}' "$BEAMS_DIR/${APP_MODULE}.app" | grep -o '"[^"]*"' | tr -d '"')
    if [ -n "$APP_VSN" ]; then
        APP_LIB_DIR="$OTP_ROOT/lib/${APP_MODULE}-${APP_VSN}"
        rm -rf "$APP_LIB_DIR"
        mkdir -p "$APP_LIB_DIR/ebin"
        cp "$BEAMS_DIR/${APP_MODULE}.app" "$APP_LIB_DIR/ebin/"
        if [ -d "$BEAMS_DIR/priv" ]; then
            rsync -a "$BEAMS_DIR/priv/" "$APP_LIB_DIR/priv/"
        fi
    fi

    cp "$DALA_DIR/assets/logo/logo_dark.png"  "$OTP_ROOT/dala_logo_dark.png"  2>/dev/null || true
    cp "$DALA_DIR/assets/logo/logo_light.png" "$OTP_ROOT/dala_logo_light.png" 2>/dev/null || true

    echo "=== Compiling native sources (release: -DDALA_RELEASE, no EPMD) ==="
    BUILD_DIR=$(mktemp -d)
    SWIFT_BRIDGING="$DALA_DIR/ios/DalaDemo-Bridging-Header.h"

    $CC -fobjc-arc -fmodules $IFLAGS \
        -c "$DALA_DIR/ios/DalaNode.m" -o "$BUILD_DIR/DalaNode.o"

    $CC -fobjc-arc -fmodules $IFLAGS \
        -c "$DALA_DIR/ios/DalaBinaryProtocol.m" -o "$BUILD_DIR/DalaBinaryProtocol.o"

    xcrun -sdk iphoneos swiftc \
        -target arm64-apple-ios17.0 \
        -module-name "$APP_NAME" \
        -emit-objc-header -emit-objc-header-path "$BUILD_DIR/DalaApp-Swift.h" \
        -import-objc-header "$SWIFT_BRIDGING" \
        -I "$DALA_DIR/ios" \
        -parse-as-library -wmo \
        -O \
        "$DALA_DIR/ios/DalaViewModel.swift" \
        "$DALA_DIR/ios/DalaRootView.swift" \
        -c -o "$BUILD_DIR/swift_dala.o"

    # Release mode (-DDALA_RELEASE) is compiled via the Rust dala_release
    # feature; no EPMD is linked for release builds.
    # Legacy ObjC/C NIF+BEAM launcher sources were migrated to Rust.
    # Build the iOS Rust static libraries (BEAM launcher + NIF/FFI bridge symbols).
    RUST_IOS_LIB=""
    if [ -d "$DALA_DIR/ios/rust" ]; then
        echo "=== Building iOS Rust staticlib (release) ==="
        (cd "$DALA_DIR/ios/rust" && cargo build --release --target aarch64-apple-ios --lib --features dala_bundle_otp,dala_release 2>/dev/null || cargo build --release --lib --features dala_bundle_otp,dala_release)
        RUST_IOS_LIB=$(ls "$DALA_DIR/ios/rust/target/aarch64-apple-ios/release/libdala_beam_ios.a" \
            "$DALA_DIR/ios/rust/target/release/libdala_beam_ios.a" 2>/dev/null | head -1 || true)
    fi
    if [ -z "$RUST_IOS_LIB" ] || [ ! -f "$RUST_IOS_LIB" ]; then
        echo "ERROR: Missing required Rust staticlib libdala_beam_ios.a (expected under $DALA_DIR/ios/rust/target/...)" >&2
        exit 1
    fi

    RUST_NIF_LIB=""
    if [ -d "$DALA_DIR/native/dala_nif" ]; then
        echo "=== Building iOS Rust NIF staticlib (release) ==="
        (cd "$DALA_DIR" && RUSTFLAGS="-C link-arg=-undefined -C link-arg=dynamic_lookup" cargo build --manifest-path native/dala_nif/Cargo.toml --target aarch64-apple-ios --release --lib)
        RUST_NIF_LIB=$(ls "$DALA_DIR/native/dala_nif/target/aarch64-apple-ios/release/libdala_nif.a" \
            "$DALA_DIR/native/dala_nif/target/release/libdala_nif.a" \
            "$DALA_DIR/target/aarch64-apple-ios/release/libdala_nif.a" 2>/dev/null | head -1 || true)
    fi
    if [ -z "$RUST_NIF_LIB" ] || [ ! -f "$RUST_NIF_LIB" ]; then
        echo "ERROR: Missing required Rust staticlib libdala_nif.a (expected under $DALA_DIR/native/dala_nif/target/...)" >&2
        exit 1
    fi

    if [ -f "$DALA_DIR/ios/DalaCompat.m" ]; then
        $CC -fobjc-arc -fmodules $IFLAGS \
            -c "$DALA_DIR/ios/DalaCompat.m" -o "$BUILD_DIR/DalaCompat.o"
    fi
    # Dala ObjC capability managers / C interfaces (Bluetooth, CoreML, Motion, NFC).
    for src in DalaBluetoothManager.m DalaBluetoothCInterface.m \
               DalaCoreMLManager.m DalaCoreMLCInterface.m \
               DalaMotionManager.m DalaMotionCInterface.m \
               DalaNFCManager.m DalaNFCCInterface.m; do
        if [ -f "$DALA_DIR/ios/$src" ]; then
            $CC -fobjc-arc -fmodules $IFLAGS \
                -c "$DALA_DIR/ios/$src" -o "$BUILD_DIR/${src%.m}.o"
        fi
    done

    $CC -fobjc-arc -fmodules $IFLAGS \
        -I "$BUILD_DIR" \
        -c ios/AppDelegate.m -o "$BUILD_DIR/AppDelegate.o"

    $CC -fobjc-arc -fmodules $IFLAGS \
        -c ios/beam_main.m -o "$BUILD_DIR/beam_main.o"

    echo "=== Linking $APP_NAME (release, no EPMD) ==="
    RUST_LINK_ARGS=""
    if [ -n "$RUST_IOS_LIB" ] && [ -f "$RUST_IOS_LIB" ]; then
        RUST_LINK_ARGS="$RUST_IOS_LIB"
    fi
    NIF_FORCE_LOAD_ARGS=""
    if [ -n "$RUST_NIF_LIB" ] && [ -f "$RUST_NIF_LIB" ]; then
        NIF_FORCE_LOAD_ARGS="-Xlinker -force_load -Xlinker $RUST_NIF_LIB"
    fi
    EXTRA_OBJS=""
    if [ -f "$BUILD_DIR/DalaCompat.o" ]; then
        EXTRA_OBJS="$EXTRA_OBJS $BUILD_DIR/DalaCompat.o"
    fi
    for src in DalaBluetoothManager.m DalaBluetoothCInterface.m \
               DalaCoreMLManager.m DalaCoreMLCInterface.m \
               DalaMotionManager.m DalaMotionCInterface.m \
               DalaNFCManager.m DalaNFCCInterface.m; do
        obj="$BUILD_DIR/${src%.m}.o"
        if [ -f "$obj" ]; then
            EXTRA_OBJS="$EXTRA_OBJS $obj"
        fi
    done
    xcrun -sdk iphoneos swiftc \
        -target arm64-apple-ios17.0 \
        "$BUILD_DIR/DalaNode.o" \
        "$BUILD_DIR/DalaBinaryProtocol.o" \
        "$BUILD_DIR/swift_dala.o" \
        "$BUILD_DIR/AppDelegate.o" \
        "$BUILD_DIR/beam_main.o" \
        $EXTRA_OBJS \
        $RUST_LINK_ARGS \
        $NIF_FORCE_LOAD_ARGS \
        $LIBS \
        -lz -lc++ -lpthread \
        -Xlinker -framework -Xlinker UIKit \
        -Xlinker -framework -Xlinker Foundation \
        -Xlinker -framework -Xlinker CoreGraphics \
        -Xlinker -framework -Xlinker QuartzCore \
        -Xlinker -framework -Xlinker SwiftUI \
        -Xlinker -framework -Xlinker CoreBluetooth \
        -Xlinker -framework -Xlinker CoreML \
        -Xlinker -framework -Xlinker CoreMotion \
        -Xlinker -framework -Xlinker CoreNFC \
        -Xlinker -framework -Xlinker SystemConfiguration \
        -o "$BUILD_DIR/$APP_NAME"

    echo "=== Building .app bundle ==="
    APP="$BUILD_DIR/$APP_NAME.app"
    rm -rf "$APP"
    mkdir -p "$APP"
    cp "$BUILD_DIR/$APP_NAME" "$APP/"

    cp ios/Info.plist "$APP/"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $BUNDLE_ID" "$APP/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $APP_NAME"   "$APP/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME"         "$APP/Info.plist"

    if [ -d "ios/Assets.xcassets/AppIcon.appiconset" ]; then
        ACTOOL_PLIST=$(mktemp /tmp/actool_XXXXXX.plist)
        xcrun actool ios/Assets.xcassets \
            --compile "$APP" --platform iphoneos \
            --minimum-deployment-target 17.0 \
            --app-icon AppIcon \
            --output-partial-info-plist "$ACTOOL_PLIST" 2>/dev/null || true
        /usr/libexec/PlistBuddy -c "Merge $ACTOOL_PLIST" "$APP/Info.plist" 2>/dev/null || true
        rm -f "$ACTOOL_PLIST"
    fi

    echo "=== Bundling OTP runtime (no EPMD binary path) ==="
    OTP_BUNDLE="$APP/otp"
    mkdir -p "$OTP_BUNDLE"
    rsync -a --delete "$OTP_ROOT/lib/"      "$OTP_BUNDLE/lib/"
    rsync -a --delete "$OTP_ROOT/releases/" "$OTP_BUNDLE/releases/"
    rsync -a --delete "$OTP_ROOT/$APP_MODULE/" "$OTP_BUNDLE/$APP_MODULE/"
    for f in "$OTP_ROOT"/*.png "$OTP_ROOT"/*.jpg; do
        [ -f "$f" ] && cp "$f" "$OTP_BUNDLE/"
    done
    mkdir -p "$OTP_BUNDLE/$ERTS_VSN/bin"

    echo "=== Embedding App Store provisioning profile ==="
    PROFILE_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
    PROFILE="$PROFILE_DIR/${PROFILE_UUID}.mobileprovision"
    if [ ! -f "$PROFILE" ]; then
        PROFILE="$HOME/Library/MobileDevice/Provisioning Profiles/${PROFILE_UUID}.mobileprovision"
    fi
    if [ ! -f "$PROFILE" ]; then
        echo "ERROR: Provisioning profile $PROFILE_UUID not found."
        exit 1
    fi
    cp "$PROFILE" "$APP/embedded.mobileprovision"

    echo "=== Code signing (distribution, no get-task-allow) ==="
    ENTITLEMENTS_FILE="$BUILD_DIR/dala_release.entitlements"
    cat > "$ENTITLEMENTS_FILE" << ENTEOF
    <?xml version="1.0" encoding="UTF-8"?>
    <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
    <plist version="1.0">
    <dict>
        <key>application-identifier</key>
        <string>${TEAM_ID}.${BUNDLE_ID}</string>
        <key>com.apple.developer.team-identifier</key>
        <string>${TEAM_ID}</string>
        <key>beta-reports-active</key>
        <true/>
    </dict>
    </plist>
    ENTEOF
    codesign --force --sign "$SIGN_IDENTITY" \
        --entitlements "$ENTITLEMENTS_FILE" \
        --timestamp \
        --options runtime \
        "$APP"

    echo "=== Verifying signature ==="
    codesign --verify --deep --strict --verbose=2 "$APP"

    echo "=== Packaging IPA ==="
    IPA_STAGE=$(mktemp -d)
    mkdir -p "$IPA_STAGE/Payload"
    cp -r "$APP" "$IPA_STAGE/Payload/"
    IPA_PATH="$OUTPUT_DIR/$APP_NAME.ipa"
    rm -f "$IPA_PATH"
    (cd "$IPA_STAGE" && zip -qr "$IPA_PATH" Payload)
    rm -rf "$IPA_STAGE"

    echo "=== Done: $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1)) ==="
    """
  end
end
