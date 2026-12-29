#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/ModuleCache
mode="${1:---release}"
options=(-O)
sources=(Sources/*.swift)
resources=(Resources/{AppIcon.icns,Extract.js,Home.html,Chapter.html,Reading.css,Lake.svg})
case "$mode" in
    --release)
        name="$(plutil -extract CFBundleDisplayName raw Info.plist)"
        identifier="$(plutil -extract CFBundleIdentifier raw Info.plist)"
        target="$name.app"
        ;;
    --test|--live-test)
        name="字窗本地测试"
        identifier="local.zichuang.reader.test"
        if [[ "$mode" == "--live-test" ]]; then
            name="字窗网页测试"
            identifier="local.zichuang.webcheck"
        fi
        target=".build/$name.app"
        options=(-Onone -D SELF_TEST)
        sources+=(Tests/*.swift)
        resources+=(Tests/extraction.json)
        ;;
    *) echo "Usage: ./build.sh [--release | --test | --live-test]" >&2; exit 2 ;;
esac

# Reuse a verified local release. Never replace a running app in place.
if [[ "$mode" == "--release" && -e "$target" ]]; then
    needs_build=false
    for input in "${sources[@]}" "${resources[@]}" Info.plist build.sh; do
        if [[ "$input" -nt "$target/Contents/MacOS/ZiChuang" ]]; then needs_build=true; fi
    done
    if [[ "$needs_build" == false ]] && codesign --verify --strict "$target" &&
        [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" == "$identifier".local-* ]]; then
        echo "$target"
        exit 0
    fi
    target="$(mktemp -d .build/release.XXXXXXXX)/$name.app"
    echo "原有应用已保留，新构建单独存放。" >&2
fi

app="$target"
if [[ "$mode" == "--release" ]]; then
    stage="$(mktemp -d .build/stage.XXXXXXXX)"
    app="$stage/$name.app"
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -module-cache-path .build/ModuleCache \
    -target "$(uname -m)-apple-macosx13.0" "${options[@]}" \
    "${sources[@]}" -o "$app/Contents/MacOS/ZiChuang"
cp Info.plist "$app/Contents/"
cp "${resources[@]}" "$app/Contents/Resources/"
if [[ "$mode" == "--release" ]]; then
    # Ad-hoc signatures have no stable signing identity. WebKit looks up its
    # keychain item by bundle ID, so a changed build must use its own web
    # profile. Identical builds share the same ID, even at different paths.
    fingerprint="$(cd "$app/Contents" && shasum -a 256 MacOS/ZiChuang Info.plist Resources/* |
        shasum -a 256 | cut -c 1-20)"
    plutil -insert ZiChuangProfileIdentifier -string "$identifier" "$app/Contents/Info.plist"
    identifier="$identifier.local-$fingerprint"
    plutil -replace CFBundleIdentifier -string "$identifier" "$app/Contents/Info.plist"
else
    plutil -replace CFBundleIdentifier -string "$identifier" "$app/Contents/Info.plist"
    plutil -replace CFBundleName -string "$name" "$app/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "$name" "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none --identifier "$identifier" "$app"
codesign --verify --strict "$app"
# Let macOS notice a replaced icon when rebuilding a test bundle in place.
touch "$app"
if [[ "$mode" == "--release" ]]; then
    mv "$app" "$target"
    rmdir "$stage"
fi
echo "$target"
