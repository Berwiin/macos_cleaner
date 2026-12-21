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

trap 'print; print -r -- "Přerušeno."; exit 130' INT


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
    print -rn -- "$(( t / 10 )),$(( t % 10 )) GB"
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
  print -rn -- "  ${Y}$1${N} [a/N] "
  read -r odp || return 1
  [[ $odp == [aAyY]* ]]
}

# Bezpečné mazání: jen uvnitř domovské složky a nikdy ne hlavní složky.
safe_rm() {
  local p
  for p in "$@"; do
    if [[ -z $p || $p != "$HOME"/?* || $p == *'/../'* || $p == */.. ]]; then
      print -r -- "  ${R}Přeskakuji podezřelou cestu: $p${N}"
      continue
    fi
    case ${p%/} in
      "$HOME"/(Library|Documents|Desktop|Downloads|Pictures|Movies|Music|Applications|Developer|Public|Scripts))
        print -r -- "  ${R}Hlavní složku nemažu: $p${N}"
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
      print -r -- "  ✓ hotovo"
      return 0
      ;;
  esac
  print
  print -r -- "  ${B}${name}${N}   ${C}$(human $size)${N}"
  [[ -n $note ]] && print -r -- "  ${D}${note}${N}"
  (( FOUND += size ))
  (( DRY )) && return 0
  if ask "Smazat?"; then
    "$@"
    print -r -- "  ${G}✓ hotovo${N}"
  else
    print -r -- "  ${D}přeskočeno${N}"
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
    print -r -- "${Y}Terminál nemá plný přístup k disku, takže koš a pár dalších míst neuvidím.${N}"
    print -r -- "${D}Zapneš ho v Nastavení systému › Soukromí a zabezpečení › Plný přístup k disku.${N}"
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
  offer brew "Homebrew: staré verze a stažené balíčky" $k "Nainstalované programy zůstanou." brew_clean
}
brew_clean() { brew cleanup --prune=all >/dev/null 2>&1; }

step_npm() {
  skip npm && return 0
  command -v npm >/dev/null 2>&1 || return 0
  offer npm "Cache npm" $(kb "$HOME/.npm/_cacache") "" npm_clean
}
npm_clean() { npm cache clean --force >/dev/null 2>&1; }

step_caches() {
  skip cache && return 0
  local c=$HOME/Library/Caches
  offer cache "Mezipaměti aplikací" $(kb "$c") \
    "Aplikace si je vytvoří znovu. Nejvíc zabírá:"$'\n'"$(top_in "$c" 5)" \
    empty_dir "$c"
}

step_logs() {
  skip logy && return 0
  offer logy "Logy a hlášení o pádech" $(kb "$HOME/Library/Logs") "" empty_dir "$HOME/Library/Logs"
}

step_xcode() {
  skip xcode && return 0
  local dev=$HOME/Library/Developer
  local -a p
  p=("$dev/Xcode/DerivedData" "$dev"/Xcode/*DeviceSupport(N/) "$dev/CoreSimulator/Caches")
  offer xcode "Xcode: mezivýsledky buildů a podpora zařízení" $(kb "${p[@]}") \
    "Xcode si je vytvoří znovu. Po připojení iPhonu bude chvíli připravovat zařízení." \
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
  offer vscode "VS Code: mezipaměti" $(kb "${p[@]}") "Před smazáním zavři VS Code." safe_rm "${p[@]}"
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
  offer flutter "Buildy Flutter projektů (${#FL_DIRS})" $total \
    "Složky build a .dart_tool, při dalším spuštění projektu se vytvoří znovu.$list" \
    flutter_clean
}
flutter_clean() {
  local dir
  for dir in "${FL_DIRS[@]}"; do safe_rm "$dir/build" "$dir/.dart_tool"; done
}

step_mail() {
  skip mail && return 0
  local m="$HOME/Library/Containers/com.apple.mail/Data/Library/Mail Downloads"
  offer mail "Otevřené přílohy z Mailu" $(kb "$m") "Jen kopie, originály zůstanou ve zprávách." empty_dir "$m"
}

step_trash() {
  (( AUTO )) && return 0
  skip kos && return 0
  offer kos "Koš" $(kb "$HOME/.Trash") "Smaže soubory v koši natrvalo." empty_dir "$HOME/.Trash"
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
      print -r -- "  ${D}Autodesk Fusion: nepoznám aktivní verzi, takže nic nemažu.${N}"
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
        emit fusion $(kb "${old[@]}") "Staré verze Autodesk Fusion (${#old})" "Fusion právě běží. Zavři ho a prohledej znovu." 1
        return 0 ;;
      clean)
        print -r -- "• Autodesk Fusion běží, staré verze jsem nechal."
        return 0 ;;
    esac
    print
    print -r -- "  ${B}Staré verze Autodesk Fusion${N}   ${C}$(human $(kb "${old[@]}"))${N}"
    print -r -- "  ${Y}Fusion právě běží. Zavři ho a spusť čistič znovu.${N}"
    return 0
  fi
  offer fusion "Staré verze Autodesk Fusion (${#old})" $(kb "${old[@]}") \
    "Aktivní verze ${keep[1][1,8]} zůstane, smažu jen ty starší." \
    safe_rm "${old[@]}"
}

sim_total() {
  has_simctl || return 0
  local l
  for l in ${(f)"$(xcrun simctl runtime list 2>/dev/null)"}; do
    if [[ $l == *'Total Disk Images'* && $l =~ '\(([0-9.]+) ?([KMGT])B?\)' ]]; then
      print -rn -- "${match[1]/./,} ${match[2]}B"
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
        emit "sim:${ids[i]}" -1 "Simulátor ${names[i]}" "Všechny simulátory dohromady zabírají ${total:-hodně místa}. Pro vývoj si nech aspoň jeden."
      done
      return 0 ;;
    clean)
      for (( i = 1; i <= ${#ids}; i++ )); do
        want "sim:${ids[i]}" || continue
        print -r -- "• Simulátor ${names[i]}"
        if xcrun simctl runtime delete "${ids[i]}" >/dev/null 2>&1; then
          print -r -- "  ✓ smazáno"
        else
          print -r -- "  nepodařilo se, zkus to v Xcode › Settings › Components"
        fi
      done
      return 0 ;;
  esac
  print
  print -r -- "  ${B}Simulátory iOS a dalších systémů${N}   ${C}${total}${N}"
  for (( i = 1; i <= ${#ids}; i++ )); do
    print -r -- "    $i)  ${names[i]}"
  done
  print -r -- "  ${D}Smaž hlavně starší nebo zdvojené verze. Pro vývoj si nech aspoň jednu.${N}"
  (( DRY )) && return 0
  print -rn -- "  ${Y}Napiš čísla ke smazání (třeba 1 2), nebo jen Enter:${N} "
  read -r sel || return 0
  for i in ${=sel//,/ }; do
    [[ $i == <-> ]] && (( i >= 1 && i <= ${#ids} )) || continue
    if xcrun simctl runtime delete "${ids[i]}" >/dev/null 2>&1; then
      print -r -- "  ${G}✓ smazáno: ${names[i]}${N}"
    else
      print -r -- "  ${R}Nepodařilo se smazat ${names[i]}. Zkus to v Xcode › Settings › Components.${N}"
    fi
  done
}

step_garmin() {
  skip garmin && return 0
  local m="$HOME/Library/Application Support/Garmin/Express/UniversalMaps"
  offer garmin "Mapy Garmin Express" $(kb "$m") "Kopie map v počítači. Mapy nahrané v hodinkách zůstanou." safe_rm "$m"
}

step_pub() {
  skip pub && return 0
  local pc=${PUB_CACHE:-$HOME/.pub-cache}
  local -a p
  p=("$pc/hosted" "$pc/hosted-hashes" "$pc/git" "$pc/_temp")
  offer pub "Balíčky Flutteru a Dartu (pub cache)" $(kb "${p[@]}") \
    "Stáhnou se znovu při příštím flutter pub get nebo buildu." \
    safe_rm "${p[@]}"
}

step_gradle() {
  skip gradle && return 0
  local g=$HOME/.gradle
  offer gradle "Gradle (Android buildy)" $(kb "$g/caches" "$g/wrapper/dists") \
    "Při dalším Android buildu se potřebné části stáhnou znovu." \
    safe_rm "$g/caches" "$g/wrapper/dists"
}

step_archives() {
  skip archivy && return 0
  local a="$HOME/Library/Developer/Xcode/Archives"
  offer archivy "Archivy Xcode" $(kb "$a") \
    "Potřebuješ je jen k odeslání aplikace do App Store nebo k rozboru pádů." \
    empty_dir "$a"
}

step_dotcache() {
  skip dotcache && return 0
  local c="$HOME/.cache"
  offer dotcache "Složka ~/.cache (nástroje z příkazové řádky)" $(kb "$c") \
    "Nejvíc zabírá (zkontroluj, jestli tam nemáš stažené AI modely):"$'\n'"$(top_in "$c" 5)" \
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
  offer node "Složky node_modules v projektech (${#NM_DIRS})" $total \
    "Obnovíš je příkazem npm install v daném projektu.$list" \
    safe_rm "${NM_DIRS[@]}"
}

step_docker() {
  skip docker && return 0
  command -v docker >/dev/null 2>&1 || return 0
  docker info >/dev/null 2>&1 || return 0
  case $MODE in
    list)
      emit docker -1 "Docker: nepoužívané obrazy, kontejnery a cache" "Data ve volumes zůstanou."
      return 0 ;;
    clean)
      print -r -- "• Docker"
      docker system prune -af >/dev/null 2>&1
      print -r -- "  ✓ hotovo"
      return 0 ;;
  esac
  print
  print -r -- "  ${B}Docker: nepoužívané obrazy, kontejnery a cache${N}"
  docker system df 2>/dev/null | sed 's/^/    /'
  (( DRY )) && return 0
  if ask "Smazat nepoužívané? Data ve volumes zůstanou."; then
    docker system prune -af >/dev/null 2>&1
    print -r -- "  ${G}✓ hotovo${N}"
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
      emit tm -1 "Lokální snímky Time Machine ($n)" "macOS je maže sám, když dochází místo. Smazání chce heslo správce."
      return 0 ;;
    clean)
      print -r -- "• Lokální snímky Time Machine"
      if osascript -e 'do shell script "/usr/bin/tmutil thinlocalsnapshots / 999999999999 4" with administrator privileges' >/dev/null 2>&1; then
        print -r -- "  ✓ hotovo"
      else
        print -r -- "  přeskočeno, heslo správce nebylo zadáno"
      fi
      return 0 ;;
  esac
  print
  print -r -- "  ${B}Lokální snímky Time Machine${N}   ${C}$n ks${N}"
  print -r -- "  ${D}macOS je maže sám, když dochází místo. Smazání chce heslo správce.${N}"
  (( DRY )) && return 0
  if ask "Smazat?"; then
    sudo tmutil thinlocalsnapshots / 999999999999 4 >/dev/null 2>&1 && print -r -- "  ${G}✓ hotovo${N}"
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
    (( PERM_ERR )) && print -r -- "Pár souborů chrání systém nebo je právě používá aplikace, ty jsem přeskočil."
    print -r -- "Hotovo."
  fi
  return 0
}

uklid() {
  local start end diff
  find_roots
  start=$(free_kb)
  print -r -- "${B}Čistič pro Mac${N}"
  print -r -- "Volné místo: ${B}$(human $start)${N}"
  if (( DRY )); then
    print -r -- "${D}Režim náhledu: jen počítám, nic nemažu.${N}"
  elif (( AUTO )); then
    print -r -- "${D}Automatický režim: uklidím jen bezpečné věci a na nic se neptám.${N}"
  else
    print -r -- "${D}U každé položky se zeptám, Enter znamená ne. Před úklidem zavři ostatní aplikace.${N}"
  fi
  check_fda

  section "Bezpečný úklid · všechno se samo vytvoří znovu"
  print -r -- "${D}Počítám velikosti, chvíli to potrvá…${N}"
  LEVEL=bezpecne
  safe_steps

  if (( ! AUTO )); then
    section "Hloubkový úklid · tyhle věci se budou muset znovu stáhnout"
    if (( DRY )) || ask "Projít i hloubkový úklid?"; then
      LEVEL=hloubkove
      deep_steps
    fi
  fi

  print
  if (( DRY && FOUND == 0 )); then
    print -r -- "${G}Není co uklízet.${N}"
  elif (( DRY )); then
    print -r -- "${B}Celkem jde uvolnit zhruba $(human $FOUND)${N} ${D}(bez simulátorů, Dockeru a Time Machine)${N}"
    print -r -- "Úklid spustíš příkazem ${B}$PROG${N}."
  else
    sync
    end=$(free_kb)
    diff=$(( end - start ))
    print -r -- "${B}Hotovo.${N} Volné místo: $(human $start) → ${G}${B}$(human $end)${N}"
    (( diff > 0 )) && print -r -- "Uvolněno: ${G}$(human $diff)${N}"
    print -r -- "${D}macOS někdy započítá uvolněné místo až po chvíli nebo po restartu.${N}"
  fi
  (( PERM_ERR )) && print -r -- "${D}Pár souborů chrání systém nebo je právě používá aplikace, ty jsem přeskočil. To je normální.${N}"
  return 0
}

analyza() {
  local -a items lib ai
  local f k t
  print -r -- "${B}Přehled místa na disku${N}"
  print -r -- "Volné místo: ${B}$(human $(free_kb))${N}"
  check_fda
  print -r -- "${D}Počítám, u plného disku to může trvat i pár minut…${N}"

  section "Největší složky v domovské složce"
  items=("$HOME"/*(DN) "$HOME"/Library/*(DN))
  (( ${#items} )) && du -sk -- "${items[@]}" 2>/dev/null | sort -rn | head -n 20 | fmt_du

  for f in "Application Support" Caches Containers "Group Containers"; do
    section "Největší v Library/$f"
    t=$(top_in "$HOME/Library/$f" 6)
    print -r -- "${t:-    ${D}nic velkého${N}}"
  done

  section "Soubory větší než 1 GB"
  t=$(find "$HOME" -type f -size +1G 2>/dev/null | while IFS= read -r f; do
    k=$(du -sk -- "$f" 2>/dev/null | cut -f1)
    [[ $k == <-> ]] && (( k >= 1048576 )) && print -r -- "$k"$'\t'"$f"
  done | sort -rn | head -n 15 | fmt_du)
  print -r -- "${t:-    ${D}žádné${N}}"

  section "Další"
  k=$(kb "$HOME/Library/Application Support/MobileSync/Backup")
  (( k > 0 )) && print -r -- "  Zálohy iPhonu: $(human $k)  ${D}(spravuješ je ve Finderu po připojení iPhonu)${N}"
  lib=("$HOME"/Pictures/*.photoslibrary(N))
  (( ${#lib} )) && print -r -- "  Knihovna Fotek: $(human $(kb "${lib[@]}"))  ${D}(zmenšíš ji volbou Optimalizovat úložiště Macu ve Fotkách)${N}"
  t=$(sim_total)
  [[ -n $t ]] && print -r -- "  Simulátory Xcode: $t  ${D}(smažeš je v hloubkovém úklidu)${N}"
  ai=(/System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_*(N/) /System/Volumes/Data/System/Library/AssetsV2/com_apple_MobileAsset_UAF_FM_*(N/))
  if (( ${#ai} )); then
    print -r -- "  Modely Apple Intelligence: ${Y}na disku jsou${N}  ${D}(chrání je systém)${N}"
  else
    print -r -- "  Modely Apple Intelligence: ${G}na disku nejsou${N}"
  fi

  if [[ -z ${CISTIC_APP:-} ]]; then
    print
    print -r -- "Kolik z toho jde bezpečně smazat, ukáže ${B}$PROG nahled${N}."
  fi
  return 0
}

usage() {
  print -r -- "${B}Čistič pro Mac${N}

Použití:
  $PROG            projde všechny položky a u každé se zeptá
  $PROG nahled     jen ukáže, kolik místa jde uvolnit, nic nesmaže
  $PROG auto       bez ptaní uklidí jen bezpečné věci
  $PROG analyza    podrobný přehled toho, co na disku zabírá místo
  $PROG pomoc      tahle nápověda

Maže jen uvnitř tvé domovské složky, systémové soubory nemění."
}


### Start

[[ $OSTYPE == darwin* ]] || { print -r -- "Tenhle čistič je jen pro macOS."; exit 1; }
(( EUID == 0 )) && { print -r -- "Nespouštěj mě přes sudo, o heslo si řeknu sám, až bude potřeba."; exit 1; }
[[ -n $HOME && -d $HOME && $HOME != / ]] || { print -r -- "Nenašel jsem domovskou složku."; exit 1; }

case ${1:-} in
  "")                           uklid ;;
  nahled|náhled|-n|--dry-run)   DRY=1;  uklid ;;
  auto|-a|-y|--auto)            AUTO=1; uklid ;;
  analyza|analýza|-r|--report)  analyza ;;
  polozky|--list)               MODE=list; stroj ;;
  smaz|--clean)                 shift; MODE=clean; WANT=("$@"); stroj ;;
  pomoc|help|-h|--help)         usage ;;
  *) print -r -- "Neznámá volba: $1"; print; usage; exit 1 ;;
esac
