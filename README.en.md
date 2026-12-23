<div align="center">

# macOS Cleaner

**Frees up disk space on your Mac: caches, logs, builds, old app versions and more.**
A macOS app and a Terminal script, in English and Czech.

### [Download](https://github.com/Berwiin/macos_cleaner/releases/latest) &nbsp;|&nbsp; [Česky](README.md) &nbsp;|&nbsp; [Support](https://ko-fi.com/martinfilip)

</div>

The app and the script speak English or Czech depending on your system language.

It only deletes inside your home folder and never touches system files. Main
folders (Desktop, Documents, Pictures and others) are never deleted.

## App

A native SwiftUI app. It shows the items that can be cleaned with their sizes,
lets you tick them, cleans them and shows how much space was freed. It can also
analyze your disk.

### Install

Works on macOS 14 or newer, on Apple Silicon and Intel.

**One command in Terminal** (recommended):

```bash
curl -fsSL https://raw.githubusercontent.com/Berwiin/macos_cleaner/main/install.sh | zsh
```

Downloads the ready made app, installs it to Applications and opens it. No Xcode
needed and macOS won't block it.

**Download:** from [Releases](https://github.com/Berwiin/macos_cleaner/releases/latest)
download `Cistic.dmg`, open it and drag the app to the Applications folder. The app isn't
notarized by Apple, so macOS blocks it the first time. Allow it in System Settings ›
Privacy & Security › Open Anyway.

**From source** (needs Xcode or Command Line Tools):

```bash
git clone https://github.com/Berwiin/macos_cleaner.git
cd macos_cleaner
zsh sestav.sh
```

Give the app Full Disk Access: System Settings › Privacy & Security › Full Disk
Access › Cleaner. Without it, it can't see the Trash and a few other places.

## Terminal script

```bash
zsh cistic.sh            # goes through all items and asks about each one
zsh cistic.sh preview    # only shows how much space can be freed, deletes nothing
zsh cistic.sh auto       # cleans only safe items without asking
zsh cistic.sh analyze    # detailed overview of what takes up disk space
zsh cistic.sh help       # help
zsh cistic.sh --en       # force English (or --cs for Czech)
```

With the app installed, the script is inside it. Add a `cistic` shortcut like this:

```bash
echo 'alias cistic="zsh /Applications/Čistič.app/Contents/Resources/cistic.sh"' >> ~/.zshrc && source ~/.zshrc
```

## What it cleans

**Safe cleanup** (everything is recreated automatically):
Homebrew, npm cache, app caches, logs, Xcode build data and device support,
VS Code caches, `build` and `.dart_tool` folders in Flutter projects, opened Mail
attachments. The Trash only after you confirm.

**Deep cleanup** (these have to be downloaded again, it always asks):
old Autodesk Fusion versions (the active one stays), Xcode simulators,
Garmin Express maps, Flutter pub cache, Gradle, Xcode archives, `~/.cache`,
`node_modules` folders, Docker and local Time Machine snapshots.

## Support the project

<p align="center"><a href="https://ko-fi.com/martinfilip"><img src="assets/kofi.svg" width="760" alt="This project runs on coffee. Support it on Ko-fi, ko-fi.com/martinfilip"></a></p>

Cleaner is free. If it saved you some space, a coffee on **[ko-fi.com/martinfilip](https://ko-fi.com/martinfilip)** is welcome.
Click the banner or scan the QR code with your phone. The app has the same under the Support button in the top right.
[A note on how it worked for you](https://github.com/Berwiin/macos_cleaner/issues) helps too.

## New release

On GitHub open Actions › Sestavení a vydání › Run workflow, enter a version
(e.g. `1.2.0`) and run it. GitHub builds the app and creates a release with
`Cistic.zip`.

<br>

<p align="center">⭐ <b><a href="https://github.com/Berwiin/macos_cleaner">A star on GitHub helps too.</a></b></p>
