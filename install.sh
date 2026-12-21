#!/bin/zsh
#
#  Instalace Čističe jedním příkazem:
#    curl -fsSL https://raw.githubusercontent.com/Berwiin/macos_cleaner/main/install.sh | zsh
#
#  Stáhne nejnovější hotovou aplikaci z GitHubu a nainstaluje ji do Aplikací.
#  Nic se nepřekládá, Xcode není potřeba.

set -e

URL="https://github.com/Berwiin/macos_cleaner/releases/latest/download/Cistic.zip"

[[ $OSTYPE == darwin* ]] || { print "Čistič je jen pro macOS."; exit 1; }
verze=$(sw_vers -productVersion)
(( ${verze%%.*} >= 14 )) || { print "Čistič potřebuje macOS 14 nebo novější, ty máš $verze."; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

print "Stahuji Čistič…"
curl -fL --progress-bar "$URL" -o "$TMP/Cistic.zip"
ditto -x -k "$TMP/Cistic.zip" "$TMP/rozbaleno"

aplikace=("$TMP"/rozbaleno/*.app(N))
(( ${#aplikace} == 1 )) || { print "Stažený soubor je poškozený, zkus to prosím znovu."; exit 1; }

if [[ -w /Applications ]]; then
  CIL=/Applications
else
  CIL=$HOME/Applications
  mkdir -p "$CIL"
fi
APP="$CIL/${aplikace[1]:t}"

pkill -x Cistic 2>/dev/null || true
[[ $APP == */*.app ]] && rm -rf "$APP"
mv "${aplikace[1]}" "$APP"
xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true

print "Hotovo, Čistič je v $CIL a právě se spouští."
print "Tip: dej mu plný přístup k disku v Nastavení systému › Soukromí a zabezpečení › Plný přístup k disku."
open "$APP"
