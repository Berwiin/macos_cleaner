#!/bin/zsh
#
#  Sestaví aplikaci Čistič a nainstaluje ji do složky Aplikace.
#  Spuštění:  zsh sestav.sh
#
#  Potřebuje Xcode nebo Command Line Tools (překladač Swiftu).

set -e
cd "${0:A:h}"

if ! xcrun -sdk macosx --show-sdk-path >/dev/null 2>&1; then
  print "Chybí Xcode nebo Command Line Tools. Nainstaluješ je příkazem: xcode-select --install"
  exit 1
fi

if [[ -w /Applications ]]; then
  CIL=/Applications
else
  CIL=$HOME/Applications
  mkdir -p "$CIL"
fi
NAZEV="Čistič.app"
APP="$CIL/$NAZEV"
BUILD="$PWD/build"
B="$BUILD/$NAZEV"

rm -rf "$BUILD"
mkdir -p "$B/Contents/MacOS" "$B/Contents/Resources"

print "1/4  Překládám aplikaci, chvíli to potrvá…"
xcrun -sdk macosx swiftc -O -swift-version 5 -parse-as-library \
  -target "$(uname -m)-apple-macos14.0" \
  Cistic.swift -o "$B/Contents/MacOS/Cistic"

cp cistic.sh "$B/Contents/Resources/cistic.sh"
chmod +x "$B/Contents/Resources/cistic.sh"

cat > "$B/Contents/Info.plist" <<'PLIST'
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
  <key>CFBundleShortVersionString</key>   <string>1.0</string>
  <key>CFBundleVersion</key>              <string>1</string>
  <key>CFBundleDevelopmentRegion</key>    <string>cs</string>
  <key>LSMinimumSystemVersion</key>       <string>14.0</string>
  <key>LSApplicationCategoryType</key>    <string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key>      <true/>
</dict>
</plist>
PLIST

print "2/4  Kreslím ikonu…"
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
udelej_ikonu || print "     Ikona se nepovedla, aplikace bude mít výchozí."

print "3/4  Podepisuji…"
xattr -cr "$B" 2>/dev/null || true
codesign --force --deep --sign - "$B" >/dev/null 2>&1 || print "     Podpis se nepovedl, aplikace by měla jít spustit i tak."

print "4/4  Instaluji do $CIL…"
pkill -x Cistic 2>/dev/null || true
sleep 0.5
[[ $APP == */"$NAZEV" ]] && rm -rf "$APP"
mv "$B" "$APP"
rm -rf "$BUILD"
touch "$APP"

# Zástupce na ploše
ZASTUPCE="$HOME/Desktop/Čistič"
if [[ -L $ZASTUPCE || ! -e $ZASTUPCE ]]; then
  ln -sfn "$APP" "$ZASTUPCE"
fi

print ""
print "Hotovo. Čistič je v $CIL, zástupce máš na ploše a aplikace se právě spouští."
open "$APP"
