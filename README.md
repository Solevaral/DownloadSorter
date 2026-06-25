# DownloadSorter

A lightweight Windows tray app that keeps your **Downloads** folder tidy by moving
files into subfolders named after their extension — `ZIP`, `EXE`, `TORRENT`, `PDF`,
`JPG`, … (files without an extension go to `OTHER`).

Runs in the system tray, written entirely in PowerShell + WinForms. **No install,
no dependencies.**

## Features

- 🗂️ Sorts files into per-extension subfolders (`ZIP`, `EXE`, `TORRENT`, …)
- ⚙️ **Auto mode:** a lightweight background sweep tidies new files automatically;
  plus a **Sort now** button for on-demand sorting
- ↩️ **Undo:** keeps a move log and can reverse the last sort
- 🛟 **Safe by design:** skips in-progress downloads (`.crdownload`, `.part`, …),
  skips locked files and files newer than a configurable age, never overwrites
  (auto-renames on name clashes), and only touches top-level files (never your
  category subfolders)
- 🚫 Per-extension ignore list
- 🪟 Custom watch folder, start with Windows, pause, minimize to tray on close

## Installation

1. Download `DownloadSorter.exe` from [**Releases**](../../releases).
2. Put it in any folder **(not inside Downloads)** and run it.
3. The settings window opens and a tray icon appears. No install needed.

> **SmartScreen / antivirus.** The app isn't code-signed, so Windows may warn you:
> "More info" → "Run anyway". If the file arrives blocked: right-click → Properties → "Unblock".

## Usage

- **Double-click the tray icon** — open settings.
- **Close button** — minimize to tray (keeps running).
- **Exit** — via the tray menu (right-click the icon → Exit).
- **Sort now / Undo last** — manual control from the settings window or tray.

## Settings

| Option | Description |
|---|---|
| Watch folder | Folder to organize (default: your Downloads) |
| Auto-sort in background | Periodically sort new files automatically |
| Sweep interval | How often the background sweep runs (seconds) |
| Ignore files newer than | Skip files younger than this — avoids catching in-progress downloads (seconds) |
| Ignored extensions | Extensions to leave untouched |
| Start with Windows | Launch automatically at sign-in |
| Keep undo log | Record moves so the last sort can be undone |

Settings live in `settings.json`; the undo journal lives in `movelog.json`
(both next to the program).

## Run from source

```powershell
powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -File DownloadSorter.ps1
```

Or run silently without a console — double-click `DownloadSorter.vbs`.
One-shot sort without the tray: `DownloadSorter.ps1 -SortNow`.

## Build the .exe

```powershell
Install-Module ps2exe -Scope CurrentUser
Invoke-ps2exe -inputFile DownloadSorter.ps1 -outputFile DownloadSorter.exe -noConsole -STA -iconFile DownloadSorter.ico -title DownloadSorter
```

## License

[MIT](LICENSE)
