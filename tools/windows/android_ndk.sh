#!/bin/bash
# Builds libGMSfxr.so for Android (arm64-v8a, armeabi-v7a, x86_64) straight with the NDK's clang, for a machine
# that has an NDK but no CMake. Same sources and flags as the CMake presets android-<abi>-release.
#     ANDROID_NDK_HOME=<NDK folder, r27 or newer> bash tools/windows/cl_android_ndk.sh       (Git Bash on Windows, or Linux/Mac)
set -e -o pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
NDK="${ANDROID_NDK_HOME:?set ANDROID_NDK_HOME to the NDK folder}"
BIN=$(ls -d "$NDK"/toolchains/llvm/prebuilt/*/bin | head -1)
CXX="$BIN/clang++"; [ -f "$CXX.exe" ] && CXX="$CXX.exe"
S="$ROOT/source/GMSfxr_gml/extensions/GMSfxr/source"
OUT="$S/../AndroidSource/libs"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
INC="-I$S/code_gen -I$S/code_gen/core -I$S/code_gen/android -I$S/src -I$S/src/native -I$S/src/core"
COMMON="-std=c++17 -O2 -DNDEBUG -fPIC -g -ffp-contract=off -ffunction-sections -fdata-sections -ffile-prefix-map=$S=. -ffile-prefix-map=$ROOT=."
for ABI in arm64-v8a armeabi-v7a x86_64; do
    case $ABI in
        arm64-v8a) TGT=aarch64-linux-android21 ;;
        armeabi-v7a) TGT=armv7a-linux-androideabi21 ;;
        x86_64) TGT=x86_64-linux-android21 ;;
    esac
    echo "== $ABI"
    O="$TMP/$ABI"; mkdir -p "$O"
    export CXX TGT COMMON INC O
    printf '%s\n' "$S"/src/native/*.cpp "$S"/src/core/*.cpp "$S"/code_gen/core/*.cpp "$S"/code_gen/native/*.cpp "$S"/code_gen/android/*.cpp \
        | xargs -P 4 -I{} sh -c '"$CXX" --target=$TGT $COMMON -Wall -Wextra -DOS_ANDROID -DEXTGEN_HAS_JNI=1 $INC -c "$1" -o "$O/$(basename "$1").o"' _ {}
    mkdir -p "$OUT/$ABI"
    "$CXX" --target=$TGT -shared -static-libstdc++ -o "$OUT/$ABI/libGMSfxr.so" "$O"/*.o -llog -landroid \
        -Wl,--exclude-libs,ALL -Wl,--strip-debug -Wl,--gc-sections -Wl,-z,max-page-size=16384 -Wl,--build-id=sha1
    ls -la "$OUT/$ABI/libGMSfxr.so"
done
