#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${BUILD_DIR:-$ROOT_DIR/build/macos}"
OBJ_DIR="$BUILD_DIR/obj"
GEN_DIR="$BUILD_DIR/gen"
INCLUDE_DIR="$BUILD_DIR/include"

BREW_PREFIX="$(brew --prefix)"
LIBUV_DIR="$(brew --prefix libuv)"
LIBUSB_DIR="$(brew --prefix libusb)"
OPENSSL_DIR="$(brew --prefix openssl@3)"
LZ4_DIR="$(brew --prefix lz4)"

for path in "$LIBUV_DIR/include/uv.h" "$LIBUSB_DIR/include/libusb-1.0/libusb.h" \
            "$OPENSSL_DIR/include/openssl/evp.h" "$LZ4_DIR/include/lz4.h"; do
    if [[ ! -f "$path" ]]; then
        echo "missing dependency file: $path" >&2
        echo "run: brew install libuv libusb lz4 openssl@3" >&2
        exit 1
    fi
done

BCF_DIR="${BCF_DIR:-$BUILD_DIR/third_party_bounds_checking_function}"
if [[ ! -f "$BCF_DIR/include/securec.h" ]]; then
    mkdir -p "$BUILD_DIR/bcf-src"
    curl -fsSL -o "$BUILD_DIR/bcf.zip" \
        "https://gitee.com/openharmony/third_party_bounds_checking_function/repository/archive/master.zip"
    unzip -q -o "$BUILD_DIR/bcf.zip" -d "$BUILD_DIR/bcf-src"
    BCF_DIR="$(find "$BUILD_DIR/bcf-src" -maxdepth 2 -type d -name '*bounds_checking_function*' | head -n 1)"
fi

mkdir -p "$OBJ_DIR" "$GEN_DIR" "$INCLUDE_DIR/libusb" "$BUILD_DIR/securec"
ln -sf "$LIBUSB_DIR/include/libusb-1.0/libusb.h" "$INCLUDE_DIR/libusb.h"
ln -sf "$LIBUSB_DIR/include/libusb-1.0/libusb.h" "$INCLUDE_DIR/libusb/libusb.h"

for src in "$BCF_DIR"/src/*.c; do
    clang -c -O2 -I"$BCF_DIR/include" -I"$BCF_DIR" "$src" -o \
        "$BUILD_DIR/securec/$(basename "$src").o"
done
ar rcs "$BUILD_DIR/libsecurec.a" "$BUILD_DIR"/securec/*.o

cd "$ROOT_DIR"
python3 scripts/hdc_hash_gen.py -f hdc_hash_gen.h -i "$ROOT_DIR/" -o "$GEN_DIR/" >/dev/null

CXXFLAGS=(
    -std=c++17 -O0 -g -Wno-deprecated-declarations -Wno-unused-parameter -Wno-sign-compare
    -Wno-c++11-narrowing -Wno-vla-cxx-extension
    -DHDC_HOST -DHARMONY_PROJECT -DUSE_CONFIG_UV_THREADS -DSIZE_THREAD_POOL=128 -DHOST_MAC
    -DOPENSSL_SUPPRESS_DEPRECATED -DHDC_SUPPORT_ENCRYPT_TCP -DHDC_SUPPORT_UART
    -I"$ROOT_DIR/src/common" -I"$ROOT_DIR/src/host" -I"$GEN_DIR" -I"$INCLUDE_DIR"
    -I"$LIBUV_DIR/include" -I"$OPENSSL_DIR/include" -I"$LZ4_DIR/include" -I"$BCF_DIR/include"
)

COMMON_SOURCES=(
    src/common/async_cmd.cpp src/common/auth.cpp src/common/base.cpp src/common/channel.cpp
    src/common/circle_buffer.cpp src/common/compress.cpp src/common/decompress.cpp src/common/entry.cpp
    src/common/file.cpp src/common/file_descriptor.cpp src/common/forward.cpp src/common/header.cpp
    src/common/heartbeat.cpp src/common/server_cmd_log.cpp src/common/session.cpp src/common/hdc_ssl.cpp
    src/common/task.cpp src/common/tcp.cpp src/common/tlv.cpp src/common/transfer.cpp src/common/usb.cpp
    src/common/uart.cpp src/common/uv_status.cpp
)
HOST_SOURCES=(
    src/host/client.cpp src/host/ext_client.cpp src/host/host_app.cpp src/host/host_forward.cpp
    src/host/host_shell_option.cpp src/host/host_ssl.cpp src/host/host_tcp.cpp src/host/host_unity.cpp
    src/host/host_updater.cpp src/host/host_usb.cpp src/host/host_uart.cpp src/host/main.cpp
    src/host/server.cpp src/host/server_for_client.cpp src/host/translate.cpp
)

for src in "${COMMON_SOURCES[@]}" "${HOST_SOURCES[@]}"; do
    obj="$OBJ_DIR/${src//\//_}.o"
    clang++ "${CXXFLAGS[@]}" -c "$src" -o "$obj"
done

clang++ "$OBJ_DIR"/*.o "$BUILD_DIR/libsecurec.a" \
    -L"$LIBUV_DIR/lib" -luv \
    -L"$OPENSSL_DIR/lib" -lcrypto -lssl \
    -L"$LZ4_DIR/lib" -llz4 \
    -L"$LIBUSB_DIR/lib" -lusb-1.0 \
    -lpthread -ldl -framework CoreFoundation -framework IOKit -framework Security \
    -o "$BUILD_DIR/hdc"

echo "built: $BUILD_DIR/hdc"
