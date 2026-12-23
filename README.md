<div align="center">

# macOS Cleaner (Čistič)

**Uvolní místo na disku Macu: mezipaměti, logy, buildy, staré verze programů a další.**
Aplikace pro macOS i skript v Terminálu, česky i anglicky.

### [Stáhnout](https://github.com/Berwiin/macos_cleaner/releases/latest) &nbsp;|&nbsp; [English](README.en.md) &nbsp;|&nbsp; [Podpořit](https://ko-fi.com/martinfilip)

</div>

Aplikace i skript mluví česky nebo anglicky podle jazyka systému.

Maže jen uvnitř domovské složky a systémové soubory nemění. Hlavní složky
(Plocha, Dokumenty, Obrázky a další) nesmaže nikdy.

## Aplikace

Nativní aplikace ve SwiftUI. Ukáže položky k úklidu s velikostmi, nechá tě je
zaškrtnout, vyčistí je a ukáže, kolik místa se uvolnilo. Umí i analýzu disku.

### Instalace

Funguje na macOS 14 a novějším, na Apple Silicon i Intelu.

**Jedním příkazem v Terminálu** (doporučeno):

```bash
curl -fsSL https://raw.githubusercontent.com/Berwiin/macos_cleaner/main/install.sh | zsh
```

Stáhne hotovou aplikaci, nainstaluje ji do Aplikací a spustí. Xcode není potřeba
a macOS ji nebude blokovat.

**Stažením:** v sekci [Releases](https://github.com/Berwiin/macos_cleaner/releases/latest)
stáhni `Cistic.dmg`, otevři ho a přetáhni Čistič do složky Aplikace. Aplikace není
podepsaná u Applu, takže ji macOS napoprvé zablokuje. Povolíš ji v Nastavení
systému › Soukromí a zabezpečení › tlačítko Přesto otevřít.

**Ze zdrojového kódu** (potřebuješ Xcode nebo Command Line Tools):

```bash
git clone https://github.com/Berwiin/macos_cleaner.git
cd macos_cleaner
zsh sestav.sh
```

Doporučuji dát aplikaci plný přístup k disku: Nastavení systému › Soukromí a
zabezpečení › Plný přístup k disku › Čistič. Bez toho nevidí koš a pár dalších
míst. Po každém novém sestavení je potřeba přístup zapnout znovu.

## Skript v Terminálu

```bash
zsh cistic.sh            # projde všechny položky a u každé se zeptá
zsh cistic.sh nahled     # jen ukáže, kolik místa jde uvolnit, nic nesmaže
zsh cistic.sh auto       # bez ptaní uklidí jen bezpečné věci
zsh cistic.sh analyza    # podrobný přehled toho, co na disku zabírá místo
zsh cistic.sh pomoc      # nápověda
zsh cistic.sh --en       # vynutí angličtinu (nebo --cs češtinu)
```

Když máš nainstalovanou aplikaci, skript je v ní a zkratku `cistic` si nastavíš takhle:

```bash
echo 'alias cistic="zsh /Applications/Čistič.app/Contents/Resources/cistic.sh"' >> ~/.zshrc && source ~/.zshrc
```

## Co uklízí

**Bezpečný úklid** (všechno se samo vytvoří znovu):
Homebrew, cache npm, mezipaměti aplikací, logy, mezivýsledky Xcode a podpora
zařízení, cache VS Code, složky `build` a `.dart_tool` ve Flutter projektech,
otevřené přílohy z Mailu. Koš jen po potvrzení.

**Hloubkový úklid** (věci se budou muset znovu stáhnout, vždy se ptá):
staré verze Autodesk Fusion (aktivní verze zůstane), simulátory Xcode,
mapy Garmin Express, pub cache Flutteru, Gradle, archivy Xcode, `~/.cache`,
složky `node_modules`, Docker a lokální snímky Time Machine.

## Podpoř projekt

<p align="center"><a href="https://ko-fi.com/martinfilip"><img src="assets/kofi-cs.svg" width="760" alt="Tenhle projekt běží na kávě. Podpoř ho na Ko-fi, ko-fi.com/martinfilip"></a></p>

Čistič je zdarma. Jestli ti ušetřil místo, kafe na **[ko-fi.com/martinfilip](https://ko-fi.com/martinfilip)** potěší.
Klikni na banner, nebo naskenuj QR kód telefonem. V aplikaci najdeš totéž pod tlačítkem Podpořit vpravo nahoře.
Pomůže i [zpráva, jak ti to fungovalo](https://github.com/Berwiin/macos_cleaner/issues).

## Soubory

| Soubor | Co dělá |
|---|---|
| `cistic.sh` | skript, který dělá všechnu práci |
| `Cistic.swift` | zdrojový kód aplikace |
| `ikona.swift` | nakreslí ikonu aplikace |
| `sestav.sh` | sestaví a nainstaluje aplikaci ze zdrojového kódu |
| `install.sh` | stáhne a nainstaluje hotovou aplikaci |
| `.github/workflows/vydani.yml` | GitHub sestaví aplikaci a přiloží ji k vydání |
| `assets/kofi.py` | vyrobí bannery pro Ko-fi |

## Nové vydání

Na GitHubu otevři Actions › Sestavení a vydání › Run workflow, zadej verzi
(třeba `1.1.0`) a spusť. GitHub aplikaci sestaví a vytvoří vydání se souborem
`Cistic.zip`. Stejně to funguje po poslání štítku:

```bash
git tag v1.1.0 && git push origin v1.1.0
```

<br>

<p align="center">⭐ <b><a href="https://github.com/Berwiin/macos_cleaner">Hvězdička na GitHubu taky pomůže.</a></b></p>
