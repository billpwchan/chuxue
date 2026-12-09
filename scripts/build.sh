#!/bin/zsh
# Builds Chuxue.app into build/app.noindex/; .noindex keeps build copies out of Spotlight and Launchpad.
#   ./scripts/build.sh            build for this Mac
#   ./scripts/build.sh --install  build, copy to ~/Applications and open it
#   ./scripts/build.sh --release  universal build, ad-hoc signed, packed as build/Chuxue-<version>.dmg
set -euo pipefail
cd "${0:A:h}/.."
VERSION=2.1.1
MODE=${1:-}

ARCHS=()
[[ $MODE == --release ]] && ARCHS=(--arch arm64 --arch x86_64)
swift build -c release $ARCHS
BIN="$(swift build -c release $ARCHS --show-bin-path)/Chuxue"

APP=build/app.noindex/Chuxue.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Chuxue"
cp Resources/AppIcon.icns Resources/moon.jpg Resources/milkyway.jpg Resources/codes.bin "$APP/Contents/Resources/"
cp -R Resources/scenes "$APP/Contents/Resources/"
for lang in en zh-Hans zh-Hant; do
  mkdir -p "$APP/Contents/Resources/$lang.lproj"
  name=Chuxue; [[ $lang != en ]] && name=初雪
  printf '"CFBundleDisplayName" = "%s";\n"CFBundleName" = "%s";\n' $name $name > "$APP/Contents/Resources/$lang.lproj/InfoPlist.strings"
done
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Chuxue</string>
  <key>CFBundleDisplayName</key><string>Chuxue</string>
  <key>LSHasLocalizedDisplayName</key><true/>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleIdentifier</key><string>art.billpwchan.chuxue</string>
  <key>CFBundleExecutable</key><string>Chuxue</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$(git rev-list --count HEAD 2>/dev/null || echo 1)</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.entertainment</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>art.billpwchan.chuxue</string>
    <key>CFBundleURLSchemes</key><array><string>chuxue</string></array>
  </dict></array>
</dict></plist>
PLIST

# A local Apple Development identity keeps the Accessibility grant across rebuilds;
# release builds are ad-hoc signed so they carry no personal certificate.
ID=""
[[ $MODE != --release ]] && ID=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development/{print $2; exit}')
codesign --force --deep --options runtime --sign "${ID:--}" "$APP" 2>/dev/null
SIG="ad-hoc signed"; [[ -n $ID ]] && SIG="signed with the local development identity"
echo "built $APP ($(lipo -archs "$APP/Contents/MacOS/Chuxue"), $SIG)"

case $MODE in
  --install)
    pkill -x Chuxue 2>/dev/null || true
    mkdir -p ~/Applications
    rm -rf ~/Applications/Chuxue.app
    ditto "$APP" ~/Applications/Chuxue.app
    open ~/Applications/Chuxue.app
    echo "installed ~/Applications/Chuxue.app"
    ;;
  --release)
    # dmgbuild lays out the window (background, icon places) without driving Finder, so it runs on CI.
    [[ -x build/dmgbuild-env/bin/dmgbuild ]] || { python3 -m venv build/dmgbuild-env && build/dmgbuild-env/bin/pip install -q 'dmgbuild==2.0.*'; }
    rm -f "build/Chuxue-$VERSION.dmg"
    build/dmgbuild-env/bin/dmgbuild -s scripts/dmg/settings.py -D app="$APP" -D background=Resources/dmg/background.png \
      Chuxue "build/Chuxue-$VERSION.dmg"
    shasum -a 256 "build/Chuxue-$VERSION.dmg"
    ;;
esac
