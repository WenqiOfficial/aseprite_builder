#!/usr/bin/env bash
set -euo pipefail

download() {
  curl --fail --silent --show-error --location --retry 3 --output "$2" "$1"
}

case "$1" in
  source)
    download "$ASEPRITE_SOURCE_URL" aseprite-source.zip
    if [[ -n "$ASEPRITE_SOURCE_SHA256" ]]; then
      checksum=$(cmake -E sha256sum aseprite-source.zip)
      if [[ "${checksum%% *}" != "$ASEPRITE_SOURCE_SHA256" ]]; then
        printf 'Aseprite source ZIP failed SHA-256 verification.\n' >&2
        exit 1
      fi
    fi
    mkdir -p aseprite
    (cd aseprite && cmake -E tar xf ../aseprite-source.zip)
    rm aseprite-source.zip

    skia_url=$(bash aseprite/laf/misc/skia-url.sh release "$RUNNER_OS" "$ARCH")
    if [[ ! "$skia_url" =~ ^https://github.com/aseprite/skia/releases/download/([0-9A-Za-z._-]+)/(Skia-[0-9A-Za-z._-]+)\.zip$ ]]; then
      printf 'Unexpected Skia URL: %s\n' "$skia_url" >&2
      exit 1
    fi
    printf 'skia_url=%s\nskia_key=%s-%s\n' "$skia_url" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" >> "$GITHUB_OUTPUT"
    ;;
  skia)
    download "$SKIA_URL" skia.zip
    mkdir -p skia
    (cd skia && cmake -E tar xf ../skia.zip)
    rm skia.zip
    ;;
  compile)
    skia_dir="$PWD/skia"
    platform_flags=()
    case "$RUNNER_OS" in
      Linux)
        export CC=clang CXX=clang++
        platform_flags+=('-DCMAKE_CXX_FLAGS=-stdlib=libstdc++' '-DCMAKE_EXE_LINKER_FLAGS=-stdlib=libstdc++')
        ;;
      macOS)
        if [[ "$ARCH" == arm64 ]]; then
          platform_flags+=(-DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 -DPNG_ARM_NEON=on)
        else
          platform_flags+=(-DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=10.14)
        fi
        platform_flags+=("-DCMAKE_OSX_SYSROOT=$(xcrun --sdk macosx --show-sdk-path)")
        ;;
      Windows)
        skia_dir=$(cygpath -am "$skia_dir")
        # libarchive can otherwise pick up a runner-installed OpenSSL import library.
        platform_flags+=(-DCMAKE_C_COMPILER=cl -DCMAKE_CXX_COMPILER=cl -DENABLE_CCACHE=OFF
          -DENABLE_OPENSSL=OFF -DENABLE_CNG=ON -DCMAKE_USE_SCHANNEL=ON
          -DCURL_USE_SCHANNEL=ON -DCMAKE_USE_OPENSSL=OFF -DCURL_USE_OPENSSL=OFF)
        ;;
    esac
    skia_lib_dir="$skia_dir/out/Release-$ARCH"
    skia_lib=libskia.a
    if [[ "$RUNNER_OS" == Windows ]]; then
      skia_lib=skia.lib
    fi
    test -s "$skia_lib_dir/$skia_lib"

    cmake -S aseprite -B build -G Ninja \
      -DCMAKE_BUILD_TYPE=Release -DCMAKE_POLICY_VERSION_MINIMUM=3.5 \
      -DLAF_BACKEND=skia -DUSE_SHARED_CURL=OFF \
      "-DSKIA_DIR=$skia_dir" "-DSKIA_LIBRARY_DIR=$skia_lib_dir" "-DSKIA_LIBRARY=$skia_lib_dir/$skia_lib" \
      "${platform_flags[@]}"
    cmake --build build --target aseprite
    ;;
  package)
    data=build/bin/data
    if [[ "$RUNNER_OS" == macOS ]]; then
      data=build/bin/Aseprite.app/Contents/Resources/data
    fi
    test -s "$data/strings/en.ini"

    download "https://codeload.github.com/aseprite/strings/tar.gz/$STRINGS_REF" translations.tar.gz
    mkdir translations
    tar -xzf translations.tar.gz --strip-components=1 -C translations
    test -s translations/zh_Hans.ini
    test -s translations/zh_Hant.ini
    for translation in translations/*.ini; do
      locale=${translation##*/}
      if [[ ! -e "$data/strings/$locale" ]]; then
        cp "$translation" "$data/strings/$locale"
      fi
    done
    cp translations/LICENSE.txt "$data/strings/LICENSE-translations.txt"
    cp translations/README.md "$data/strings/AUTHORS-translations.md"

    mkdir -p dist
    cd build/bin
    archive="../../dist/$PACKAGE_NAME"
    case "$RUNNER_OS" in
      Windows)
        dependencies=$(MSYS2_ARG_CONV_EXCL='*' dumpbin /DEPENDENTS aseprite.exe)
        if grep -Eiq '^[[:space:]]*(libcrypto|libssl)[^[:space:]]*\.dll' <<< "$dependencies"; then
          printf '%s\nAseprite linked against an unexpected OpenSSL DLL.\n' "$dependencies" >&2
          exit 1
        fi
        printf '# Portable Aseprite\n' > aseprite.ini
        cmake -E tar cf "$archive" --format=zip aseprite.exe aseprite.ini data
        ;;
      Linux)
        zip -qr "$archive" aseprite data
        ;;
      macOS)
        codesign --force --sign - Aseprite.app
        ditto -c -k --keepParent Aseprite.app "$archive"
        ;;
    esac
    test -s "$archive"
    ;;
  *)
    printf 'Usage: %s {source|skia|compile|package}\n' "$0" >&2
    exit 2
    ;;
esac
