# ShutTimer 1.3.1

Changes since 1.3.0.

## Changed
- ShutTimer is now built on the **BigBlow_PoshTemplate** framework (first-launch installer, shortcuts, autostart, tray, settings, updates, DPI, memory trimming), so it behaves like the author's other scripts.
- **Languages are now JSON files** (`lang/*.json`). Only English is built in; the other 8 languages are downloaded from the GitHub repository when selected, and kept up to date key by key (your own edits are preserved).
- **Themes are now JSON files** (`themes/*.json`). Dark is built in.
- Update check, download and installation now use `HttpClient`; the release asset names are unchanged (`ShutTimer.ps1`, `ShutTimer.exe`).
- Settings window: new layout with a **Theme** selector and a **Refresh** button for languages and themes.
- Settings from versions before 1.3.0 (`%APPDATA%\ShutTimer`) are imported once; the old folder is no longer deleted by the first-launch clean-up.
- The embedded icons are now the defaults in the script (`$AppIconBase64`, `$TrayIconBase64`).

## Added
- **Light theme** (`themes/light.json`).
- Support for adding your own languages and themes by dropping a JSON file in `ShutTimerData\lang\` or `ShutTimerData\themes\`.

## Upgrade notes
- Your settings, lists and times are kept. Your language is downloaded once at the first start (English if offline; pick it again in Settings).
- Rebuild the exe with: `Invoke-ps2exe .\ShutTimer.ps1 .\ShutTimer.exe -noConsole -STA -iconFile .\ShutTimer.ico -title ShutTimer -product ShutTimer -company BigBlow_ -version 1.3.1.0 -copyright "frbigblow"`
