# ShutTimer

A tiny sleep timer for Windows: pick a time with one mouse click, and your PC shuts down when it's over. Made for watching a movie in bed without getting up (or grabbing the keyboard).

![ShutTimer](docs/img/ShutTimerPreview.png)

- **One click** on a preset time (40 min, 50 min, 1h20, 2h, 4h) starts the timer
- **Custom time** with a slider, 100 % mouse-driven
- **Programs and commands** can be launched automatically with the timer (open your movie player, for example)
- **Taskkill list** to close apps automatically
- Minimizes to the tray, dark theme, 9 languages
- Everything is saved: your times, your lists, your settings

## Quick start

### Option 1 - the PowerShell script (`ShutTimer.ps1`)

1. Download `ShutTimer.ps1` and put it somewhere permanent (for example `Documents\ShutTimer`).
2. Right-click it, then **Run with PowerShell**.

> If Windows refuses to run it: right-click the file, **Properties**, tick **Unblock**, **OK**, and try again.

### Option 2 - the program (`ShutTimer.exe`)

1. Download `ShutTimer.exe` and put it somewhere permanent.
2. Double-click it.

> If SmartScreen shows a warning: **More info**, then **Run anyway**.

That's it. No installation, no administrator rights.

## How to use it

1. (Optional) In **Settings**, choose what happens at the end: shut down (default), restart, sleep, hibernate, sign out or lock.
2. Click a time button, or move the slider and click **Start**.
3. The window goes to the tray (next to the clock). Double-click the tray icon to bring it back.
4. Changed your mind? Click **Cancel timer**.

Open **Settings** to change the language, edit the preset times, manage your programs and Taskkill lists, add shortcuts, or start ShutTimer with Windows.

## Good to know

- **Unsaved work is lost.** When the timer ends, Windows closes everything without asking (this is how `shutdown /t` works).
- Shut down and restart are scheduled by Windows itself, so they still happen if you close ShutTimer. Sleep, hibernate, sign out and lock are done by ShutTimer: **keep it open** (the tray is fine).
- Windows 10 and 11, Windows PowerShell 5.1 (already included).
- Optional update check (off by default): tick it in Settings, or press **Check**, to be told when a new release is published on GitHub. You can then update automatically (it downloads the matching `.ps1` or `.exe` and restarts) or open the GitHub page. It is the only thing that uses the internet.

## How it was made

ShutTimer was designed, directed and tested by its author, but **the code was written by an AI**: [Claude Sonnet 5.5](https://www.anthropic.com/claude) (Anthropic). The author described what he wanted, the AI wrote the PowerShell script, and the author ran each version on his own PC and reported the bugs until it worked. This README and the documentation were also written by the AI.

Please keep in mind:

- The AI could not run Windows itself, so all testing was done by the author on his own machine (Windows 10).
- The code has not been through a professional security review. It is a single readable `.ps1` file: you are encouraged to read it before running it.
- All translations were written by the AI and have not been reviewed by native speakers. Corrections are welcome.
- The icons are the author's own artwork.

## Documentation

Everything else (registry entries, files created, config format, icons, troubleshooting, uninstall) is in **[docs/DOCUMENTATION.md](docs/DOCUMENTATION.md)**.
