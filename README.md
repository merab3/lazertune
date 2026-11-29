# LazerTune (beta)

**Fix and fine-tune osu!lazer on Windows in a few clicks.**
Stutters, input delay, black screen on start, no sound after switching headphones, the tablet cursor feeling off: each common problem gets a card. Switch on the ones you need, press **Apply**, and LazerTune changes the matching osu!lazer setting for you. It backs up first, and every change can be undone.

> ⚠️ **Work in progress.** This is a beta (1.2-beta). It has only been tested on a few PCs. Please report anything odd in [Issues](../../issues).

## What it does
- **Quick fixes:** fewer stutters, faster input handling, use your dedicated GPU, true fullscreen, DirectX 11 / OpenGL, lower sound delay (experimental), hold to pause, lock the scroll wheel, stay open on a second monitor, and more.
- **Check-up:** looks over your PC and osu!lazer for common problems and shows what is using disk space. It only looks unless you press a button.
- **Presets:** change many settings at once, and see exactly what will change first.
- **All settings:** every osu!lazer setting in one searchable list.
- **Import & backup:** add maps, skins and replays (with an optional watch folder), back up your settings, find lost maps.
- **History:** every change LazerTune makes is listed with an **Undo** button.

## What it never does
- It never patches, injects into or modifies osu!lazer or its install folder.
- It only edits osu!lazer's own settings files (`framework.ini`, `game.ini`) and a few per-app Windows graphics settings for `osu!.exe` (your user only, no admin rights needed).
- It imports files through the game's own command line, the same as double-clicking an `.osz`.
- It won't write anything while osu!lazer is running, and it always backs up before writing.
- It never deletes your maps, scores or files without asking.
- It has no network code and collects no data. Your token and username are never logged.

## Install
It's one PowerShell file that runs on stock Windows 10/11. There's nothing else to install.

1. Download `LazerTune.ps1` from the [latest release](../../releases).
2. Press **Win+R** and paste:
   ```
   powershell -NoProfile -ExecutionPolicy Bypass -File "%USERPROFILE%\Downloads\LazerTune.ps1"
   ```
3. (Optional) Run it once with `-Install` to add Start-menu and desktop shortcuts.

**Don't trust random scripts? Good.** The whole app is one readable text file, so open it in Notepad and look before running it. You can check the download against the SHA-256 in the release notes.

## Undo everything
Open **Quick fixes** and press **Turn everything off**, or use **Undo** on any entry in **History**. Settings backups live in `%APPDATA%\LazerTune`.

## Compatibility
Built against osu!lazer **2026.1117**. Newer versions usually work. Settings lazer doesn't recognise are left alone.

## Feedback
Open an issue with your Windows version, your lazer version and what happened. Screenshots help.

*LazerTune is a community project. It is not made or endorsed by ppy or osu!.*
