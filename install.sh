#!/bin/zsh
#
#  Instalace Čističe jedním příkazem / One line install:
#    curl -fsSL https://raw.githubusercontent.com/Berwiin/macos_cleaner/main/install.sh | zsh
#
#  Stáhne nejnovější hotovou aplikaci z GitHubu a nainstaluje ji do Aplikací.
#  Nic se nepřekládá, Xcode není potřeba.

set -e

# Čeština nebo angličtina podle jazyka systému / Czech or English by system language
l=${CISTIC_LANG:-$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')}
t() { if [[ $l == cs* ]]; then print -rn -- "$1"; else print -rn -- "$2"; fi; }

URL="https://github.com/Berwiin/macos_cleaner/releases/latest/download/Cistic.zip"

[[ $OSTYPE == darwin* ]] || { print "$(t "Čistič je jen pro macOS." "Cleaner is for macOS only.")"; exit 1; }
verze=$(sw_vers -productVersion)
(( ${verze%%.*} >= 14 )) || { print "$(t "Čistič potřebuje macOS 14 nebo novější, ty máš $verze." "Cleaner needs macOS 14 or newer, you have $verze.")"; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

print "$(t "Stahuji Čistič…" "Downloading Cleaner…")"
curl -fL --progress-bar "$URL" -o "$TMP/Cistic.zip"
ditto -x -k "$TMP/Cistic.zip" "$TMP/rozbaleno"

aplikace=("$TMP"/rozbaleno/*.app(N))
(( ${#aplikace} == 1 )) || { print "$(t "Stažený soubor je poškozený, zkus to prosím znovu." "The download is damaged, please try again.")"; exit 1; }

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

print "$(t "Hotovo, Čistič je v $CIL a právě se spouští." "Done, Cleaner is in $CIL and is starting.")"
print "$(t "Tip: dej mu plný přístup k disku v Nastavení systému › Soukromí a zabezpečení › Plný přístup k disku." "Tip: give it Full Disk Access in System Settings › Privacy & Security › Full Disk Access.")"
open "$APP"
