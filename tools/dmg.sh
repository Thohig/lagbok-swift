#!/bin/zsh
# Bygger dist/Lagbok.dmg: en skivavbild där man drar Lagbok till Program.
#
#   tools/dmg.sh            bygger en universell releaseversion och gör skivavbilden
#   tools/dmg.sh --ingen-bygg   använder den releaseversion som redan finns i build/Release
#
# Fönstrets utseende (bakgrund, ikonstorlek och placering) sätts med Finder via AppleScript.
# Första gången frågar macOS om Terminalen (eller Claude) får styra Finder.

set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/Release/Build/Products/Release/Lagbok.app
UT=dist/Lagbok.dmg
NAMN=Lagbok
ARBETE=$(mktemp -d)
trap 'hdiutil detach -quiet "$MONTERING" 2>/dev/null || true; rm -rf "$ARBETE"' EXIT
MONTERING=""

if [[ "${1:-}" != "--ingen-bygg" ]]; then
  rm -rf build/Release
  xcodebuild -project Lagbok.xcodeproj -scheme Lagbok -configuration Release \
    -derivedDataPath build/Release ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO build -quiet
fi
[[ -d $APP ]] || { echo "Hittar inte $APP" >&2; exit 1; }

# Innehållet: appen, en genväg till Program och en dold bakgrund.
INNEHALL=$ARBETE/innehall
mkdir -p $INNEHALL/.bakgrund
ditto $APP $INNEHALL/Lagbok.app
ln -s /Applications $INNEHALL/Program
swift tools/dmg-bakgrund.swift $INNEHALL/.bakgrund >/dev/null
tiffutil -cathidpicheck $INNEHALL/.bakgrund/bakgrund.png $INNEHALL/.bakgrund/bakgrund@2x.png \
  -out $INNEHALL/.bakgrund/bakgrund.tiff 2>/dev/null
rm $INNEHALL/.bakgrund/*.png

# Skrivbar avbild, så att Finder kan spara fönstrets utseende i den.
hdiutil detach -quiet "/Volumes/$NAMN" 2>/dev/null || true
hdiutil create -quiet -srcfolder $INNEHALL -volname $NAMN -fs HFS+ -format UDRW -ov $ARBETE/rw.dmg
MONTERING=$(hdiutil attach -readwrite -noverify -noautoopen $ARBETE/rw.dmg | awk -F'\t' '/\/Volumes\//{print $NF}')

osascript <<EOF
tell application "Finder"
  tell disk "$NAMN"
    open
    set fonster to container window
    set current view of fonster to icon view
    set toolbar visible of fonster to false
    set statusbar visible of fonster to false
    set the bounds of fonster to {200, 120, 800, 548}
    set vy to the icon view options of fonster
    set arrangement of vy to not arranged
    set icon size of vy to 112
    set text size of vy to 13
    set background picture of vy to file ".bakgrund:bakgrund.tiff"
    set position of item "Lagbok.app" of fonster to {150, 190}
    set position of item "Program" of fonster to {450, 190}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF

# Efter Finder, som annars tar bort skivikonen och nollställer flaggorna:
# skivans ikon är appens ikon, och appen visas som "Lagbok" utan .app.
cp $APP/Contents/Resources/AppIcon.icns "$MONTERING/.VolumeIcon.icns"
SetFile -a V "$MONTERING/.VolumeIcon.icns"
SetFile -a C "$MONTERING"
SetFile -a E "$MONTERING/Lagbok.app"

sync
hdiutil detach -quiet "$MONTERING"
MONTERING=""
mkdir -p dist
rm -f $UT
hdiutil convert -quiet $ARBETE/rw.dmg -format UDZO -imagekey zlib-level=9 -o $UT
echo "$UT: $(du -h $UT | cut -f1)"
