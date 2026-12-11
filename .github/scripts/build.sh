#!/usr/bin/env bash
set -euo pipefail

download() {
  curl --fail --silent --show-error --location --retry 3 --output "$2" "$1"
  if [[ -n "${3:-}" ]]; then
    local checksum
    checksum=$(cmake -E sha256sum "$2")
    if [[ "${checksum%% *}" != "$3" ]]; then
      printf '%s failed SHA-256 verification.\n' "$2" >&2
      exit 1
    fi
  fi
}

install_pixel_themes() {
  local data_dir=$1
  local version=1.3.18.1-build-2
  local release_url="https://github.com/TakWolf/aseprite-universal-pixel-theme/releases/download/$version"
  local locale label digest asset extension

  while IFS='|' read -r locale label digest; do
    asset="universal-pixel-theme-$locale-v$version.aseprite-extension"
    extension="$data_dir/extensions/universal-pixel-theme-$locale"
    download "$release_url/$asset" "$asset" "$digest"
    mkdir -p "$extension"
    (cd "$extension" && cmake -E tar xf "$OLDPWD/$asset")
    rm "$asset"

    # Upstream locale variants share package and theme IDs.
    jq --arg suffix "-$locale" --arg label "$label" '
      .name += $suffix
      | .displayName += (" (" + $label + ")")
      | .contributes.themes[].id += $suffix
    ' "$extension/package.json" > "$extension/package.json.tmp"
    mv "$extension/package.json.tmp" "$extension/package.json"
    printf '%s\n' "TakWolf Universal Pixel Theme $version ($locale)" "$release_url/$asset" \
      'The bundle adds a locale suffix to the extension name, display name and theme IDs.' \
      > "$extension/ATTRIBUTION.txt"
  done <<'THEMES'
zh_hans|Simplified Chinese|f8ccefb6c40a3e8698cb1560e1ef4e1e5bf94ea9e10f7dd40d9e55855426d118
zh_hant|Traditional Chinese|3cc6e87d5a388b02e3a542727423e78a1c2e8a60f0921f9353343473b80621c6
ja|Japanese|526b6758b7c8f52b07a6183883d187d33a61767fd93e889a43761e191bcadf65
ko|Korean|5678fe79e63c1cb64b3ef59ffa0bdeb473ad2fb5abc25081c2cd7e479ada7fbe
latin|Latin|c38298a173bb8ce4f05a3d49a53b557aa299a0e489eb28c4f0e3f22c4288505a
THEMES
}

case "$1" in
  source)
    download "$ASEPRITE_SOURCE_URL" aseprite-source.zip "$ASEPRITE_SOURCE_SHA256"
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
    install_pixel_themes "$data"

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
