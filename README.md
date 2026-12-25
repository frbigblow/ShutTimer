<p align="center">
  <img src="docs/img/ShutTimerBanner.png" alt="ShutTimer - Sleep timer for Windows 10 / 11" width="100%">
</p>

A tiny sleep timer for Windows: pick a time with one mouse click, and your PC shuts down when it's over. Made for watching a movie in bed without getting up (or grabbing the keyboard).

- **One click** on a preset time (40 min, 50 min, 1h20, 2h, 4h) starts the timer
- **Custom time**: type it, use the mouse wheel, the slider or the +/- 5 min buttons
- **At a clock time**: "shut down at 23:30"
- **Shut down, restart, sleep, hibernate, sign out or lock**
- **Programs and commands** can be launched with the timer (open your movie player, for example)
- **Taskkill list** to close apps automatically
- **40 languages** and **3 themes** (Dark, Light, ShutTimer)
- Tray icon, optional update check
- Everything is saved: your times, your lists, your settings

## Get started

**1. Download** the latest release: [**ShutTimer.exe** or **ShutTimer.ps1**](https://github.com/frbigblow/ShutTimer/releases/latest)

| | `ShutTimer.exe` | `ShutTimer.ps1` |
|---|---|---|
| Run it | Double-click | Right-click, **Run with PowerShell** |
| If Windows warns | SmartScreen: **More info**, then **Run anyway** | Right-click, **Properties**, tick **Unblock**, **OK** |

**2. Put it in an empty folder** first (for example `C:\Users\you\ShutTimer`).

**3. First launch:** a window asks where to install. Check the folder, pick your language (needs internet for languages other than English), tick what you want (start with Windows, shortcuts, tray), and click **Install in this folder**. ShutTimer copies itself there and keeps its settings in a `ShutTimerData` subfolder. No administrator rights, no installer.

**4. Use it:** click a time button, or set a time and click **Start**. The window goes to the tray (next to the clock): double-click the icon to bring it back. Changed your mind? **Cancel timer**.

That's all. The next launches go straight to the timer.

## Good to know

- **Unsaved work is lost.** When the timer ends, Windows closes everything without asking.
- Shut down and restart are scheduled by Windows itself, so they still happen if you close ShutTimer. Sleep, hibernate, sign out and lock need ShutTimer to **stay open** (the tray is fine).
- Windows 10 and 11. The `.ps1` uses Windows PowerShell 5.1 (already included).
- Languages and themes are small JSON files downloaded from this repository (`lang/`, `themes/`) when you pick them. You can add your own.
- Updates: **Settings, Updates** can check GitHub for a new release (off by default) and update itself in one click. It and the language/theme downloads are the only things that use the internet.
- To uninstall, untick the options in Settings and delete the folder.

## How it was made

ShutTimer was designed, directed and tested by its author, but **the code was written by an AI**: [Claude Sonnet 5.5](https://www.anthropic.com/claude) (Anthropic). The author described what he wanted, the AI wrote the PowerShell script, and the author ran each version on his own PC and reported the bugs until it worked. This README and the documentation were also written by the AI.

Please keep in mind:

- The AI could not run Windows itself, so all testing was done by the author on his own machine (Windows 10).
- The code has not been through a professional security review. It is a single readable `.ps1` file: you are encouraged to read it before running it.
- All translations were written by the AI and have not been reviewed by native speakers. Corrections are welcome.
- The icons are the author's own artwork.
- Since 1.3.1 it is built on the author's own script template, [BigBlow_PoshTemplate](https://github.com/frbigblow/BigBlow_PoshTemplate).

## Documentation

Everything else (step-by-step installation, every setting, files and registry entries, config format, icons, languages, troubleshooting, uninstall) is in **[docs/DOCUMENTATION.md](docs/DOCUMENTATION.md)**.
