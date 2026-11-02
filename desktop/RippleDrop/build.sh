#!/bin/zsh
# Builds RippleDrop.app from the Swift files here.
#   ./build.sh             build into desktop/RippleDrop/build/
#   ./build.sh --install   and copy it into /Applications (replacing the old one)
# Needs Xcode's command line tools (swiftc), python3 with Pillow, iconutil.
set -euo pipefail
HERE=${0:A:h}
REPO=${HERE:h:h}
OUT=$HERE/build
APP=$OUT/RippleDrop.app

rm -rf $APP $OUT/AppIcon.iconset
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources

swiftc -swift-version 5 -O -parse-as-library -target arm64-apple-macos14.0 \
  $HERE/Engine.swift $HERE/App.swift -o $APP/Contents/MacOS/RippleDrop

cp $HERE/Info.plist $APP/Contents/Info.plist
cp $REPO/assets/logotype.png $APP/Contents/Resources/logotype.png
python3 $HERE/icon.py $REPO/assets/logotype.png $OUT/AppIcon.iconset
iconutil -c icns $OUT/AppIcon.iconset -o $APP/Contents/Resources/AppIcon.icns

# Signed for this Mac only (no Apple developer account needed).
codesign --force --sign - $APP
echo "built $APP"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf /Applications/RippleDrop.app
  cp -R $APP /Applications/RippleDrop.app
  echo "installed /Applications/RippleDrop.app"
fi
