#!/bin/zsh
#
#  Sestaví aplikaci Čistič.
#
#  Použití:
#    zsh sestav.sh         sestaví aplikaci, nainstaluje ji do Aplikací a spustí
#    zsh sestav.sh --zip   jen sestaví a zabalí do build/Cistic.zip a build/Cistic.dmg (pro vydání na GitHubu)
#
#  Verzi lze nastavit proměnnou VERZE, třeba: VERZE=1.2.0 zsh sestav.sh --zip
#  Potřebuje Xcode nebo Command Line Tools (překladač Swiftu).

set -e
cd "${0:A:h}"

# Čeština nebo angličtina podle jazyka systému / Czech or English by system language
l=${CISTIC_LANG:-$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')}
t() { if [[ $l == cs* ]]; then print -rn -- "$1"; else print -rn -- "$2"; fi; }

JEN_ZIP=0
[[ ${1:-} == --zip ]] && JEN_ZIP=1
VERZE=${VERZE:-1.0.0}

if ! xcrun -sdk macosx --show-sdk-path >/dev/null 2>&1; then
  print "$(t "Chybí Xcode nebo Command Line Tools. Nainstaluješ je příkazem:" "Xcode or Command Line Tools are missing. Install them with:") xcode-select --install"
  exit 1
fi

NAZEV="Čistič.app"
BUILD="$PWD/build"
B="$BUILD/$NAZEV"

rm -rf "$BUILD"
mkdir -p "$B/Contents/MacOS" "$B/Contents/Resources" "$BUILD/bin"

print "1/4  $(t "Překládám aplikaci pro Apple Silicon i Intel, chvíli to potrvá…" "Compiling the app for Apple Silicon and Intel, this takes a moment…")"
for arch in arm64 x86_64; do
  xcrun -sdk macosx swiftc -O -swift-version 5 -parse-as-library \
    -target "$arch-apple-macos14.0" \
    Cistic.swift -o "$BUILD/bin/Cistic-$arch"
done
lipo -create -output "$B/Contents/MacOS/Cistic" "$BUILD/bin/Cistic-arm64" "$BUILD/bin/Cistic-x86_64"

cp cistic.sh "$B/Contents/Resources/cistic.sh"
chmod +x "$B/Contents/Resources/cistic.sh"

cat > "$B/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>                 <string>Čistič</string>
  <key>CFBundleDisplayName</key>          <string>Čistič</string>
  <key>CFBundleExecutable</key>           <string>Cistic</string>
  <key>CFBundleIdentifier</key>           <string>cz.berwiin.cistic</string>
  <key>CFBundleIconFile</key>             <string>AppIcon</string>
  <key>CFBundlePackageType</key>          <string>APPL</string>
  <key>CFBundleShortVersionString</key>   <string>$VERZE</string>
  <key>CFBundleVersion</key>              <string>$VERZE</string>
  <key>CFBundleDevelopmentRegion</key>    <string>en</string>
  <key>CFBundleLocalizations</key>        <array><string>en</string><string>cs</string></array>
  <key>LSHasLocalizedDisplayName</key>    <true/>
  <key>LSMinimumSystemVersion</key>       <string>14.0</string>
  <key>LSApplicationCategoryType</key>    <string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key>      <true/>
</dict>
</plist>
PLIST

# Název aplikace ve Finderu: Čistič česky, Cleaner anglicky
mkdir -p "$B/Contents/Resources/cs.lproj" "$B/Contents/Resources/en.lproj"
print 'CFBundleName = "Čistič";\nCFBundleDisplayName = "Čistič";' > "$B/Contents/Resources/cs.lproj/InfoPlist.strings"
print 'CFBundleName = "Cleaner";\nCFBundleDisplayName = "Cleaner";' > "$B/Contents/Resources/en.lproj/InfoPlist.strings"

print "2/4  $(t "Kreslím ikonu…" "Drawing the icon…")"
udelej_ikonu() {
  xcrun swift ikona.swift "$BUILD/ikona.png" >/dev/null 2>&1 || return 1
  mkdir -p "$BUILD/AppIcon.iconset" || return 1
  local s
  for s in 16 32 128 256 512; do
    sips -z $s $s "$BUILD/ikona.png" --out "$BUILD/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null 2>&1 || return 1
    sips -z $((s * 2)) $((s * 2)) "$BUILD/ikona.png" --out "$BUILD/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null 2>&1 || return 1
  done
  iconutil -c icns "$BUILD/AppIcon.iconset" -o "$B/Contents/Resources/AppIcon.icns" >/dev/null 2>&1 || return 1
}
udelej_ikonu || print "     $(t "Ikona se nepovedla, aplikace bude mít výchozí." "The icon failed, the app will use the default one.")"

print "3/4  $(t "Podepisuji…" "Signing…")"
xattr -cr "$B" 2>/dev/null || true
codesign --force --deep --sign - "$B"

if (( JEN_ZIP )); then
  print "4/4  $(t "Balím do ZIPu a DMG…" "Packing ZIP and DMG…")"
  ditto -c -k --sequesterRsrc --keepParent "$B" "$BUILD/Cistic.zip"

  # DMG: aplikace a vedle ní odkaz na Aplikace, stačí ji přetáhnout
  OBSAH="$BUILD/dmg"
  mkdir -p "$OBSAH"
  ditto "$B" "$OBSAH/$NAZEV"
  ln -s /Applications "$OBSAH/Applications"
  local_ok=0
  for pokus in 1 2 3; do
    if hdiutil create -volname "Čistič" -srcfolder "$OBSAH" -ov -format UDZO "$BUILD/Cistic.dmg" >/dev/null; then
      local_ok=1
      break
    fi
    sleep 5
  done
  (( local_ok )) || { print "$(t "DMG se nepodařilo vytvořit." "Couldn't create the DMG.")"; exit 1; }
  rm -rf "$OBSAH"

  print ""
  print "$(t Hotovo Done): $BUILD/Cistic.zip, $BUILD/Cistic.dmg"
  exit 0
fi

if [[ -w /Applications ]]; then
  CIL=/Applications
else
  CIL=$HOME/Applications
  mkdir -p "$CIL"
fi
APP="$CIL/$NAZEV"

print "4/4  $(t "Instaluji do" "Installing to") $CIL…"
pkill -x Cistic 2>/dev/null || true
sleep 0.5
[[ $APP == */"$NAZEV" ]] && rm -rf "$APP"
mv "$B" "$APP"
rm -rf "$BUILD"
touch "$APP"

# Zástupce na ploše
ZASTUPCE="$HOME/Desktop/$(t Čistič Cleaner)"
if [[ -L $ZASTUPCE || ! -e $ZASTUPCE ]]; then
  ln -sfn "$APP" "$ZASTUPCE"
fi

print ""
print "$(t "Hotovo. Čistič je v $CIL, zástupce máš na ploše a aplikace se právě spouští." "Done. Cleaner is in $CIL, there's a shortcut on your Desktop and the app is starting.")"
open "$APP"
