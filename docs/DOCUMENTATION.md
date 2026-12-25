# ShutTimer - Detailed documentation

This document describes exactly what ShutTimer does on your system: how it runs, what it creates, what it changes in the registry, which programs it calls, and how to remove everything.

## Table of contents

0. [Installation and getting started](#0-installation-and-getting-started)
1. [How it works](#1-how-it-works)
2. [Requirements](#2-requirements)
3. [Running the PowerShell script](#3-running-the-powershell-script)
4. [Running the .exe and building it yourself](#4-running-the-exe-and-building-it-yourself)
5. [User interface reference](#5-user-interface-reference)
6. [Behavior in detail](#6-behavior-in-detail) (including first launch, 6.9)
7. [Everything ShutTimer writes to your system](#7-everything-shuttimer-writes-to-your-system)
8. [Registry](#8-registry)
9. [Shortcuts](#9-shortcuts)
10. [External programs called](#10-external-programs-called)
11. [Configuration file](#11-configuration-file)
12. [Icons](#12-icons)
13. [Languages and themes](#13-languages-and-themes)
14. [Security and privacy](#14-security-and-privacy)
15. [Uninstall and clean-up](#15-uninstall-and-clean-up)
16. [Troubleshooting](#16-troubleshooting)
17. [Limitations](#17-limitations)
18. [How this project was made](#18-how-this-project-was-made)

---

## 0. Installation and getting started

ShutTimer has **no installer**. You download one file, run it, and on the first launch it asks where to keep itself.

### 0.1 Choose your version

| Version | File | Good for |
|---|---|---|
| Script | `ShutTimer.ps1` | Readable source, no antivirus false positive. Needs Windows PowerShell 5.1 (already in Windows 10/11). |
| Program | `ShutTimer.exe` | Double-click and go. SmartScreen or an antivirus may warn (see 4.1). |

Both are on the [Releases page](https://github.com/frbigblow/ShutTimer/releases/latest) and behave the same.

### 0.2 Step by step

1. **Download** `ShutTimer.ps1` or `ShutTimer.exe` from the latest release.
2. **Put it in an empty folder** of your choice (for example `C:\Users\you\ShutTimer`). Avoid Desktop, Downloads or a folder full of files: ShutTimer will warn you.
3. **Run it**:
   - `.ps1`: right-click, then **Run with PowerShell**. If Windows refuses: right-click the file, **Properties**, tick **Unblock**, **OK**, and try again (see 3.2).
   - `.exe`: double-click. If SmartScreen warns: **More info**, then **Run anyway**.
4. **First-launch window.** Check or change the install folder, pick your language (English is built in; the other languages are listed from GitHub and downloaded when you choose one, so this needs an internet connection), tick what you want (start with Windows, Start menu, desktop shortcut, tray), then click **Install in this folder**. ShutTimer copies itself there, creates a `ShutTimerData` folder for its settings and language files, restarts from the new place and (if you left the box ticked) deletes the old copy. Details in 6.9.
5. **Use it**: click a preset, or set a time and click **Start**. The window goes to the tray; double-click the tray icon to bring it back; **Cancel timer** stops everything.

Next launches go straight to the main window.

### 0.3 Quick tour

| I want to... | Do this |
|---|---|
| Shut down in 1h20 | Click the **1h20** preset |
| Shut down in an unusual time | Type it in the `HH : MM` fields (or use the wheel / slider / `+5 min`), click **Start** |
| Shut down at 23:30 | In "Or at a specific time", set 23:30, click its **Start** |
| Restart / sleep / hibernate instead | **Settings**, **Action at the end** |
| Open my movie player with the timer | **Settings**, **Programs / cmd**, add it, choose "When the timer starts" |
| Close my apps before shutdown | **Settings**, **Taskkill**, add the process, choose "Before shutdown" |
| Change the preset buttons | **Settings**, **Edit preset times** |
| Allow a slider longer than 8 hours | **Settings**, **Slider maximum (hours)** |
| Start ShutTimer with Windows | **Settings**, tick **Start with Windows** |
| Update | **Settings**, **Updates**, **Check for updates** |
| Cancel | **Cancel timer** (or `shutdown /a` in a terminal) |

### 0.4 Updating and moving

- **Update:** use the Updates window (6.8) or simply replace the file with the new release. Your `ShutTimerData` folder is kept.
- **Moving:** move the whole folder (program + `ShutTimerData`) and launch it once from its new place; autostart and shortcuts are fixed automatically.
- **Upgrading from 1.3.0:** replace the file (or use the Updates window). Your settings, lists and times are kept. Since 1.3.1 the languages are separate files: your language is downloaded once from GitHub at the first start (English if you are offline; pick it again in Settings later).
- **Upgrading from 1.2.x or older:** run the new file once. The first-launch window offers to delete the old copy; the settings stored in `%APPDATA%\ShutTimer` are imported once (the folder itself is left untouched, delete it yourself if you wish).

---

## 1. How it works

ShutTimer is a single PowerShell script (`ShutTimer.ps1`) that draws a Windows Forms window. It can also be compiled to a `.exe` (see section 4); both behave the same.

Since 1.3.1, ShutTimer is built on the author's own script template, **BigBlow_PoshTemplate**. The template provides the common parts (first-launch installer, shortcuts, autostart, tray, settings window, languages and themes as JSON files, GitHub updates, DPI, memory trimming); ShutTimer adds the timer itself, the lists and the time fields.

When you start a timer, ShutTimer does **not** count the time itself. It asks Windows to do it:

```
shutdown.exe /s /t <seconds>
```

This is the key design point: the countdown lives inside Windows, not inside ShutTimer. So:

- Closing ShutTimer (window, tray, `.exe` closed, script ended) **does not cancel** the shutdown.
- Cancelling is done with `shutdown.exe /a`, which ShutTimer calls when you press **Cancel timer**.
- ShutTimer saves the planned shutdown time in its config file, so when you reopen it, the countdown shows up again.

**Other actions.** The **Action at the end** drop-down in Settings chooses what happens at the end: *Shut down*, *Restart*, *Sleep*, *Hibernate*, *Sign out* or *Lock*. Only the first two can be delegated to Windows (`shutdown.exe /s` or `/r`, same behavior as above). Windows has no timer for the other four, so ShutTimer counts the time itself and performs the action when the time is reached: **the app must stay open** (tray is fine) until then. If you quit it, the action is not performed. If the end time is more than 2 minutes in the past when ShutTimer notices (for example the PC was asleep), the timer is simply cleared and nothing is done.

What ShutTimer itself needs to stay running for: the Sleep / Hibernate / Sign out / Lock actions, the optional **"Before shutdown"** actions (see 6.4), the tray icon, and the live countdown display.

## 2. Requirements

- Windows 10 or Windows 11
- Windows PowerShell 5.1 (included with Windows) for the `.ps1`; nothing for the `.exe`
- Internet access is optional: it is only used for updates and to download languages or themes (section 14)
- No administrator rights (data is written in the folder you install ShutTimer in, plus a few values in `HKEY_CURRENT_USER`). The folder must be writable by your user account
- Killing processes of other users or elevated (administrator) programs with the Taskkill list needs ShutTimer itself to run as administrator

## 3. Running the PowerShell script

### 3.1 Normal launch

Right-click `ShutTimer.ps1`, then **Run with PowerShell**.

Or from a PowerShell window:

```powershell
powershell -ExecutionPolicy Bypass -File .\ShutTimer.ps1
```

### 3.2 "Running scripts is disabled" / blocked file

- **Downloaded file:** right-click, **Properties**, tick **Unblock**, **OK**. Or in PowerShell: `Unblock-File .\ShutTimer.ps1`
- **Execution policy:** the right-click **Run with PowerShell** entry usually lets the script run for that one process, and the shortcuts and autostart entry created by ShutTimer use `-ExecutionPolicy Bypass` for their own process. Nothing is changed system-wide.

### 3.3 Hidden relaunch (no console window)

When started normally, the script relaunches itself once with:

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "<script>" -Relaunched
```

and the first instance exits. This is how the console window disappears. The `-Relaunched` switch tells the second instance not to relaunch again.

Because Windows applies the "hidden" start mode to the first window of the relaunched process, ShutTimer explicitly shows its window once at startup in that case.

The relaunch is skipped when:

- the script runs inside **PowerShell ISE** (it just runs directly, which is handy for debugging), or
- ShutTimer runs as a compiled `.exe`, or
- the script has no file path (for example, code pasted in a console).

### 3.4 Keep the file where it is

Autostart and shortcuts store the **path of the script/exe**. If you move the file, just launch it once from its new place: ShutTimer rewrites the autostart entry and existing shortcuts at every startup, so the paths are fixed automatically.

Your settings live in the `ShutTimerData` folder **next to the program** (see 6.9). If you move the program, move the whole folder with it (program + `ShutTimerData`). If you move only the program, ShutTimer finds no settings and shows the first-launch window again.

## 4. Running the .exe and building it yourself

### 4.1 Using the .exe

Double-click `ShutTimer.exe`. No installation.

The `.exe` is the same script compiled with [ps2exe](https://github.com/MScholtes/PS2EXE). Some antivirus engines and SmartScreen flag **any** executable produced by ps2exe because it embeds a script. If that bothers you, use the `.ps1` (readable source) or build the `.exe` yourself.

### 4.2 Building the .exe

```powershell
Install-Module ps2exe -Scope CurrentUser
Invoke-ps2exe .\ShutTimer.ps1 .\ShutTimer.exe -noConsole -STA -iconFile .\app.ico -title ShutTimer -product ShutTimer -company frbigblow -version 1.3.1.0 -copyright "frbigblow"
```

The last four options fill the file properties of the `.exe` (right-click > Properties > Details). A `.ps1` file cannot have such properties in Windows, so the version, author and GitHub link are written in the header comment of the script.

- `-noConsole` is required (no black window).
- `-STA` is required: without it, the file picker of the Programs list can crash.
- `-iconFile` is optional; it sets the icon of the `.exe` file itself. It is independent from the base64 icons described in section 12.

### 4.3 How the script detects the .exe

At startup, ShutTimer looks at the name of its own process (`[System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName`):

- `powershell.exe`, `pwsh.exe` or `powershell_ise.exe` -> it is a script, launched through PowerShell
- anything else -> it is a compiled `.exe`

In `.exe` mode:

- no hidden relaunch;
- the autostart entry and the shortcuts point **directly to the .exe** (no `powershell.exe -File ...`);
- shortcuts are created with a normal window (not minimized).

## 5. User interface reference

### 5.1 Main window

From top to bottom:

| Element | What it does |
|---|---|
| **5 preset buttons** | Starts the timer immediately with that duration. Default: 40 min, 50 min, 1h20, 2h, 4h. The custom time fields and the slider move to the same value. |
| **Custom time `HH : MM`** | Two dark number fields (hours, minutes). You can type in them, use the arrows above and below each field, or put the mouse over the hours or the minutes and use the **mouse wheel** (up = +1, down = -1). Typing two digits in the hours jumps to the minutes. Values are corrected automatically (for example 90 minutes becomes 1 h 30). The maximum is set in Settings (default 8 h). The last value is remembered. |
| **Slider** | From 5 minutes to the maximum, in 5 minute steps. It always stays in sync with the fields. |
| **- 5 min / Start / + 5 min** | `- 5 min` and `+ 5 min` adjust the custom time. **Start** starts the timer with the custom time. |
| **"Or at a specific time"** | A second `HH : MM` field (same design, same keyboard / arrows / wheel, 24-hour clock, wraps from 23 to 00) and its own **Start** button. ShutTimer computes the time left until the next occurrence of that time (today, or tomorrow if it has passed; a label next to the field says which) and sends it to `shutdown.exe /t`. **No scheduled task is created.** The chosen time is remembered. |
| **Header** | Shows the chosen action, for example "Shut down in...". The action itself is chosen in **Settings**. |
| **Status line** | "<Action> at HH:mm - H:MM:SS left", refreshed every second while the window is shown. |
| **Cancel timer** | Runs `shutdown /a` and clears the saved end time. Enabled only when a timer is running. |
| **Settings** | Opens the Settings window. |

Presets, the slider, the `- 5 / + 5` buttons and the typed values all work on the same custom time. Clicking a time while a shutdown is already scheduled **replaces** it with the new duration.

### 5.2 Settings window

Four zones, from top to bottom.

**Zone 1 - general**

| Item | Description |
|---|---|
| **Language** | English is built in, the others are files (see 13). Languages not yet on your PC are shown with a down arrow and are downloaded when you pick them. Applied immediately; the window reopens in the new language. |
| **Theme** | Dark (built in), Light or ShutTimer (both downloaded on first use), see 5.6. Applied immediately. |
| **Refresh button** (next to the theme) | Re-reads the list of languages and themes on GitHub, updates the files already downloaded, and picks up files you added by hand. |
| **Action at the end** | Shut down, Restart, Sleep, Hibernate, Sign out or Lock (see section 1). Remembered; applies to the next timer. |
| **Slider maximum (hours)** | From 1 to 24 hours (default 8). Changes the maximum of the slider, of the custom time fields and of the preset editor, immediately. |

**Zone 2 - buttons** (all the same size)

| Item | Description |
|---|---|
| **Programs / cmd (n)...** | The list of programs and commands (see 5.3). |
| **Taskkill (n)...** | The list of processes to close (see 5.4). |
| **Edit preset times...** | Change the 5 preset buttons (5.5). |
| **Open folder** | Opens File Explorer on the program, with the file selected. |

**Zone 3 - check boxes**

| Item | Description |
|---|---|
| **Start with Windows** | Adds/removes the autostart registry value (section 8). |
| **Add to Start menu** | Creates/removes the Start menu shortcut (section 9). |
| **Desktop shortcut** | Creates/removes the desktop shortcut (section 9). |
| **Minimize to the system tray** | After starting a timer, the window goes to the tray. Also: the close button sends the window to the tray while a timer is running. When off, there is no tray icon. |
| **Minimize the window (taskbar)** | After starting a timer, the window is minimized to the taskbar. Only available when "tray" is off. |
| **Close ShutTimer after the timer starts** | Closes the app once the timer is running (see 6.5 for the exception). |

**Zone 4 - footer**

| Item | Description |
|---|---|
| **ShutTimer vX.Y.Z** | Name and version of the software. |
| **Updates** | Opens the Updates window (see 6.8). |
| **Close** | Closes the Settings window. |

### 5.3 Programs / commands window

A list of things launched together with the timer. Two kinds of entries:

- **App or file...**: you pick a file with the normal Windows file picker, and optionally type arguments. It is started with `Start-Process`, so it works for programs (`.exe`), documents and media (opened with their default app), and `.lnk` shortcuts. The working directory is the folder of the file.
- **cmd command...**: a command line run with `cmd.exe /c "<your command>"`. A console window is visible.

Buttons: add, **Delete** (selected entry), **Run now** (runs the whole list immediately, without starting a timer).

At the bottom, choose **when** the list runs: *Manual only*, *When the timer starts*, or *Before shutdown* (N minutes before, 1 to 600).

### 5.4 Taskkill window

A list of process names (for example `vlc.exe`). The box at the top lists the processes currently running so you can pick one with the mouse; you can also type a name. If you type a name without extension, `.exe` is added.

**Kill now** (after a confirmation) kills every process of the list. The same *Manual only / When the timer starts / Before shutdown* choice exists at the bottom.

### 5.5 Edit preset times window

Five numeric fields (1 minute up to the slider maximum set in Settings, 8 hours by default; arrows move by 5). The label next to each field shows the result (for example 85 -> `1h25`). **Save** applies and stores them, **Default** restores 40/50/80/120/240, **Cancel** closes without changes.

### 5.6 Theme

Three themes exist: **Dark** (built in), **Light**, and **ShutTimer** (navy blue and red, the colors of the logo). Light and ShutTimer are files downloaded from GitHub the first time you choose them. A theme is a small JSON file of colors and the font (see 13). The title bar follows the theme on Windows 10 1809+ and Windows 11. Standard Windows dialogs (the file picker and the small text input boxes) cannot be themed and stay light.

## 6. Behavior in detail

### 6.1 Starting a timer

For a duration of *N* minutes, ShutTimer:

1. Runs `shutdown.exe /a` (cancels any pending shutdown, **including one scheduled by another tool**).
2. For Shut down / Restart, runs `shutdown.exe /s /t <N x 60>` (or `/r`). For the other actions nothing is sent to Windows: ShutTimer keeps the end time and acts itself. If it returns an error code, a message shows the code and nothing else happens.
3. Saves the end time and the Windows boot time in the config file.
4. If **no timer was active before**, runs the lists set to *When the timer starts* (Taskkill first, then Programs).
5. Applies the window options (6.5).

Because of step 4, changing the duration of a running timer does not relaunch your programs.

> `shutdown /t` with a value above 0 implies `/f`: applications are closed without asking, so **unsaved work is lost**. Windows may also show its own "you're about to be signed out" notification.

**Starting at a clock time.** The time selector does the same, with `<seconds until that time>` instead of `<N x 60>`. The countdown, the cancel button and the saved end time work exactly as for the other buttons. It is a one-shot countdown, not a recurring schedule.

### 6.2 Cancelling

**Cancel timer** (window or tray menu) runs `shutdown.exe /a` and clears the saved end time.

### 6.3 Reopening ShutTimer during a countdown

At startup the saved end time is checked:

- If it is in the past, it is discarded.
- If the Windows boot time changed since the timer was started (the PC rebooted, so the scheduled shutdown no longer exists), it is discarded.
- Otherwise the countdown is displayed again.

The boot time is the creation time of the Windows **System process** (PID 4), read with a lightweight Windows API call that needs no special rights. If that call is unavailable, ShutTimer falls back to `Get-CimInstance Win32_OperatingSystem` (`LastBootUpTime`).

### 6.4 Lists and their four modes

| Mode | When the list runs |
|---|---|
| Manual only | Never automatically. Use the **Run now / Kill now** buttons. |
| When the timer starts | Once, when a timer starts and no timer was active before. |
| When ShutTimer starts | Once, each time ShutTimer is launched (including when it starts with Windows). Taskkill runs first, then Programs. Nothing to do with the timer. |
| Before shutdown | Once, N minutes before the shutdown time. Checked every second while the window is shown; while it is hidden, the check sleeps up to 30 s but wakes up exactly when an action is due. |

Defaults: Programs = *When the timer starts*, Taskkill = *Manual only*. If both lists fire at the same moment, Taskkill runs before Programs.

If ShutTimer is reopened after the "before shutdown" moment has already passed, the action is considered done and is not replayed.

### 6.5 Window options after starting a timer

In this order:

1. **Close after start** is ticked **and** no list needs the app (no list in *Before shutdown* mode with entries) -> ShutTimer closes. The shutdown stays scheduled in Windows.
2. Otherwise, **Minimize to tray** is ticked -> window hidden, tray notification shown.
3. Otherwise, **Minimize the window** is ticked -> minimized to the taskbar.
4. Otherwise the window stays as it is.

"Close after start" is deliberately **ignored** when a "before shutdown" action is pending, because those actions can only run while ShutTimer is open.

### 6.6 Closing the window yourself

- A timer is running and **tray is on** -> the window goes to the tray.
- A timer is running, **tray is off**, and a "before shutdown" action is pending -> a confirmation asks if you really want to quit (the shutdown stays, the pending action is lost).
- Otherwise it simply closes.

The tray menu has **Show window**, **Cancel timer** and **Quit**. Double-clicking the tray icon shows the window.

### 6.7 Memory usage

ShutTimer is a PowerShell program, so most of its memory is the PowerShell and .NET runtime itself (roughly 30 to 40 MB before any optimization). The script keeps its own footprint low:

- **One compile only.** All native helpers are compiled in a single `Add-Type` call (a compile costs memory).
- **No WMI at startup.** The boot time is read with a direct API call instead of loading the CIM/WMI libraries.
- **Lazy loading.** `Microsoft.VisualBasic` (used only for the small text boxes) is loaded the first time it is needed.
- **Sleeping timer.** While the window is hidden (tray) or minimized, nothing is redrawn and the timer wakes up at most every 30 s (earlier only if a "before shutdown" action is due).
- **Working set trimming.** The memory is released (garbage collection, then the working set is trimmed with `SetProcessWorkingSetSize`) a few seconds after startup, when the window goes to the tray or is minimized, after each tick while hidden, and when a settings window is closed.

Trimming reduces the number Task Manager shows in the *Memory* column (the working set). Windows brings back the few pages the program needs when it wakes up, so the figure grows a little again over time; it does not reduce the memory the runtime reserves (see "Private bytes" in Resource Monitor). Going far below this level would require rewriting ShutTimer in a compiled language (C#, Rust...) instead of PowerShell.

### 6.8 Update check and automatic update

**Updates window.** Opened with the **Updates** button in Settings (left of **Close**). It shows:

- the name and version, the author, the GitHub link and whether you run the script (`.ps1`) or the program (`.exe`);
- the full Windows path of the running script or exe, and a button to **open its folder** (File Explorer, with the file selected);
- the checkbox **Check for updates at startup** (off by default);
- **Check for updates**, **Manual update** (opens the GitHub release page) and **Close**.

**Check.** ShutTimer asks `https://api.github.com/repos/frbigblow/ShutTimer/releases/latest` and compares the release tag (`v1.3.1` or `1.3.1`) with its own version. This happens when you press **Check for updates**, or at startup if the checkbox is ticked. The request is asynchronous with a 10 second timeout.

**Result.** If a newer version exists, a window shows it and asks **Yes / No**: *Update automatically now?* (at startup, this is the only time a window appears; if you are up to date or offline, nothing is shown). With the button, "up to date" and error messages are also shown (a simple message with OK).

**Yes = automatic update:** downloads the right file for how you run ShutTimer, replaces itself and restarts.

  - Running the `.ps1`: it downloads the release asset named exactly `ShutTimer.ps1`.
  - Running the `.exe`: it downloads the release asset named exactly `ShutTimer.exe`. The running exe cannot overwrite itself, so a hidden PowerShell helper waits for ShutTimer to close, swaps the file, then starts the new one.
  - If the asset is not in the release, an error is shown and nothing changes.
  - If the release also contains `ShutTimer.ps1.sha256` / `ShutTimer.exe.sha256` (first word = SHA-256 hash), the download is verified against it.
  - The download is checked before anything is replaced (`.ps1`: must parse without syntax errors; `.exe`: must look like a Windows executable). The previous file is kept as `<name>.bak` (for example `ShutTimer.ps1.bak`).
  - The new file is first saved next to the current one as `<name>.new`, so the folder must be writable without administrator rights.
  - After the restart, a message confirms the new version. The "When ShutTimer starts" lists are **not** replayed after an update. A running timer is not lost (see 6.3).

**No = nothing happens.** To update by hand, use **Manual update** in the Updates window.

**For the maintainer.** Attach `ShutTimer.ps1` and `ShutTimer.exe` (these exact names) to every GitHub release, and name the tag after the version (`v1.3.1`). Keep `$Version` in the script equal to the tag.

### 6.9 First launch and installation

ShutTimer needs no installer, but the first time it runs from a given place it asks **where to keep itself and its data**. This window appears when no `ShutTimerData\config.json` exists next to the program (it never appears in PowerShell ISE, and never during an automatic update).

The window contains:

- **Install folder**: a text box and a **Browse** button. The default is the current folder; if the current folder is "risky" (see below), the default is `%USERPROFILE%\ShutTimer` instead.
- **Language**.
- Check boxes: **Start with Windows**, **Add to Start menu**, **Desktop shortcut**, **Minimize to the system tray**, and **Delete the old file after copying** (ticked by default).
- **Install in this folder** and **Stay in the current folder**.

**Install in this folder** copies the program into the chosen folder under the name `ShutTimer.ps1` or `ShutTimer.exe` (the copy is verified with a SHA-256 hash; an existing file with that name is kept as `.bak`), creates the `ShutTimerData` subfolder there, writes `config.json` and the icon copy, applies the check boxes with the **new** path, starts the new copy and closes the first one. **Stay in the current folder** does the same without copying.

**Risky folder warning.** A red warning and an "Are you sure?" question appear if the folder is: a drive root, your user profile, Desktop, Documents, Pictures, Videos, Music, Downloads, the public Desktop or Documents, the Windows folder, a temp folder, or any folder that already contains **5 or more other files**. The best choice is an empty folder dedicated to ShutTimer. `Program Files` and `ProgramData` are not considered risky, but they usually need administrator rights to write to, which ShutTimer does not ask for.

**Languages.** The language list is read from GitHub when the window opens. If you are offline, only English is offered. The window itself is always in English.

**Settings from an older version.** If a `%APPDATA%\ShutTimer\config.json` exists (versions before 1.3.0), its values are imported once into `ShutTimerData\config.json` the first time ShutTimer starts. The `%APPDATA%` folder is not deleted.

**Clean-up of the old copy.** If **Delete the old file and old settings** is ticked, ShutTimer writes `ShutTimerData\cleanup.json` listing what to delete. The **new** copy then deletes, a few seconds after it starts (it retries for about 30 seconds while the old copy is closing):

- the old program file, only if its SHA-256 still matches the copy that was installed, and only if it is a `.ps1` or `.exe`.

Then `cleanup.json` is deleted. Nothing else is ever deleted.

**Later launches and updates.** Once `ShutTimerData\config.json` exists, the window never appears again: ShutTimer simply starts. An automatic update (6.8) replaces the file in place and keeps the same folder.

## 7. Everything ShutTimer writes to your system

Since 1.3.0, **nothing is stored in `%APPDATA%`** (except the shortcuts below). Everything lives in the folder where you installed ShutTimer.

| Where | What | When | How to remove |
|---|---|---|---|
| `<install folder>\ShutTimerData\config.json` | Your settings, lists and the scheduled shutdown | Saved whenever something changes | Delete the `ShutTimerData` folder |
| `<install folder>\ShutTimerData\lang\*.json`, `themes\*.json` | Languages and themes downloaded from GitHub (or added by you). `lang\.base\` and `themes\.base\` keep the original copy so that updates can merge your edits | When you pick a language or theme, or press Refresh | Delete the `ShutTimerData` folder |
| `<install folder>\ShutTimerData\remote.json` | Cached list of the files available on GitHub, and the program version that last synchronized them | After a refresh | Delete the `ShutTimerData` folder |
| `<install folder>\ShutTimerData\ShutTimer.ico` | Copy of the app icon (used by the shortcuts) | When a shortcut is created | Delete the `ShutTimerData` folder |
| `<install folder>\ShutTimerData\cleanup.json` | The old program file to delete (6.9) | After a first-launch install, until the clean-up is done | Deleted automatically |
| `<install folder>\ShutTimer.ps1` / `.exe` (+ `.bak`, `.new`) | The program copied by the first-launch window, and temporary files of an update (6.8) | First launch, update | Delete the file |
| `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`, value `ShutTimer` | Autostart | "Start with Windows" ticked | Untick it, or see section 15 |
| `%APPDATA%\Microsoft\Windows\Start Menu\Programs\ShutTimer.lnk` | Start menu shortcut | "Add to Start menu" ticked | Untick it, or delete the file |
| `<Desktop>\ShutTimer.lnk` | Desktop shortcut | "Desktop shortcut" ticked | Untick it, or delete the file |

Nothing else: no service, no scheduled task, no `HKEY_LOCAL_MACHINE` key, no file in `Program Files` or `Windows` (unless you choose to install there), and no network access unless you enable the update check (section 14). The only other files are the temporary files that PowerShell's `Add-Type` creates in `%TEMP%` when it compiles ShutTimer's two small native helpers at startup (a standard PowerShell behavior, also true for the `.exe`).

`<Desktop>` is your real desktop folder as reported by Windows (it can be inside OneDrive).

## 8. Registry

ShutTimer touches **one registry value**, only under your own user (`HKEY_CURRENT_USER`), and only when you tick or untick **Start with Windows**.

| | |
|---|---|
| Key | `HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Run` |
| Value name | `ShutTimer` |
| Type | `REG_SZ` (string) |

**Data for the `.ps1`:**

```
"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File "C:\path\to\ShutTimer.ps1" -Relaunched
```

**Data for the `.exe`:**

```
"C:\path\to\ShutTimer.exe"
```

Behavior:

- Ticking the box writes the value. Unticking it deletes the value.
- At each startup, if the value exists, it is rewritten with the current path (so a moved file keeps working).
- Windows lists this entry in **Task Manager > Startup apps**. If you disable it there, Windows stores that choice itself (under `...\Explorer\StartupApproved\Run`); ShutTimer does not write that key.

**Check it yourself:**

```
reg query HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v ShutTimer
```

## 9. Shortcuts

Both shortcuts (Start menu, desktop) are created through the `WScript.Shell` COM object and are named `ShutTimer.lnk`.

| Property | Script (`.ps1`) | Executable (`.exe`) |
|---|---|---|
| Target | `...\WindowsPowerShell\v1.0\powershell.exe` | the `.exe` |
| Arguments | `-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File "<script>" -Relaunched` | none |
| Start in | folder of the script | folder of the `.exe` |
| Window | minimized | normal |
| Icon | your app icon (`<install folder>\ShutTimerData\ShutTimer.ico,0`) if you pasted one, otherwise the default | same; otherwise the icon of the `.exe` |
| Comment | localized description | same |

Existing shortcuts are rewritten at each startup (to follow a moved file and a changed icon). If the desktop still shows an old icon after you change it, untick and tick the shortcut again, or clear the Windows icon cache.

## 10. External programs called

| Command | Purpose |
|---|---|
| `shutdown.exe /s /t <seconds>` | Schedule the shutdown |
| `shutdown.exe /r /t <seconds>` | Schedule a restart |
| `shutdown.exe /h` | Hibernate (when the timer ends, run by ShutTimer) |
| `shutdown.exe /l` | Sign out (when the timer ends, run by ShutTimer) |
| `rundll32.exe user32.dll,LockWorkStation` | Lock the session (when the timer ends) |
| `Application.SetSuspendState` (.NET) | Sleep (when the timer ends) |
| `shutdown.exe /a` | Cancel a pending shutdown (also called before each new one) |
| `taskkill.exe /F /T /IM "<name>"` | One call per process in the Taskkill list. `/F` forces, `/T` also kills child processes |
| `cmd.exe /c "<command>"` | Entries of type "cmd command" |
| `Start-Process <file> [arguments]` | Entries of type "App or file" |
| `System.Net.Http.HttpClient` (.NET) | GitHub API request for the update check, download of the update, and download of languages and themes (`raw.githubusercontent.com`); only when enabled or requested (section 14) |
| `powershell.exe -EncodedCommand ...` | Hidden helper that swaps the `.exe` file after an automatic update of the compiled version |
| `Get-CimInstance Win32_OperatingSystem` | Fallback only, to read the last boot time if the lightweight method fails |

Native calls (Windows API), compiled once at startup in two small helper classes (the template's, and ShutTimer's for the boot time and the mouse wheel): `SetProcessDPIAware` (sharp display on scaled screens), `DwmSetWindowAttribute` (dark title bar), `ShowWindow` (show the window after a hidden relaunch), `SetProcessWorkingSetSize` (release memory, see 6.7), and `OpenProcess` / `GetProcessTimes` / `CloseHandle` (read the boot time), and a message filter that receives the mouse wheel over the time fields.

`shutdown.exe`, `taskkill.exe` and `cmd.exe` are launched by name and resolved by Windows from the system folders.

## 11. Configuration file

`<install folder>\ShutTimerData\config.json` (UTF-8, edited by the app; you can edit it by hand while ShutTimer is closed).

```json
{
  "Minutes": 80,
  "EndTicks": 0,
  "BootTicks": 0,
  "ProgMode": 1,
  "ProgMin": 1,
  "Action": "shutdown",
  "ActiveAction": "shutdown",
  "KillMode": 0,
  "KillMin": 1,
  "Presets": [40, 50, 80, 120, 240],
  "Lang": "en",
  "Theme": "dark",
  "AutoStart": false,
  "StartMenuShortcut": false,
  "DesktopShortcut": false,
  "MinToTray": true,
  "MinimizeWindow": false,
  "CloseAfterStart": false,
  "ClockHour": 23,
  "ClockMinute": 0,
  "CheckUpdates": false,
  "MaxHours": 8,
  "LangTried": "",
  "Programs": [
    { "Type": "prog", "Path": "C:\\Program Files\\VideoLAN\\VLC\\vlc.exe", "Args": "--fullscreen" },
    { "Type": "cmd", "Path": "echo hello", "Args": "" }
  ],
  "Kills": ["chrome.exe", "discord.exe"]
}
```

| Field | Meaning |
|---|---|
| `Minutes` | Last selected custom duration (5-minute steps) |
| `EndTicks` | Planned shutdown time, as .NET ticks of local time. `0` = nothing scheduled |
| `BootTicks` | Windows boot time (ticks) when the timer started, to detect a reboot |
| `Action` | Action selected in the main window: `shutdown`, `restart`, `sleep`, `hibernate`, `logoff` or `lock` |
| `ActiveAction` | Action of the timer currently running (same values) |
| `ProgMode` / `KillMode` | `0` manual only, `1` when the timer starts, `2` before shutdown, `3` when ShutTimer starts |
| `ProgMin` / `KillMin` | Minutes before the shutdown for mode `2` (1-600) |
| `Presets` | The 5 preset durations in minutes |
| `Lang` | Language code (`en`, `fr`, `de`, `zh-tw`..., see the list in section 13, or any file in `lang\`) |
| `Theme` | Theme name (`dark`, `light`, `shuttimer`, or any file in `themes\`) |
| `AutoStart` / `StartMenuShortcut` / `DesktopShortcut` | The three Windows integration check boxes of Settings |
| `LangTried` | Internal: program version for which a missing language was already looked for after an upgrade from 1.3.0 |
| `MinToTray` | Minimize to the tray after starting a timer (default `true`) |
| `MinimizeWindow` | Minimize to the taskbar after starting (used when `MinToTray` is `false`) |
| `ClockHour` / `ClockMinute` | Last time chosen in the "shut down at a time" selector (0-23 / 0-59) |
| `CheckUpdates` | `true` to check GitHub for a newer release at startup (default `false`) |
| `MaxHours` | Slider maximum in hours (1-24, default 8) |
| `CloseAfterStart` | Close the app after starting (ignored if a "before shutdown" action is pending) |
| `Programs[].Type` | `prog` (app or file) or `cmd` (command line) |
| `Programs[].Path` | File path, or the command line for `cmd` |
| `Programs[].Args` | Arguments (for `prog` only) |
| `Kills[]` | Process names for taskkill |

If the file is missing or unreadable, defaults are used. A value of the wrong type or outside its range is replaced by its default.

## 12. Icons

ShutTimer uses two icons:

| Icon | Used for |
|---|---|
| **App icon** | The window and taskbar, and the Start menu / desktop shortcuts |
| **Tray icon** | The notification area. If empty, the app icon is used |

The released script already contains the author's icons. If you empty them, Windows' generic application icon is used in the tray and shortcuts keep the PowerShell (or `.exe`) icon.

### 12.1 Adding your icons

1. Prepare `.ico` files (below).
2. Convert each to base64. In PowerShell:
   ```powershell
   [Convert]::ToBase64String([IO.File]::ReadAllBytes(".\app.ico")) | Set-Clipboard
   ```
3. Open `ShutTimer.ps1` in a text editor. At the top, paste the base64 between the `@'` and `'@` lines of `$AppIconBase64` and `$TrayIconBase64` (in the "ICONS - BASE64" zone, before the framework). Line breaks are fine, and a `data:image/...;base64,` prefix is accepted.
4. Save the file (UTF-8 with BOM) and relaunch. If you build the `.exe`, build it after pasting.

### 12.2 Recommended sizes

A single `.ico` can hold several sizes; Windows picks the best one.

| Icon | Sizes to include |
|---|---|
| App | 16, 24, 32, 48, 64, 128, 256 px |
| Tray | 16, 20, 24, 32, 40, 48 px |

Source images must be **square**. If your image is not square (for example 616 x 648), put it on a square transparent canvas first, otherwise it will be stretched. With ImageMagick:

```
magick app.png -define icon:auto-resize=256,128,64,48,32,24,16 app.ico
magick tray.png -define icon:auto-resize=48,40,32,24,20,16 tray.ico
```

### 12.3 If an icon does not load

At startup, a warning window tells you why: not valid base64, not an `.ico` (a PNG is detected by its first bytes `89 50 4E 47`), or the icon could not be loaded. The file must be a real `.ico`, not a renamed `.png`.

The shortcut icon is read from `ShutTimerData\ShutTimer.ico` (next to the program), which ShutTimer writes from the base64 icon at startup.

## 13. Languages and themes

Languages and themes are **JSON files**, not code. Only English and the Dark theme are built into the script; everything else lives in the `ShutTimerData\lang\` and `ShutTimerData\themes\` folders and is downloaded from the GitHub repository (branch `main`, folders `lang/` and `themes/`) the first time you pick it.

**Available languages (40).** English is built in; the other 39 are files in `lang/`.

| Language | Code | Language | Code | Language | Code | Language | Code |
|---|---|---|---|---|---|---|---|
| Arabic | `ar` | Bulgarian | `bg` | Catalan | `ca` | Chinese (Simplified) | `zh` |
| Chinese (Traditional) | `zh-tw` | Croatian | `hr` | Czech | `cs` | Danish | `da` |
| Dutch | `nl` | English | `en` | Estonian | `et` | Finnish | `fi` |
| French | `fr` | German | `de` | Greek | `el` | Hebrew | `he` |
| Hindi | `hi` | Hungarian | `hu` | Indonesian | `id` | Italian | `it` |
| Japanese | `ja` | Korean | `ko` | Latvian | `lv` | Lithuanian | `lt` |
| Malay | `ms` | Norwegian (Bokmal) | `nb` | Persian | `fa` | Polish | `pl` |
| Portuguese | `pt` | Romanian | `ro` | Russian | `ru` | Serbian | `sr` |
| Slovak | `sk` | Slovenian | `sl` | Spanish | `es` | Swedish | `sv` |
| Thai | `th` | Turkish | `tr` | Ukrainian | `uk` | Vietnamese | `vi` |

On the first launch, the language follows the Windows display language if it exists, otherwise English. Traditional Chinese is not detected automatically: pick it in the list.

**Available themes (3).** Dark (`dark`, built in), Light (`light`) and ShutTimer (`shuttimer`).

**Format.** A language file is a flat JSON object: `"_name"` is the name shown in the list, then one `"key": "text"` per interface text (same keys as the English block at the top of the script). Keep `{0}`, `{1}`... and `\n` as they are. A missing key falls back to English. A theme file has `"_name"`, colors (`Back`, `Panel`, `Control`, `ControlHover`, `Text`, `Muted`, `Accent`, `AccentText`, `Border`, `Warning`), `DarkTitleBar`, `FontName` and `FontSize`.

**Add or change a language or theme.**

1. Copy `lang/fr.json` (or `themes/light.json`), rename it with the new code (letters, digits, `-`, `_`) and edit it.
2. Locally: drop it in `ShutTimerData\lang\` (or `themes\`) and press the **Refresh** button in Settings.
3. For everyone: push it to the `lang/` or `themes/` folder of the repository's `main` branch. It then appears in the list (with a down arrow) after **Refresh** or at the next update.

**Updates and your edits.** When ShutTimer is updated, the downloaded files are refreshed key by key: texts you edited yourself are kept, new texts are added. The original copies are kept in `.base\` for that purpose.

Fonts: the interface uses Segoe UI by default; characters it does not contain (Japanese, Chinese, Korean, Thai, Hindi...) are displayed through Windows font fallback.

## 14. Security and privacy

- No telemetry. **Update check: off by default.** ShutTimer uses the network only in these cases: (a) if you tick *Check for updates at startup* (or press **Check for updates** in the Updates window), it makes one HTTPS request to the GitHub API (`https://api.github.com/repos/frbigblow/ShutTimer/releases/latest`), sending only a `User-Agent` header (`ShutTimer/<version>`). Nothing is downloaded unless you answer **Yes** to the automatic update question, which downloads `ShutTimer.ps1` or `ShutTimer.exe` from the release (only `https://github.com/` links are accepted) and replaces the current file (see 6.8). (b) the first-launch window and the **Refresh** button read the list of language and theme files of the repository (`api.github.com`, folders `lang` and `themes`); (c) picking a language or theme that is not on your PC, pressing **Refresh**, or starting a new program version downloads the JSON files you already use from `raw.githubusercontent.com`. Language and theme files are plain data (text and colors), never executed. Apart from that, there is no network access.
- Automatic update runs code downloaded from the GitHub repository. Its safety is that of the repository and the account that publishes the releases (use two-factor authentication). The optional `.sha256` check only detects a corrupted download, not a malicious release. If in doubt, answer No and use **Manual update**.
- No administrator rights requested; it only writes to its own install folder, to your shortcuts and to `HKEY_CURRENT_USER`.
- The first-launch clean-up (6.9) deletes only the file listed in `cleanup.json`: the old program (after checking its hash).
- `-ExecutionPolicy Bypass` is only used for the ShutTimer process started by its own autostart entry and shortcuts. The system execution policy is not modified.
- You choose what the Programs and Taskkill lists run. They are executed with your own rights.
- The `.ps1` is readable source; you can review it before running it. Compiled `.exe` files from ps2exe can trigger antivirus false positives (see 4.1).

## 15. Uninstall and clean-up

**The clean way:** open Settings and untick **Start with Windows**, **Add to Start menu** and **Desktop shortcut**, then close ShutTimer and delete its folder (the `.ps1` / `.exe` and `ShutTimerData`). Use **Open folder** in Settings to find it.

**Manual clean-up** (PowerShell):

```powershell
# Autostart
reg delete "HKCU\Software\Microsoft\Windows\CurrentVersion\Run" /v ShutTimer /f

# Shortcuts
Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\ShutTimer.lnk" -ErrorAction SilentlyContinue
Remove-Item "$([Environment]::GetFolderPath('Desktop'))\ShutTimer.lnk" -ErrorAction SilentlyContinue

# Program and data: delete the folder where ShutTimer is installed
# (for example C:\Users\you\ShutTimer or your own folder)
```

If you used a version before 1.3.0, you can also delete `%APPDATA%\ShutTimer` (ShutTimer never deletes it).

**Cancel a pending shutdown** at any time, even without ShutTimer: open a terminal and run `shutdown /a`.

## 16. Troubleshooting

| Problem | Cause / fix |
|---|---|
| Nothing happens when I right-click > Run with PowerShell | The file may be blocked: Properties > Unblock. |
| The window is not visible, only the tray icon | Double-click the tray icon. Make sure you use a recent version of the script (older ones could stay hidden after the hidden relaunch). |
| The window was minimized to the tray and I cannot find it | Check the hidden icons (`^`) next to the clock, or turn off "Minimize to the system tray". |
| An error window with a script error appears at startup | Copy the message; check that the file is saved as UTF-8 **with BOM** and contains no curly quotes if you edited it. |
| Warning about icons at startup | See 12.3. |
| My language is in English after upgrading from 1.3.0 | The language file could not be downloaded (offline). Pick it again in Settings when online. |
| A language or theme is missing in the list | Press the refresh button next to the theme in Settings (needs internet), or check that the file exists in the repository. |
| The first-launch window appears again | No `ShutTimerData\config.json` next to the program: you moved the program without its folder. Move the two together, or choose the folder again. |
| "Could not install in this folder" | The folder is not writable without administrator rights. Pick another folder (for example inside your user profile). |
| Desktop shortcut shows the PowerShell icon | No app icon pasted, or the Windows icon cache is stale: untick/tick the shortcut again. |
| `shutdown.exe returned code N` | Windows refused the request (for example a policy). Run `shutdown /s /t 600` in a terminal to see the real message. |
| Taskkill does nothing for an app | The process name is wrong (check it in Task Manager > Details), or the app is elevated and ShutTimer is not. |
| The countdown disappeared after a reboot | Expected: a reboot cancels a pending `shutdown /t`. ShutTimer detects it and clears the timer. |
| The `.exe` is flagged by SmartScreen/antivirus | Typical for ps2exe executables. Use the `.ps1`, or build the `.exe` yourself (4.2). |

## 17. Limitations

- The slider goes up to 24 hours at most (setting **Slider maximum**, 8 hours by default). Preset times use the same limit.
- No protection against launching ShutTimer twice: two copies would each show a tray icon (they share the same Windows shutdown timer and config file).
- The shutdown always uses Windows' forced mode (see 6.1). There is no option to let applications ask to save.
- Actions in *Before shutdown* mode need ShutTimer to stay open until that moment. The same applies to the Sleep, Hibernate, Sign out and Lock actions.
- Hibernate only works if hibernation is enabled in Windows (`powercfg /h on`).
- Standard Windows dialogs (file picker, text input boxes) stay light with the Dark and ShutTimer themes.
- Arabic, Hebrew and Persian texts are translated, but the window layout is not mirrored (it stays left to right).
- Display scaling (125 %, 150 %, 175 %...) is handled by the script itself using the Windows system scale. It follows the scale of the primary setup but is not "per-monitor": on a second screen with a different scale, Windows stretches the window.
- Designed for Windows 10 and 11 with Windows PowerShell 5.1. PowerShell 7 has not been tested.

## 18. How this project was made

In the interest of transparency:

- **Authorship.** The ideas, the feature list, the design choices and all the testing come from the author. The source code of `ShutTimer.ps1` was **written by an AI, Claude Sonnet 5.5 (Anthropic)**, in a chat conversation. This documentation and the README were written the same way.
- **Process.** The author described the tool he wanted (a mouse-only shutdown timer for his bedroom PC) and then asked for changes step by step: preset buttons, a custom time slider, program and taskkill lists, tray, dark theme, languages, shortcuts, icons, `.exe` support. After every change he ran the script on his own PC and reported errors and visual problems, and the AI corrected the code.
- **Testing.** The AI had no Windows or PowerShell available in its environment: it wrote the code **without being able to run it**. Every bug found (for example a hidden window after the relaunch, or typographic quotes breaking the Chinese strings) was found by the author running the script. The tool was tested on Windows 10; Windows 11 and PowerShell 7 have not been tested by the author.
- **Review.** The code has not been audited by a security professional. It is intentionally a single readable file with no dependency and no network access by default, so that anyone can check what it does. Section 7 to 10 list everything it writes and runs.
- **Translations.** All 39 translations (every language except English) were written by the AI. They are meant for short interface labels and have not been reviewed by native speakers, so some wording may sound unnatural. Corrections are welcome.
- **Template.** Since 1.3.1 the common parts of the program come from the author's own template (BigBlow_PoshTemplate), also written with AI help.
- **Assets.** The icons are the author's own work and are not part of the generated code (embedded as base64, see section 12).

If you find a bug or a mistake, please open an issue.
