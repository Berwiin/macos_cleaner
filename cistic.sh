#!/bin/zsh
#
#  Čistič pro Mac
#  Uvolní místo na disku: mezipaměti, logy, buildy, staré verze programů a další.
#
#  Použití:
#    cistic            projde všechny položky a u každé se zeptá
#    cistic nahled     jen ukáže, kolik místa jde uvolnit, nic nesmaže
#    cistic auto       bez ptaní uklidí jen bezpečné věci
#    cistic analyza    podrobný přehled toho, co na disku zabírá místo
#    cistic pomoc      nápověda
#
#  Instalace (stačí jednou):
#    mkdir -p ~/Scripts && mv ~/Downloads/cistic.sh ~/Scripts/
#    echo 'alias cistic="zsh ~/Scripts/cistic.sh"' >> ~/.zshrc && source ~/.zshrc
#
#  Režimy pro aplikaci Čistič (výstup čte program, ne člověk):
#    cistic polozky    vypíše položky k úklidu, jedna na řádek
#    cistic smaz ID…   uklidí jen vybrané položky, na nic se neptá
#
#  Jazyk / Language:
#    Čeština nebo angličtina podle jazyka systému. Ručně: cistic --en nebo cistic --cs,
#    případně proměnná CISTIC_LANG=en / CISTIC_LANG=cs.
#    English commands work too: preview, auto, analyze, help.
#
#  Bezpečnost:
#    Maže jen uvnitř tvé domovské složky, systémové soubory nemění.
#    Hlavní složky (Plocha, Dokumenty, Obrázky a další) nesmaže nikdy.
#    Hloubkový úklid se v automatickém režimu vždy přeskočí.

emulate -R zsh

# Aplikace spuštěné z Finderu nemají Homebrew v cestě, tak ho přidám.
typeset -U path
path=(/opt/homebrew/bin /opt/homebrew/sbin /usr/local/bin $path)

typeset -a ROOTS FL_DIRS NM_DIRS WANT
PROG=${${0:t}%.sh}
MODE=tty        # tty = člověk v Terminálu, list a clean = aplikace
LEVEL=bezpecne
DRY=0
AUTO=0
FOUND=0
PERM_ERR=0

if [[ -t 1 ]]; then
  B=$'\e[1m' D=$'\e[2m' G=$'\e[32m' Y=$'\e[33m' R=$'\e[31m' C=$'\e[36m' N=$'\e[0m'
else
  B='' D='' G='' Y='' R='' C='' N=''
fi

# Jazyk: CISTIC_LANG, přepínač --en/--cs, jinak podle jazyka systému.
case ${1:-} in
  --en) CISTIC_LANG=en; shift ;;
  --cs) CISTIC_LANG=cs; shift ;;
esac
jazyk() {
  local l=${CISTIC_LANG:-}
  if [[ -z $l ]]; then
    l=$(defaults read -g AppleLanguages 2>/dev/null | sed -n '2p' | tr -d ' ",')
    [[ -z $l ]] && l=${LC_ALL:-${LANG:-en}}
  fi
  if [[ $l == cs* ]]; then print cs; else print en; fi
}
UI=$(jazyk)
if [[ $UI == cs ]]; then DEC=','; else DEC='.'; fi

# Text v aktuálním jazyce: t "česky" "english"
t() { if [[ $UI == cs ]]; then print -rn -- "$1"; else print -rn -- "$2"; fi; }

trap 'print; print -r -- "$(t "Přerušeno." "Interrupted.")"; exit 130' INT


### Pomocné funkce

# Velikost jedné nebo více cest v KB. Neexistující cesty přeskočí.
kb() {
  local total=0 s p
  for p in "$@"; do
    [[ -e $p ]] || continue
    s=$(du -sk -- "$p" 2>/dev/null | tail -n 1 | cut -f1)
    [[ $s == <-> ]] && (( total += s ))
  done
  print -r -- $total
}

# KB na čitelný text, třeba 1,5 GB.
human() {
  local k=${1:-0} t
  if (( k >= 1048576 )); then
    t=$(( (k * 10 + 524288) / 1048576 ))
    print -rn -- "$(( t / 10 ))$DEC$(( t % 10 )) GB"
  elif (( k >= 1024 )); then
    print -rn -- "$(( (k + 512) / 1024 )) MB"
  else
    print -rn -- "$k KB"
  fi
}

# Velikost z výpisu Homebrew (třeba 3.3 a GB) převede na KB.
to_kb() {
  local num=$1 unit=$2 whole dec=0 mult
  whole=${num%%.*}
  [[ $num == *.* ]] && dec=${${num#*.}[1]}
  [[ $whole == <-> ]] || whole=0
  [[ $dec == <-> ]] || dec=0
  case $unit in
    TB) mult=1073741824 ;;
    GB) mult=1048576 ;;
    MB) mult=1024 ;;
    KB) mult=1 ;;
    *)  mult=0 ;;
  esac
  print -r -- $(( (whole * 10 + dec) * mult / 10 ))
}

# Cestu v domovské složce zkrátí na ~/…
short() {
  local q=${1#"$HOME"}
  if [[ $q != "$1" ]]; then print -rn -- "~$q"; else print -rn -- "$1"; fi
}

# Výpis „KB<tab>cesta“ převede na řádky s čitelnou velikostí.
fmt_du() {
  local k p
  while IFS=$'\t' read -r k p; do
    [[ $k == <-> ]] || continue
    printf '    %9s  %s\n' "$(human $k)" "$(short "$p")"
  done
}

# N největších položek ve složce.
top_in() {
  local -a items
  items=("$1"/*(DN))
  (( ${#items} )) || return 0
  du -sk -- "${items[@]}" 2>/dev/null | sort -rn | head -n ${2:-5} | fmt_du
}

section() {
  print
  print -r -- "${B}${C}$1${N}"
}

# Otázka ano/ne. Enter znamená ne, v automatickém režimu vždy ano.
ask() {
  (( AUTO )) && return 0
  local odp
  print -rn -- "  ${Y}$1${N} $(t '[a/N]' '[y/N]') "
  read -r odp || return 1
  [[ $odp == [aAyY]* ]]
}

# Bezpečné mazání: jen uvnitř domovské složky a nikdy ne hlavní složky.
safe_rm() {
  local p
  for p in "$@"; do
    if [[ -z $p || $p != "$HOME"/?* || $p == *'/../'* || $p == */.. ]]; then
      print -r -- "  ${R}$(t "Přeskakuji podezřelou cestu" "Skipping suspicious path"): $p${N}"
      continue
    fi
    case ${p%/} in
      "$HOME"/(Library|Documents|Desktop|Downloads|Pictures|Movies|Music|Applications|Developer|Public|Scripts))
        print -r -- "  ${R}$(t "Hlavní složku nemažu" "Not deleting a main folder"): $p${N}"
        continue
        ;;
    esac
    [[ -e $p || -L $p ]] || continue
    rm -rf -- "$p" 2>/dev/null
    [[ -e $p || -L $p ]] && PERM_ERR=1
  done
  return 0
}

# Smaže obsah složky, složka samotná zůstane.
empty_dir() {
  local d=$1 f
  [[ -d $d && ! -L $d ]] || return 0
  for f in "$d"/*(DN); do
    safe_rm "$f"
  done
}

# Řádek pro aplikaci: @@id, úroveň, KB, název, poznámka, zablokováno
emit() {
  local note=${4//$'\t'/ }
  note=${note//$'\n'/$'\x1f'}
  print -r -- "@@$1"$'\t'"$LEVEL"$'\t'"$2"$'\t'"$3"$'\t'"$note"$'\t'"${5:-0}"
}

# Vybrala aplikace tuhle položku?
want() { (( ${WANT[(Ie)$1]} )); }

# Při úklidu z aplikace přeskočí položky, které nejsou vybrané (a nic nepočítá).
skip() { [[ $MODE == clean ]] && ! want "$1"; }

# Nabídne položku k úklidu.
# offer id "název" velikost_v_KB "poznámka" příkaz [argumenty]
offer() {
  local id=$1 name=$2 size=$3 note=$4
  shift 4
  (( size >= 1024 )) || return 0   # pod 1 MB nemá smysl se ptát
  case $MODE in
    list)
      emit "$id" "$size" "$name" "$note"
      return 0
      ;;
    clean)
      want "$id" || return 0
      print -r -- "• $name, $(human $size)"
      "$@"
      print -r -- "  ✓ $(t hotovo done)"
      return 0
      ;;
  esac
  print
  print -r -- "  ${B}${name}${N}   ${C}$(human $size)${N}"
  [[ -n $note ]] && print -r -- "  ${D}${note}${N}"
  (( FOUND += size ))
  (( DRY )) && return 0
  if ask "$(t "Smazat?" "Delete?")"; then
    "$@"
    print -r -- "  ${G}✓ $(t hotovo done)${N}"
  else
    print -r -- "  ${D}$(t přeskočeno skipped)${N}"
  fi
}

free_kb() { df -k / | awk 'NR==2 { print $4 }'; }

# Je nainstalovaný Xcode se simulátory? (bez toho by xcrun otevřel instalátor)
has_simctl() {
  xcode-select -p >/dev/null 2>&1 && xcrun --find simctl >/dev/null 2>&1
}

check_fda() {
  if [[ -d $HOME/Library/Safari ]] && ! ls "$HOME/Library/Safari" >/dev/null 2>&1; then
    [[ $MODE == list ]] && { print -r -- "@@fda"; return 0; }
    print -r -- "${Y}$(t "Terminál nemá plný přístup k disku, takže koš a pár dalších míst neuvidím." "Terminal doesn't have Full Disk Access, so I can't see the Trash and a few other places.")${N}"
    print -r -- "${D}$(t "Zapneš ho v Nastavení systému › Soukromí a zabezpečení › Plný přístup k disku." "Turn it on in System Settings › Privacy & Security › Full Disk Access.")${N}"
  fi
}

# Složky, ve kterých hledám projekty.
find_roots() {
  local r
  ROOTS=()
  for r in Desktop Documents Developer Projects Projekty dev code src git StudioProjects; do
    [[ -d $HOME/$r ]] && ROOTS+=("$HOME/$r")
  done
}


### Bezpečný úklid (všechno se samo vytvoří znovu)

step_brew() {
  skip brew && return 0
  command -v brew >/dev/null 2>&1 || return 0
  local line k=0
  line=$(brew cleanup --prune=all -n 2>/dev/null | grep -i 'free approximately' | tail -n 1)
  [[ $line =~ 'approximately ([0-9.]+) ?([KMGT]?B)' ]] && k=$(to_kb $match[1] $match[2])
  offer brew "$(t "Homebrew: staré verze a stažené balíčky" "Homebrew: old versions and downloads")" $k \
    "$(t "Nainstalované programy zůstanou." "Installed programs stay.")" brew_clean
}
brew_clean() { brew cleanup --prune=all >/dev/null 2>&1; }

step_npm() {
  skip npm && return 0
  command -v npm >/dev/null 2>&1 || return 0
  offer npm "$(t "Cache npm" "npm cache")" $(kb "$HOME/.npm/_cacache") "" npm_clean
}
npm_clean() { npm cache clean --force >/dev/null 2>&1; }

step_caches() {
  skip cache && return 0
  local c=$HOME/Library/Caches
  offer cache "$(t "Mezipaměti aplikací" "App caches")" $(kb "$c") \
    "$(t "Aplikace si je vytvoří znovu. Nejvíc zabírá:" "Apps recreate them. Largest:")"$'\n'"$(top_in "$c" 5)" \
    empty_dir "$c"
}

step_logs() {
  skip logy && return 0
  offer logy "$(t "Logy a hlášení o pádech" "Logs and crash reports")" $(kb "$HOME/Library/Logs") "" empty_dir "$HOME/Library/Logs"
}

step_xcode() {
  skip xcode && return 0
  local dev=$HOME/Library/Developer
  local -a p
  p=("$dev/Xcode/DerivedData" "$dev"/Xcode/*DeviceSupport(N/) "$dev/CoreSimulator/Caches")
  offer xcode "$(t "Xcode: mezivýsledky buildů a podpora zařízení" "Xcode: build data and device support")" $(kb "${p[@]}") \
    "$(t "Xcode si je vytvoří znovu. Po připojení iPhonu bude chvíli připravovat zařízení." "Xcode recreates them. After you connect your iPhone it takes a while to prepare it.")" \
    xcode_clean
}
xcode_clean() {
  local dev=$HOME/Library/Developer d
  empty_dir "$dev/Xcode/DerivedData"
  for d in "$dev"/Xcode/*DeviceSupport(N/); do empty_dir "$d"; done
  empty_dir "$dev/CoreSimulator/Caches"
  has_simctl && xcrun simctl delete unavailable >/dev/null 2>&1
  return 0
}

step_vscode() {
  skip vscode && return 0
  local v="$HOME/Library/Application Support/Code"
  [[ -d $v ]] || return 0
  local -a p
  p=("$v/Cache" "$v/CachedData" "$v/CachedExtensionVSIXs" "$v/Code Cache" "$v/GPUCache" "$v/logs")
  offer vscode "$(t "VS Code: mezipaměti" "VS Code: caches")" $(kb "${p[@]}") \
    "$(t "Před smazáním zavři VS Code." "Quit VS Code before deleting.")" safe_rm "${p[@]}"
}

step_flutter_builds() {
  skip flutter && return 0
  (( ${#ROOTS} )) || return 0
  local f dir k total=0 list=""
  FL_DIRS=()
  for f in ${(f)"$(find "${ROOTS[@]}" -maxdepth 6 \( -name node_modules -o -name .git -o -name build -o -name Pods -o -name .dart_tool -o -name '*.app' -o -name Library \) -prune -o -name pubspec.yaml -type f -print 2>/dev/null)"}; do
    [[ -n $f ]] || continue
    dir=${f:h}
    k=$(kb "$dir/build" "$dir/.dart_tool")
    (( k > 1024 )) || continue
    FL_DIRS+=("$dir")
    (( total += k ))
    list+=$'\n'"$(printf '    %9s  %s' "$(human $k)" "$(short "$dir")")"
  done
  offer flutter "$(t "Buildy Flutter projektů" "Flutter project builds") (${#FL_DIRS})" $total \
    "$(t "Složky build a .dart_tool, při dalším spuštění projektu se vytvoří znovu." "The build and .dart_tool folders, recreated the next time you run the project.")$list" \
    flutter_clean
}
flutter_clean() {
  local dir
  for dir in "${FL_DIRS[@]}"; do safe_rm "$dir/build" "$dir/.dart_tool"; done
}

step_mail() {
  skip mail && return 0
  local m="$HOME/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"
  offer mail "$(t "Otevřené přílohy z Mailu" "Opened Mail attachments")" $(kb "$m") \
    "$(t "Jen kopie, originály zůstanou ve zprávách." "Only copies, the originals stay in your messages.")" empty_dir "$m"
}

step_trash() {
  (( AUTO )) && return 0
  skip kos && return 0
  offer kos "$(t "Koš" "Trash")" $(kb "$HOME/.Trash") \
    "$(t "Smaže soubory v koši natrvalo." "Permanently deletes the files in the Trash.")" empty_dir "$HOME/.Trash"
}


### Hloubkový úklid (věci se budou muset znovu stáhnout)

# Autodesk Fusion si nechává staré verze, každou kolem 11 GB. Aktivní verzi pozná
# podle odkazu, kterým se Fusion spouští, a tu nikdy nesmaže.
step_fusion() {
  skip fusion && return 0
  local prod="$HOME/Library/Application Support/Autodesk/webdeploy/production"
  [[ -d $prod ]] || return 0
  local -a keep old
  local l real h d
  for l in "$HOME/Applications/Autodesk Fusion.app" "$prod/Autodesk Fusion.app"; do
    [[ -L $l ]] || continue
    real=${l:A}
    h=${${real#"${prod:A}/"}%%/*}
    [[ -n $h && -d $prod/$h ]] && keep+=("$h")
  done
  if (( ${#keep} == 0 )); then
    if [[ $MODE == tty ]]; then
      print
      print -r -- "  ${D}$(t "Autodesk Fusion: nepoznám aktivní verzi, takže nic nemažu." "Autodesk Fusion: can't tell the active version, so nothing is deleted.")${N}"
    fi
    return 0
  fi
  for d in "$prod"/*(N/); do
    h=${d:t}
    [[ $h =~ '^[0-9a-f]{32,64}$' ]] || continue
    (( ${keep[(Ie)$h]} )) && continue
    old+=("$d")
  done
  (( ${#old} )) || return 0
  if pgrep -f 'Autodesk Fusion.app/Contents/MacOS' >/dev/null 2>&1; then
    case $MODE in
      list)
        emit fusion $(kb "${old[@]}") "$(t "Staré verze Autodesk Fusion" "Old Autodesk Fusion versions") (${#old})" "$(t "Fusion právě běží. Zavři ho a prohledej znovu." "Fusion is running. Quit it and scan again.")" 1
        return 0 ;;
      clean)
        print -r -- "• $(t "Autodesk Fusion běží, staré verze jsem nechal." "Autodesk Fusion is running, old versions were left alone.")"
        return 0 ;;
    esac
    print
    print -r -- "  ${B}$(t "Staré verze Autodesk Fusion" "Old Autodesk Fusion versions")${N}   ${C}$(human $(kb "${old[@]}"))${N}"
    print -r -- "  ${Y}$(t "Fusion právě běží. Zavři ho a spusť čistič znovu." "Fusion is running. Quit it and run the cleaner again.")${N}"
    return 0
  fi
  offer fusion "$(t "Staré verze Autodesk Fusion" "Old Autodesk Fusion versions") (${#old})" $(kb "${old[@]}") \
    "$(t "Aktivní verze ${keep[1][1,8]} zůstane, smažu jen ty starší." "The active version ${keep[1][1,8]} stays, only older ones are deleted.")" \
    safe_rm "${old[@]}"
}

sim_total() {
  has_simctl || return 0
  local l
  for l in ${(f)"$(xcrun simctl runtime list 2>/dev/null)"}; do
    if [[ $l == *'Total Disk Images'* && $l =~ '\(([0-9.]+) ?([KMGT])B?\)' ]]; then
      print -rn -- "${match[1]/./$DEC} ${match[2]}B"
      return 0
    fi
  done
}

step_sims() {
  has_simctl || return 0
  [[ $MODE == clean ]] && (( ! ${WANT[(I)sim:*]} )) && return 0
  local out l i sel total
  local -a names ids
  out=$(xcrun simctl runtime list 2>/dev/null) || return 0
  for l in ${(f)out}; do
    [[ $l =~ '([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})' ]] || continue
    ids+=("$match[1]")
    l=${l#"${l%%[^ ]*}"}
    names+=("${l%% - *}")
  done
  (( ${#ids} )) || return 0
  total=$(sim_total)
  case $MODE in
    list)
      for (( i = 1; i <= ${#ids}; i++ )); do
        emit "sim:${ids[i]}" -1 "$(t Simulátor Simulator) ${names[i]}" \
          "$(t "Všechny simulátory dohromady zabírají ${total:-hodně místa}. Pro vývoj si nech aspoň jeden." "All simulators together take up ${total:-a lot of space}. Keep at least one for development.")"
      done
      return 0 ;;
    clean)
      for (( i = 1; i <= ${#ids}; i++ )); do
        want "sim:${ids[i]}" || continue
        print -r -- "• $(t Simulátor Simulator) ${names[i]}"
        if xcrun simctl runtime delete "${ids[i]}" >/dev/null 2>&1; then
          print -r -- "  ✓ $(t smazáno deleted)"
        else
          print -r -- "  $(t "nepodařilo se, zkus to v Xcode › Settings › Components" "failed, try Xcode › Settings › Components")"
        fi
      done
      return 0 ;;
  esac
  print
  print -r -- "  ${B}$(t "Simulátory iOS a dalších systémů" "iOS and other simulators")${N}   ${C}${total}${N}"
  for (( i = 1; i <= ${#ids}; i++ )); do
    print -r -- "    $i)  ${names[i]}"
  done
  print -r -- "  ${D}$(t "Smaž hlavně starší nebo zdvojené verze. Pro vývoj si nech aspoň jednu." "Delete mainly older or duplicate versions. Keep at least one for development.")${N}"
  (( DRY )) && return 0
  print -rn -- "  ${Y}$(t "Napiš čísla ke smazání (třeba 1 2), nebo jen Enter:" "Type the numbers to delete (e.g. 1 2), or just press Enter:")${N} "
  read -r sel || return 0
  for i in ${=sel//,/ }; do
    [[ $i == <-> ]] && (( i >= 1 && i <= ${#ids} )) || continue
    if xcrun simctl runtime delete "${ids[i]}" >/dev/null 2>&1; then
      print -r -- "  ${G}✓ $(t smazáno deleted): ${names[i]}${N}"
    else
      print -r -- "  ${R}$(t "Nepodařilo se smazat ${names[i]}. Zkus to v Xcode › Settings › Components." "Couldn't delete ${names[i]}. Try Xcode › Settings › Components.")${N}"
    fi
  done
}

step_garmin() {
  skip garmin && return 0
  local m="$HOME/Library/Application Support/Garmin/Express/UniversalMaps"
  offer garmin "$(t "Mapy Garmin Express" "Garmin Express maps")" $(kb "$m") \
    "$(t "Kopie map v počítači. Mapy nahrané v hodinkách zůstanou." "Copies of maps on this Mac. Maps on your watch stay.")" safe_rm "$m"
}

step_pub() {
  skip pub && return 0
  local pc=${PUB_CACHE:-$HOME/.pub-cache}
  local -a p
  p=("$pc/hosted" "$pc/hosted-hashes" "$pc/git" "$pc/_temp")
  offer pub "$(t "Balíčky Flutteru a Dartu (pub cache)" "Flutter and Dart packages (pub cache)")" $(kb "${p[@]}") \
    "$(t "Stáhnou se znovu při příštím flutter pub get nebo buildu." "Downloaded again on the next flutter pub get or build.")" \
    safe_rm "${p[@]}"
}

step_gradle() {
  skip gradle && return 0
  local g=$HOME/.gradle
  offer gradle "$(t "Gradle (Android buildy)" "Gradle (Android builds)")" $(kb "$g/caches" "$g/wrapper/dists") \
    "$(t "Při dalším Android buildu se potřebné části stáhnou znovu." "The needed parts are downloaded again on the next Android build.")" \
    safe_rm "$g/caches" "$g/wrapper/dists"
}

step_archives() {
  skip archivy && return 0
  local a="$HOME/Library/Developer/Xcode/Archives"
  offer archivy "$(t "Archivy Xcode" "Xcode archives")" $(kb "$a") \
    "$(t "Potřebuješ je jen k odeslání aplikace do App Store nebo k rozboru pádů." "You only need them to submit an app to the App Store or to analyze crashes.")" \
    empty_dir "$a"
}

step_dotcache() {
  skip dotcache && return 0
  local c="$HOME/.cache"
  offer dotcache "$(t "Složka ~/.cache (nástroje z příkazové řádky)" "The ~/.cache folder (command line tools)")" $(kb "$c") \
    "$(t "Nejvíc zabírá (zkontroluj, jestli tam nemáš stažené AI modely):" "Largest (check that you don't keep downloaded AI models there):")"$'\n'"$(top_in "$c" 5)" \
    empty_dir "$c"
}

step_node_modules() {
  skip node && return 0
  (( ${#ROOTS} )) || return 0
  local d k total=0 list=""
  NM_DIRS=()
  for d in ${(f)"$(find "${ROOTS[@]}" -maxdepth 6 \( -name .git -o -name Library -o -name .Trash \) -prune -o -type d -name node_modules -prune -print 2>/dev/null)"}; do
    [[ -n $d ]] || continue
    k=$(kb "$d")
    (( k > 1024 )) || continue
    NM_DIRS+=("$d")
    (( total += k ))
    list+=$'\n'"$(printf '    %9s  %s' "$(human $k)" "$(short "$d")")"
  done
  offer node "$(t "Složky node_modules v projektech" "node_modules folders in projects") (${#NM_DIRS})" $total \
    "$(t "Obnovíš je příkazem npm install v daném projektu." "Restore them with npm install in the project.")$list" \
    safe_rm "${NM_DIRS[@]}"
}

step_docker() {
  skip docker && return 0
  command -v docker >/dev/null 2>&1 || return 0
  docker info >/dev/null 2>&1 || return 0
  case $MODE in
    list)
      emit docker -1 "$(t "Docker: nepoužívané obrazy, kontejnery a cache" "Docker: unused images, containers and cache")" "$(t "Data ve volumes zůstanou." "Data in volumes stays.")"
      return 0 ;;
    clean)
      print -r -- "• Docker"
      docker system prune -af >/dev/null 2>&1
      print -r -- "  ✓ $(t hotovo done)"
      return 0 ;;
  esac
  print
  print -r -- "  ${B}$(t "Docker: nepoužívané obrazy, kontejnery a cache" "Docker: unused images, containers and cache")${N}"
  docker system df 2>/dev/null | sed 's/^/    /'
  (( DRY )) && return 0
  if ask "$(t "Smazat nepoužívané? Data ve volumes zůstanou." "Delete unused? Data in volumes stays.")"; then
    docker system prune -af >/dev/null 2>&1
    print -r -- "  ${G}✓ $(t hotovo done)${N}"
  fi
}

step_tm() {
  skip tm && return 0
  command -v tmutil >/dev/null 2>&1 || return 0
  local n
  n=$(tmutil listlocalsnapshots / 2>/dev/null | grep -c 'com.apple')
  [[ $n == <-> ]] && (( n > 0 )) || return 0
  case $MODE in
    list)
      emit tm -1 "$(t "Lokální snímky Time Machine" "Local Time Machine snapshots") ($n)" "$(t "macOS je maže sám, když dochází místo. Smazání chce heslo správce." "macOS deletes them on its own when space runs low. Deleting needs an administrator password.")"
      return 0 ;;
    clean)
      print -r -- "• $(t "Lokální snímky Time Machine" "Local Time Machine snapshots")"
      if osascript -e 'do shell script "/usr/bin/tmutil thinlocalsnapshots / 999999999999 4" with administrator privileges' >/dev/null 2>&1; then
        print -r -- "  ✓ $(t hotovo done)"
      else
        print -r -- "  $(t "přeskočeno, heslo správce nebylo zadáno" "skipped, no administrator password was entered")"
      fi
      return 0 ;;
  esac
  print
  print -r -- "  ${B}$(t "Lokální snímky Time Machine" "Local Time Machine snapshots")${N}   ${C}$n${N}"
  print -r -- "  ${D}$(t "macOS je maže sám, když dochází místo. Smazání chce heslo správce." "macOS deletes them on its own when space runs low. Deleting needs an administrator password.")${N}"
  (( DRY )) && return 0
  if ask "$(t "Smazat?" "Delete?")"; then
    sudo tmutil thinlocalsnapshots / 999999999999 4 >/dev/null 2>&1 && print -r -- "  ${G}✓ $(t hotovo done)${N}"
  fi
}


### Režimy

safe_steps() {
  step_brew; step_npm; step_caches; step_logs; step_xcode
  step_vscode; step_flutter_builds; step_mail; step_trash
}

deep_steps() {
  step_fusion; step_sims; step_garmin; step_pub; step_gradle
  step_archives; step_dotcache; step_node_modules; step_docker; step_tm
}

# Režim pro aplikaci: vypíše položky (list) nebo uklidí vybrané (clean).
stroj() {
  find_roots
  [[ $MODE == list ]] && check_fda
  LEVEL=bezpecne
  safe_steps
  LEVEL=hloubkove
  deep_steps
  if [[ $MODE == clean ]]; then
    (( PERM_ERR )) && print -r -- "$(t "Pár souborů chrání systém nebo je právě používá aplikace, ty jsem přeskočil." "A few files are protected by the system or in use by an app, so they were skipped.")"
    print -r -- "$(t Hotovo. Done.)"
  fi
  return 0
}

uklid() {
  local start end diff
  find_roots
  start=$(free_kb)
  print -r -- "${B}$(t "Čistič pro Mac" "Cleaner for Mac")${N}"
  print -r -- "$(t "Volné místo" "Free space"): ${B}$(human $start)${N}"
  if (( DRY )); then
    print -r -- "${D}$(t "Režim náhledu: jen počítám, nic nemažu." "Preview mode: only measuring, nothing is deleted.")${N}"
  elif (( AUTO )); then
    print -r -- "${D}$(t "Automatický režim: uklidím jen bezpečné věci a na nic se neptám." "Automatic mode: cleaning only safe items without asking.")${N}"
  else
    print -r -- "${D}$(t "U každé položky se zeptám, Enter znamená ne. Před úklidem zavři ostatní aplikace." "I'll ask about each item, Enter means no. Quit other apps before cleaning.")${N}"
  fi
  check_fda

  section "$(t "Bezpečný úklid · všechno se samo vytvoří znovu" "Safe cleanup · everything is recreated automatically")"
  print -r -- "${D}$(t "Počítám velikosti, chvíli to potrvá…" "Measuring sizes, this takes a moment…")${N}"
  LEVEL=bezpecne
  safe_steps

  if (( ! AUTO )); then
    section "$(t "Hloubkový úklid · tyhle věci se budou muset znovu stáhnout" "Deep cleanup · these will have to be downloaded again")"
    if (( DRY )) || ask "$(t "Projít i hloubkový úklid?" "Go through the deep cleanup too?")"; then
      LEVEL=hloubkove
      deep_steps
    fi
  fi

  print
  if (( DRY && FOUND == 0 )); then
    print -r -- "${G}$(t "Není co uklízet." "Nothing to clean.")${N}"
  elif (( DRY )); then
    print -r -- "${B}$(t "Celkem jde uvolnit zhruba" "About") $(human $FOUND)$(t "" " can be freed")${N} ${D}$(t "(bez simulátorů, Dockeru a Time Machine)" "(not counting simulators, Docker and Time Machine)")${N}"
    print -r -- "$(t "Úklid spustíš příkazem" "To clean up, run") ${B}$PROG${N}."
  else
    sync
    end=$(free_kb)
    diff=$(( end - start ))
    print -r -- "${B}$(t Hotovo. Done.)${N} $(t "Volné místo" "Free space"): $(human $start) → ${G}${B}$(human $end)${N}"
    (( diff > 0 )) && print -r -- "$(t Uvolněno Freed): ${G}$(human $diff)${N}"
    print -r -- "${D}$(t "macOS někdy započítá uvolněné místo až po chvíli nebo po restartu." "macOS sometimes shows the freed space only after a while or after a restart.")${N}"
    print
    print -r -- "☕ $(t "Čistič je zdarma. Jestli ti pomohl, kafe potěší:" "Cleaner is free. If it helped you, a coffee is welcome:") ${Y}ko-fi.com/martinfilip${N}"
  fi
  (( PERM_ERR )) && print -r -- "${D}$(t "Pár souborů chrání systém nebo je právě používá aplikace, ty jsem přeskočil. To je normální." "A few files are protected by the system or in use by an app, so they were skipped. That's normal.")${N}"
  return 0
}

analyza() {
  local -a items lib ai
  local f k v
  print -r -- "${B}$(t "Přehled místa na disku" "Disk space overview")${N}"
  print -r -- "$(t "Volné místo" "Free space"): ${B}$(human $(free_kb))${N}"
  check_fda
  print -r -- "${D}$(t "Počítám, u plného disku to může trvat i pár minut…" "Measuring, on a full disk this can take a few minutes…")${N}"

  section "$(t "Největší složky v domovské složce" "Largest folders in your home folder")"
  items=("$HOME"/*(DN) "$HOME"/Library/*(DN))
  (( ${#items} )) && du -sk -- "${items[@]}" 2>/dev/null | sort -rn | head -n 20 | fmt_du

  for f in "Application Support" Caches Containers "Group Containers"; do
    section "$(t "Největší v" "Largest in") Library/$f"
    v=$(top_in "$HOME/Library/$f" 6)
    print -r -- "${v:-    ${D}$(t "nic velkého" "nothing big")${N}}"
  done

  section "$(t "Soubory větší než 1 GB" "Files larger than 1 GB")"
  v=$(find "$HOME" -type f -size +1G 2>/dev/null | while IFS= read -r f; do
    k=$(du -sk -- "$f" 2>/dev/null | cut -f1)
    [[ $k == <-> ]] && (( k >= 1048576 )) && print -r -- "$k"$'\t'"$f"
  done | sort -rn | head -n 15 | fmt_du)
  print -r -- "${v:-    ${D}$(t žádné none)${N}}"

  section "$(t Další More)"
  k=$(kb "$HOME/Library/Application Support/MobileSync/Backup")
  (( k > 0 )) && print -r -- "  $(t "Zálohy iPhonu" "iPhone backups"): $(human $k)  ${D}$(t "(spravuješ je ve Finderu po připojení iPhonu)" "(manage them in Finder after connecting your iPhone)")${N}"
  lib=("$HOME"/Pictures/*.photoslibrary(N))
  (( ${#lib} )) && print -r -- "  $(t "Knihovna Fotek" "Photos library"): $(human $(kb "${lib[@]}"))  ${D}$(t "(zmenšíš ji volbou Optimalizovat úložiště Macu ve Fotkách)" "(shrink it with Optimize Mac Storage in Photos)")${N}"
  v=$(sim_total)
  [[ -n $v ]] && print -r -- "  $(t "Simulátory Xcode" "Xcode simulators"): $v  ${D}$(t "(smažeš je v hloubkovém úklidu)" "(delete them in the deep cleanup)")${N}"
  ai=(/System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_*(N/) /System/Volumes/Data/System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_*(N/))
  if (( ${#ai} )); then
    print -r -- "  $(t "Modely Apple Intelligence" "Apple Intelligence models"): ${Y}$(t "na disku jsou" "on disk")${N}  ${D}$(t "(chrání je systém)" "(protected by the system)")${N}"
  else
    print -r -- "  $(t "Modely Apple Intelligence" "Apple Intelligence models"): ${G}$(t "na disku nejsou" "not on disk")${N}"
  fi

  if [[ -z ${CISTIC_APP:-} ]]; then
    print
    print -r -- "$(t "Kolik z toho jde bezpečně smazat, ukáže" "To see how much of it can be safely deleted, run") ${B}$PROG $(t nahled preview)${N}."
  fi
  return 0
}

usage() {
  if [[ $UI == cs ]]; then
    print -r -- "${B}Čistič pro Mac${N}

Použití:
  $PROG            projde všechny položky a u každé se zeptá
  $PROG nahled     jen ukáže, kolik místa jde uvolnit, nic nesmaže
  $PROG auto       bez ptaní uklidí jen bezpečné věci
  $PROG analyza    podrobný přehled toho, co na disku zabírá místo
  $PROG pomoc      tahle nápověda
  $PROG --en       anglicky

Maže jen uvnitř tvé domovské složky, systémové soubory nemění.
Je zdarma. Podpoříš ho na ko-fi.com/martinfilip"
  else
    print -r -- "${B}Cleaner for Mac${N}

Usage:
  $PROG            goes through all items and asks about each one
  $PROG preview    only shows how much space can be freed, deletes nothing
  $PROG auto       cleans only safe items without asking
  $PROG analyze    detailed overview of what takes up disk space
  $PROG help       this help
  $PROG --cs       in Czech

Deletes only inside your home folder and never touches system files.
It's free. Support it at ko-fi.com/martinfilip"
  fi
}


### Start

[[ $OSTYPE == darwin* ]] || { print -r -- "$(t "Tenhle čistič je jen pro macOS." "This cleaner is for macOS only.")"; exit 1; }
(( EUID == 0 )) && { print -r -- "$(t "Nespouštěj mě přes sudo, o heslo si řeknu sám, až bude potřeba." "Don't run me with sudo, I'll ask for a password when needed.")"; exit 1; }
[[ -n $HOME && -d $HOME && $HOME != / ]] || { print -r -- "$(t "Nenašel jsem domovskou složku." "Home folder not found.")"; exit 1; }

case ${1:-} in
  "")                           uklid ;;
  nahled|náhled|preview|-n|--dry-run)  DRY=1;  uklid ;;
  auto|-a|-y|--auto)            AUTO=1; uklid ;;
  analyza|analýza|analyze|analyse|-r|--report)  analyza ;;
  polozky|list|--list)          MODE=list; stroj ;;
  smaz|clean|--clean)           shift; MODE=clean; WANT=("$@"); stroj ;;
  pomoc|help|-h|--help)         usage ;;
  *) print -r -- "$(t "Neznámá volba" "Unknown option"): $1"; print; usage; exit 1 ;;
esac
