<#
  ShutTimer.ps1 - PC shutdown timer (WinForms window, fully mouse-driven)

  Version : 1.2.0
  Author  : frbigblow
  GitHub  : https://github.com/frbigblow/ShutTimer
  Note    : a .ps1 file has no "Details" tab metadata in Windows (only compiled .exe files do),
            so this information lives here. For the .exe, pass -version / -company / ... to ps2exe.

  - Click a preset time = starts the shutdown timer (and runs your programs/commands list)
  - Slider + -5 / +5 min buttons for a custom time, then "Start"
  - The shutdown is scheduled with shutdown.exe: it stays active even if ShutTimer is closed
  - Programs/cmd and Taskkill lists can each be: manual only, run when the timer starts,
    or run X minutes before the shutdown (the app must still be running for that one)
  - Everything is saved in %APPDATA%\ShutTimer\config.json

  ICONS: paste the base64 text of your .ico files in the two zones just below.
#>
param([Alias('Relance')][switch]$Relaunched, [switch]$Updated)

# --- Relaunch hidden (no console window), except inside ISE ---
# Running as a compiled .exe (ps2exe) or as a .ps1 script?
$ProcPath = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$IsExe    = ($ProcPath -notmatch '(?i)\\(powershell|pwsh|powershell_ise)\.exe$')
$SelfPath = if ($IsExe) { $ProcPath } else { $PSCommandPath }   # the file to launch again later

if (-not $Relaunched -and -not $IsExe -and $Host.Name -notmatch 'ISE' -and $PSCommandPath) {
    Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA', '-File', "`"$PSCommandPath`"", '-Relaunched')
    exit
}

# ======================================================================
#  ICONS - PASTE YOUR BASE64 HERE
#  Paste the base64 text of each .ico file between the @' and '@ lines
#  (line breaks are fine). Leave a zone empty to use the default icon.
#   - App icon : shortcuts (desktop / Start menu), window and taskbar
#   - Tray icon: notification area
# ======================================================================
$IconAppBase64 = @'

'@

$IconTrayBase64 = @'

'@
# ======================================================================

Add-Type -AssemblyName System.Windows.Forms, System.Drawing

# ONE single small compile for every native helper (each Add-Type compile costs memory, so only one is done)
if (-not ('ShutNative' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Windows.Forms;

public static class ShutNative {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
    [DllImport("kernel32.dll")] static extern bool SetProcessWorkingSetSize(IntPtr h, IntPtr min, IntPtr max);
    [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
    [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr h, out long c, out long e, out long k, out long u);
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);

    // Frees what can be freed: garbage collection + trims the working set (what Task Manager shows as memory)
    public static void TrimMemory() {
        GC.Collect(); GC.WaitForPendingFinalizers(); GC.Collect();
        using (Process p = Process.GetCurrentProcess()) {
            SetProcessWorkingSetSize(p.Handle, (IntPtr)(-1), (IntPtr)(-1));
        }
    }

    // Boot time = creation time of the System process (PID 4), in local ticks. 0 if unavailable.
    public static long BootTicks() {
        IntPtr h = OpenProcess(0x1000, false, 4);   // PROCESS_QUERY_LIMITED_INFORMATION
        if (h == IntPtr.Zero) return 0;
        try {
            long c, e, k, u;
            if (GetProcessTimes(h, out c, out e, out k, out u)) return DateTime.FromFileTime(c).Ticks;
            return 0;
        } finally { CloseHandle(h); }
    }
}

// Dark colors for the tray context menu
public class DarkColors : ProfessionalColorTable {
    public override Color MenuItemSelected { get { return Color.FromArgb(70, 70, 70); } }
    public override Color MenuItemBorder { get { return Color.FromArgb(90, 90, 90); } }
    public override Color MenuBorder { get { return Color.FromArgb(90, 90, 90); } }
    public override Color ToolStripDropDownBackground { get { return Color.FromArgb(45, 45, 48); } }
}
'@
}
[void][ShutNative]::SetProcessDPIAware()
[System.Windows.Forms.Application]::EnableVisualStyles()

# Display scaling (100 % = 96 dpi, 125 % = 120, 150 % = 144, 175 % = 168...).
# All layout values in this script are written for 96 dpi and multiplied by $script:Scale with S().
# Fonts are in points, so Windows already scales them by itself.
$g0 = [System.Drawing.Graphics]::FromHwnd([IntPtr]::Zero)
$script:Scale = [math]::Max(1.0, $g0.DpiX / 96.0)
$g0.Dispose()
function S($n) { return [int][math]::Round([double]$n * $script:Scale) }
trap { [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message + "`n`n" + $_.InvocationInfo.PositionMessage, 'ShutTimer error'); break }

# ============================== Settings ==============================
$AppName    = 'ShutTimer'
$Version    = '1.2.0'
$RepoUrl    = 'https://github.com/frbigblow/ShutTimer'
$ApiUrl     = 'https://api.github.com/repos/frbigblow/ShutTimer/releases/latest'
$ConfigDir  = Join-Path $env:APPDATA 'ShutTimer'
$ConfigFile = Join-Path $ConfigDir 'config.json'
$IconFile   = Join-Path $ConfigDir 'ShutTimer.ico'   # copy of the app icon, used by the shortcuts
$MaxMinutes = 480                                     # slider maximum (8 h), in 5 min steps

# Shortcut and autostart locations
$StartMenuLnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\ShutTimer.lnk'
$DesktopLnk   = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ShutTimer.lnk'
$RunKey       = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

# List modes: 0 = manual only, 1 = when the timer starts, 2 = X min before the shutdown

# ============================== Translations ==============================
$Languages = [ordered]@{ fr = 'Français'; en = 'English'; es = 'Español'; de = 'Deutsch'; it = 'Italiano'; pt = 'Português'; ru = 'Русский'; ja = '日本語'; zh = '中文' }
$Strings = @{
    fr = @{
        set_upd = "Vérifier les MAJ au lancement"; set_updbtn = "Vérifier"
        upd_title = "Mise à jour"; upd_new = "Une nouvelle version est disponible : {0}`n(version installée : {1})"; upd_none = "ShutTimer est à jour (version {0})."; upd_err = "Impossible de vérifier les mises à jour.`n`nVérifie ta connexion internet."
        upd_auto = "Mise à jour automatique"; upd_manual = "Mise à jour manuelle (ouvrir GitHub)"; upd_dl = "Téléchargement en cours…"; upd_fail = "Échec de la mise à jour :`n{0}"
        upd_nofile = "Le fichier {0} est introuvable dans la release."; upd_badfile = "Le fichier téléchargé est invalide."; upd_hash = "La vérification de l'empreinte (SHA-256) a échoué."; upd_nopath = "La mise à jour automatique nécessite que ShutTimer soit lancé depuis un fichier enregistré."; upd_done = "ShutTimer a été mis à jour en version {0}."
        set_action = 'Action à la fin'
        head_in = 'dans…'
        act_shutdown = 'Éteindre'; act_restart = 'Redémarrer'; act_sleep = 'Mettre en veille'; act_hibernate = 'Hiberner'; act_logoff = 'Se déconnecter'; act_lock = 'Verrouiller'
        quit_q2 = "Cette action (veille, hibernation, déconnexion, verrouillage) est effectuée par ShutTimer : si tu quittes, elle ne sera pas exécutée.`n`nQuitter ?"; opt_launch = "Au lancement de ShutTimer"
        settings = '⚙ Paramètres'; custom = 'Temps perso'; start = '▶  Démarrer'; cancel = "✖  Annuler le minuteur"
        st_active = '{0} à {1:HH:mm}   -   reste {2}:{3:00}:{4:00}'; st_now = 'Action en cours…'; st_none = 'Aucun minuteur en cours'
        tray_active = '{0} à {1:HH:mm} (reste {2}:{3:00})'; balloon = '{0} à {1:HH:mm}'
        m_show = 'Afficher la fenêtre'; m_cancel = "Annuler le minuteur"; m_quit = 'Quitter'
        quit_q = "L'arrêt reste programmé, mais les actions « avant l'arrêt » ne seront plus déclenchées.`n`nQuitter ?"
        err_shutdown = 'shutdown.exe a renvoyé le code {0}.'
        err_launch = "Impossible de lancer :`n{0}`n`n{1}"
        need_file = "Enregistre d'abord le script dans un fichier .ps1 puis lance-le depuis ce fichier."
        err_auto = "Impossible de modifier le lancement automatique :`n{0}"
        lnk_desc = 'Éteindre le PC après un temps défini'
        set_title = 'Paramètres'; lang = 'Langue'; set_prog = 'Programmes / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Modifier les temps prédéfinis…'; set_auto = 'Lancer au démarrage de Windows'; set_menu = 'Ajouter au menu Démarrer'
        close = 'Fermer'; delete = 'Supprimer'; add = 'Ajouter'
        pre_title = 'Modifier les temps prédéfinis'; pre_btn = 'Bouton {0}'; save = 'Enregistrer'; default = 'Par défaut'; cancel_btn = 'Annuler'
        pg_title = 'Programmes / commandes'; pg_addprog = '＋ Logiciel ou fichier…'; pg_addcmd = '＋ Commande cmd…'; pg_run = '▶ Lancer maintenant'
        pg_pick = 'Choisir un logiciel ou un fichier à ouvrir'; pg_filter = 'Tous les fichiers (*.*)|*.*'
        pg_args = "Arguments (facultatif) pour :`n{0}"; args_t = 'Arguments'; pg_cmdq = 'Commande à exécuter dans cmd :'; pg_cmdt = 'Commande cmd'
        tag_app = '[logiciel]'
        opt_manual = 'Manuel seulement'; opt_start = 'Au démarrage du minuteur'; opt_before = "Avant l'arrêt"; opt_min = "min avant l'arrêt"
        kl_title = 'Processus à fermer (taskkill)'; kl_now = '▶ Tuer maintenant'; kl_confirm = "Fermer de force ces processus ?`n`n"
        set_desktop = 'Raccourci sur le bureau'
        set_tray = 'Réduire dans la zone de notification (tray)'
        set_minimize = 'Réduire la fenêtre (barre des tâches)'
        set_close = 'Fermer ShutTimer après le démarrage du timer'
        tip_close = "Le minuteur reste actif pour Éteindre/Redémarrer. Ignoré pour Veille, Hibernation, Déconnexion, Verrouillage, ou si une liste est réglée sur « Avant l'arrêt » (l'application doit rester ouverte)."
        err_shortcut = "Impossible de modifier le raccourci :`n{0}"
    }
    en = @{
        set_upd = "Check for updates at startup"; set_updbtn = "Check now"
        upd_title = "Update"; upd_new = "A new version is available: {0}`n(installed version: {1})"; upd_none = "ShutTimer is up to date (version {0})."; upd_err = "Could not check for updates.`n`nCheck your internet connection."
        upd_auto = "Automatic update"; upd_manual = "Manual update (open GitHub)"; upd_dl = "Downloading…"; upd_fail = "Update failed:`n{0}"
        upd_nofile = "The file {0} was not found in the release."; upd_badfile = "The downloaded file is invalid."; upd_hash = "Checksum (SHA-256) verification failed."; upd_nopath = "Automatic update needs ShutTimer to run from a saved file."; upd_done = "ShutTimer was updated to version {0}."
        set_action = 'Action at the end'
        head_in = 'in…'
        act_shutdown = 'Shut down'; act_restart = 'Restart'; act_sleep = 'Sleep'; act_hibernate = 'Hibernate'; act_logoff = 'Sign out'; act_lock = 'Lock'
        quit_q2 = "This action (sleep, hibernate, sign out, lock) is performed by ShutTimer: if you quit, it will not run.`n`nQuit?"; opt_launch = 'When ShutTimer starts'
        settings = '⚙ Settings'; custom = 'Custom time'; start = '▶  Start'; cancel = '✖  Cancel timer'
        st_active = '{0} at {1:HH:mm}   -   {2}:{3:00}:{4:00} left'; st_now = 'In progress…'; st_none = 'No timer running'
        tray_active = '{0} at {1:HH:mm} ({2}:{3:00} left)'; balloon = '{0} at {1:HH:mm}'
        m_show = 'Show window'; m_cancel = 'Cancel timer'; m_quit = 'Quit'
        quit_q = "The shutdown stays scheduled, but the 'before shutdown' actions will no longer run.`n`nQuit?"
        err_shutdown = 'shutdown.exe returned code {0}.'
        err_launch = "Unable to launch:`n{0}`n`n{1}"
        need_file = 'Save the script as a .ps1 file first, then run it from that file.'
        err_auto = "Unable to change autostart:`n{0}"
        lnk_desc = 'Shut down the PC after a set time'
        set_title = 'Settings'; lang = 'Language'; set_prog = 'Programs / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Edit preset times…'; set_auto = 'Start with Windows'; set_menu = 'Add to Start menu'
        close = 'Close'; delete = 'Delete'; add = 'Add'
        pre_title = 'Edit preset times'; pre_btn = 'Button {0}'; save = 'Save'; default = 'Default'; cancel_btn = 'Cancel'
        pg_title = 'Programs / commands'; pg_addprog = '＋ App or file…'; pg_addcmd = '＋ cmd command…'; pg_run = '▶ Run now'
        pg_pick = 'Choose an app or file to open'; pg_filter = 'All files (*.*)|*.*'
        pg_args = "Arguments (optional) for:`n{0}"; args_t = 'Arguments'; pg_cmdq = 'Command to run in cmd:'; pg_cmdt = 'cmd command'
        tag_app = '[app]'
        opt_manual = 'Manual only'; opt_start = 'When the timer starts'; opt_before = 'Before shutdown'; opt_min = 'min before shutdown'
        kl_title = 'Processes to close (taskkill)'; kl_now = '▶ Kill now'; kl_confirm = "Force-close these processes?`n`n"
        set_desktop = 'Desktop shortcut'
        set_tray = 'Minimize to the system tray'
        set_minimize = 'Minimize the window (taskbar)'
        set_close = 'Close ShutTimer after the timer starts'
        tip_close = "The timer stays active for Shut down/Restart. Ignored for Sleep, Hibernate, Sign out, Lock, or if a list is set to 'Before shutdown' (the app must stay open)."
        err_shortcut = "Unable to change the shortcut:`n{0}"
    }
    es = @{
        set_upd = "Buscar actualizaciones al iniciar"; set_updbtn = "Buscar"
        upd_title = "Actualización"; upd_new = "Hay una versión nueva: {0}`n(versión instalada: {1})"; upd_none = "ShutTimer está actualizado (versión {0})."; upd_err = "No se pudo buscar actualizaciones.`n`nComprueba tu conexión a internet."
        upd_auto = "Actualización automática"; upd_manual = "Actualización manual (abrir GitHub)"; upd_dl = "Descargando…"; upd_fail = "Error en la actualización:`n{0}"
        upd_nofile = "No se encontró el archivo {0} en la release."; upd_badfile = "El archivo descargado no es válido."; upd_hash = "Falló la verificación de la suma (SHA-256)."; upd_nopath = "La actualización automática requiere que ShutTimer se ejecute desde un archivo guardado."; upd_done = "ShutTimer se actualizó a la versión {0}."
        set_action = 'Acción al final'
        head_in = 'en…'
        act_shutdown = 'Apagar'; act_restart = 'Reiniciar'; act_sleep = 'Suspender'; act_hibernate = 'Hibernar'; act_logoff = 'Cerrar sesión'; act_lock = 'Bloquear'
        quit_q2 = "Esta acción (suspender, hibernar, cerrar sesión, bloquear) la realiza ShutTimer: si sales, no se ejecutará.`n`n¿Salir?"; opt_launch = 'Al iniciar ShutTimer'
        settings = '⚙ Ajustes'; custom = 'Tiempo personalizado'; start = '▶  Iniciar'; cancel = '✖  Cancelar el temporizador'
        st_active = '{0} a las {1:HH:mm}   -   quedan {2}:{3:00}:{4:00}'; st_now = 'En curso…'; st_none = 'Ningún temporizador activo'
        tray_active = '{0} a las {1:HH:mm} (quedan {2}:{3:00})'; balloon = '{0} a las {1:HH:mm}'
        m_show = 'Mostrar ventana'; m_cancel = 'Cancelar el temporizador'; m_quit = 'Salir'
        quit_q = "El apagado sigue programado, pero las acciones 'antes del apagado' ya no se ejecutarán.`n`n¿Salir?"
        err_shutdown = 'shutdown.exe devolvió el código {0}.'
        err_launch = "No se pudo iniciar:`n{0}`n`n{1}"
        need_file = 'Guarda primero el script como archivo .ps1 y ejecútalo desde ese archivo.'
        err_auto = "No se pudo cambiar el inicio automático:`n{0}"
        lnk_desc = 'Apagar el PC tras un tiempo definido'
        set_title = 'Ajustes'; lang = 'Idioma'; set_prog = 'Programas / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Modificar los tiempos predefinidos…'; set_auto = 'Iniciar con Windows'; set_menu = 'Añadir al menú Inicio'
        close = 'Cerrar'; delete = 'Eliminar'; add = 'Añadir'
        pre_title = 'Modificar los tiempos predefinidos'; pre_btn = 'Botón {0}'; save = 'Guardar'; default = 'Predeterminado'; cancel_btn = 'Cancelar'
        pg_title = 'Programas / comandos'; pg_addprog = '＋ Programa o archivo…'; pg_addcmd = '＋ Comando cmd…'; pg_run = '▶ Ejecutar ahora'
        pg_pick = 'Elegir un programa o archivo para abrir'; pg_filter = 'Todos los archivos (*.*)|*.*'
        pg_args = "Argumentos (opcional) para:`n{0}"; args_t = 'Argumentos'; pg_cmdq = 'Comando a ejecutar en cmd:'; pg_cmdt = 'Comando cmd'
        tag_app = '[programa]'
        opt_manual = 'Solo manual'; opt_start = 'Al iniciar el temporizador'; opt_before = 'Antes del apagado'; opt_min = 'min antes del apagado'
        kl_title = 'Procesos a cerrar (taskkill)'; kl_now = '▶ Cerrar ahora'; kl_confirm = "¿Forzar el cierre de estos procesos?`n`n"
        set_desktop = 'Acceso directo en el escritorio'
        set_tray = 'Minimizar a la bandeja del sistema'
        set_minimize = 'Minimizar la ventana (barra de tareas)'
        set_close = 'Cerrar ShutTimer al iniciar el temporizador'
        tip_close = "El temporizador sigue activo para Apagar/Reiniciar. Se ignora con Suspender, Hibernar, Cerrar sesión, Bloquear, o si una lista está en 'Antes del apagado' (la aplicación debe seguir abierta)."
        err_shortcut = "No se pudo cambiar el acceso directo:`n{0}"
    }
    de = @{
        set_upd = "Beim Start nach Updates suchen"; set_updbtn = "Prüfen"
        upd_title = "Update"; upd_new = "Eine neue Version ist verfügbar: {0}`n(installierte Version: {1})"; upd_none = "ShutTimer ist aktuell (Version {0})."; upd_err = "Die Suche nach Updates ist fehlgeschlagen.`n`nPrüfe deine Internetverbindung."
        upd_auto = "Automatisch aktualisieren"; upd_manual = "Manuell aktualisieren (GitHub öffnen)"; upd_dl = "Wird heruntergeladen…"; upd_fail = "Update fehlgeschlagen:`n{0}"
        upd_nofile = "Die Datei {0} wurde im Release nicht gefunden."; upd_badfile = "Die heruntergeladene Datei ist ungültig."; upd_hash = "Die Prüfsumme (SHA-256) stimmt nicht überein."; upd_nopath = "Für das automatische Update muss ShutTimer aus einer gespeicherten Datei gestartet werden."; upd_done = "ShutTimer wurde auf Version {0} aktualisiert."
        set_action = 'Aktion am Ende'
        head_in = 'in…'
        act_shutdown = 'Herunterfahren'; act_restart = 'Neu starten'; act_sleep = 'Energiesparmodus'; act_hibernate = 'Ruhezustand'; act_logoff = 'Abmelden'; act_lock = 'Sperren'
        quit_q2 = "Diese Aktion (Energiesparmodus, Ruhezustand, Abmelden, Sperren) wird von ShutTimer ausgeführt: Beim Beenden wird sie nicht ausgeführt.`n`nBeenden?"; opt_launch = 'Beim Start von ShutTimer'
        settings = '⚙ Einstellungen'; custom = 'Eigene Zeit'; start = '▶  Start'; cancel = '✖  Timer abbrechen'
        st_active = '{0} um {1:HH:mm}   -   noch {2}:{3:00}:{4:00}'; st_now = 'Wird ausgeführt…'; st_none = 'Kein Timer aktiv'
        tray_active = '{0} um {1:HH:mm} (noch {2}:{3:00})'; balloon = '{0} um {1:HH:mm}'
        m_show = 'Fenster anzeigen'; m_cancel = 'Timer abbrechen'; m_quit = 'Beenden'
        quit_q = "Das Herunterfahren bleibt geplant, aber die Aktionen 'vor dem Herunterfahren' werden nicht mehr ausgeführt.`n`nBeenden?"
        err_shutdown = 'shutdown.exe hat den Code {0} zurückgegeben.'
        err_launch = "Start nicht möglich:`n{0}`n`n{1}"
        need_file = 'Speichere das Skript zuerst als .ps1-Datei und starte es dann aus dieser Datei.'
        err_auto = "Autostart konnte nicht geändert werden:`n{0}"
        lnk_desc = 'PC nach einer festgelegten Zeit herunterfahren'
        set_title = 'Einstellungen'; lang = 'Sprache'; set_prog = 'Programme / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Voreingestellte Zeiten ändern…'; set_auto = 'Mit Windows starten'; set_menu = 'Zum Startmenü hinzufügen'
        close = 'Schließen'; delete = 'Löschen'; add = 'Hinzufügen'
        pre_title = 'Voreingestellte Zeiten ändern'; pre_btn = 'Schaltfläche {0}'; save = 'Speichern'; default = 'Standard'; cancel_btn = 'Abbrechen'
        pg_title = 'Programme / Befehle'; pg_addprog = '＋ Programm oder Datei…'; pg_addcmd = '＋ cmd-Befehl…'; pg_run = '▶ Jetzt ausführen'
        pg_pick = 'Programm oder Datei zum Öffnen wählen'; pg_filter = 'Alle Dateien (*.*)|*.*'
        pg_args = "Argumente (optional) für:`n{0}"; args_t = 'Argumente'; pg_cmdq = 'Befehl, der in cmd ausgeführt wird:'; pg_cmdt = 'cmd-Befehl'
        tag_app = '[Programm]'
        opt_manual = 'Nur manuell'; opt_start = 'Beim Start des Timers'; opt_before = 'Vor dem Herunterfahren'; opt_min = 'Min. vor dem Herunterfahren'
        kl_title = 'Zu beendende Prozesse (taskkill)'; kl_now = '▶ Jetzt beenden'; kl_confirm = "Diese Prozesse zwangsweise beenden?`n`n"
        set_desktop = 'Verknüpfung auf dem Desktop'
        set_tray = 'In den Infobereich minimieren'
        set_minimize = 'Fenster minimieren (Taskleiste)'
        set_close = 'ShutTimer nach dem Start des Timers schließen'
        tip_close = "Der Timer bleibt für Herunterfahren/Neu starten aktiv. Wird ignoriert bei Energiesparmodus, Ruhezustand, Abmelden, Sperren oder wenn eine Liste auf 'Vor dem Herunterfahren' steht (die App muss geöffnet bleiben)."
        err_shortcut = "Die Verknüpfung konnte nicht geändert werden:`n{0}"
    }
    it = @{
        set_upd = "Cerca aggiornamenti all'avvio"; set_updbtn = "Verifica"
        upd_title = "Aggiornamento"; upd_new = "È disponibile una nuova versione: {0}`n(versione installata: {1})"; upd_none = "ShutTimer è aggiornato (versione {0})."; upd_err = "Impossibile cercare aggiornamenti.`n`nControlla la connessione a internet."
        upd_auto = "Aggiornamento automatico"; upd_manual = "Aggiornamento manuale (apri GitHub)"; upd_dl = "Download in corso…"; upd_fail = "Aggiornamento non riuscito:`n{0}"
        upd_nofile = "Il file {0} non è stato trovato nella release."; upd_badfile = "Il file scaricato non è valido."; upd_hash = "Verifica del checksum (SHA-256) non riuscita."; upd_nopath = "L'aggiornamento automatico richiede che ShutTimer sia avviato da un file salvato."; upd_done = "ShutTimer è stato aggiornato alla versione {0}."
        set_action = 'Azione alla fine'
        head_in = 'tra…'
        act_shutdown = 'Spegni'; act_restart = 'Riavvia'; act_sleep = 'Sospendi'; act_hibernate = 'Iberna'; act_logoff = 'Disconnetti'; act_lock = 'Blocca'
        quit_q2 = "Questa azione (sospensione, ibernazione, disconnessione, blocco) è eseguita da ShutTimer: se esci, non verrà eseguita.`n`nUscire?"; opt_launch = "All'avvio di ShutTimer"
        settings = '⚙ Impostazioni'; custom = 'Tempo personalizzato'; start = '▶  Avvia'; cancel = '✖  Annulla il timer'
        st_active = '{0} alle {1:HH:mm}   -   mancano {2}:{3:00}:{4:00}'; st_now = 'In corso…'; st_none = 'Nessun timer attivo'
        tray_active = '{0} alle {1:HH:mm} (mancano {2}:{3:00})'; balloon = '{0} alle {1:HH:mm}'
        m_show = 'Mostra finestra'; m_cancel = 'Annulla il timer'; m_quit = 'Esci'
        quit_q = "Lo spegnimento resta programmato, ma le azioni 'prima dello spegnimento' non verranno più eseguite.`n`nUscire?"
        err_shutdown = 'shutdown.exe ha restituito il codice {0}.'
        err_launch = "Impossibile avviare:`n{0}`n`n{1}"
        need_file = 'Salva prima lo script come file .ps1, poi eseguilo da quel file.'
        err_auto = "Impossibile modificare l'avvio automatico:`n{0}"
        lnk_desc = 'Spegni il PC dopo un tempo stabilito'
        set_title = 'Impostazioni'; lang = 'Lingua'; set_prog = 'Programmi / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Modifica i tempi predefiniti…'; set_auto = 'Avvia con Windows'; set_menu = 'Aggiungi al menu Start'
        close = 'Chiudi'; delete = 'Elimina'; add = 'Aggiungi'
        pre_title = 'Modifica i tempi predefiniti'; pre_btn = 'Pulsante {0}'; save = 'Salva'; default = 'Predefiniti'; cancel_btn = 'Annulla'
        pg_title = 'Programmi / comandi'; pg_addprog = '＋ Programma o file…'; pg_addcmd = '＋ Comando cmd…'; pg_run = '▶ Esegui ora'
        pg_pick = 'Scegli un programma o un file da aprire'; pg_filter = 'Tutti i file (*.*)|*.*'
        pg_args = "Argomenti (facoltativi) per:`n{0}"; args_t = 'Argomenti'; pg_cmdq = 'Comando da eseguire in cmd:'; pg_cmdt = 'Comando cmd'
        tag_app = '[programma]'
        opt_manual = 'Solo manuale'; opt_start = "All'avvio del timer"; opt_before = 'Prima dello spegnimento'; opt_min = 'min prima dello spegnimento'
        kl_title = 'Processi da chiudere (taskkill)'; kl_now = '▶ Termina ora'; kl_confirm = "Forzare la chiusura di questi processi?`n`n"
        set_desktop = 'Collegamento sul desktop'
        set_tray = "Riduci nell'area di notifica"
        set_minimize = 'Riduci a icona la finestra (barra delle applicazioni)'
        set_close = "Chiudi ShutTimer dopo l'avvio del timer"
        tip_close = "Il timer resta attivo per Spegni/Riavvia. Ignorato per Sospendi, Iberna, Disconnetti, Blocca, o se una lista è impostata su 'Prima dello spegnimento' (l'app deve restare aperta)."
        err_shortcut = "Impossibile modificare il collegamento:`n{0}"
    }
    pt = @{
        set_upd = "Verificar atualizações ao iniciar"; set_updbtn = "Verificar"
        upd_title = "Atualização"; upd_new = "Há uma nova versão disponível: {0}`n(versão instalada: {1})"; upd_none = "O ShutTimer está atualizado (versão {0})."; upd_err = "Não foi possível verificar atualizações.`n`nVerifique sua conexão com a internet."
        upd_auto = "Atualização automática"; upd_manual = "Atualização manual (abrir GitHub)"; upd_dl = "Baixando…"; upd_fail = "Falha na atualização:`n{0}"
        upd_nofile = "O arquivo {0} não foi encontrado na release."; upd_badfile = "O arquivo baixado é inválido."; upd_hash = "A verificação do checksum (SHA-256) falhou."; upd_nopath = "A atualização automática exige que o ShutTimer seja executado a partir de um arquivo salvo."; upd_done = "O ShutTimer foi atualizado para a versão {0}."
        set_action = 'Ação no final'
        head_in = 'em…'
        act_shutdown = 'Desligar'; act_restart = 'Reiniciar'; act_sleep = 'Suspender'; act_hibernate = 'Hibernar'; act_logoff = 'Encerrar sessão'; act_lock = 'Bloquear'
        quit_q2 = "Esta ação (suspender, hibernar, encerrar sessão, bloquear) é executada pelo ShutTimer: se você sair, ela não será executada.`n`nSair?"; opt_launch = 'Ao iniciar o ShutTimer'
        settings = '⚙ Configurações'; custom = 'Tempo personalizado'; start = '▶  Iniciar'; cancel = '✖  Cancelar o temporizador'
        st_active = '{0} às {1:HH:mm}   -   faltam {2}:{3:00}:{4:00}'; st_now = 'Em andamento…'; st_none = 'Nenhum temporizador ativo'
        tray_active = '{0} às {1:HH:mm} (faltam {2}:{3:00})'; balloon = '{0} às {1:HH:mm}'
        m_show = 'Mostrar janela'; m_cancel = 'Cancelar o temporizador'; m_quit = 'Sair'
        quit_q = "O desligamento continua programado, mas as ações 'antes do desligamento' não serão mais executadas.`n`nSair?"
        err_shutdown = 'shutdown.exe retornou o código {0}.'
        err_launch = "Não foi possível iniciar:`n{0}`n`n{1}"
        need_file = 'Salve primeiro o script como arquivo .ps1 e execute-o a partir desse arquivo.'
        err_auto = "Não foi possível alterar a inicialização automática:`n{0}"
        lnk_desc = 'Desligar o PC após um tempo definido'
        set_title = 'Configurações'; lang = 'Idioma'; set_prog = 'Programas / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Modificar os tempos predefinidos…'; set_auto = 'Iniciar com o Windows'; set_menu = 'Adicionar ao menu Iniciar'
        close = 'Fechar'; delete = 'Excluir'; add = 'Adicionar'
        pre_title = 'Modificar os tempos predefinidos'; pre_btn = 'Botão {0}'; save = 'Salvar'; default = 'Padrão'; cancel_btn = 'Cancelar'
        pg_title = 'Programas / comandos'; pg_addprog = '＋ Programa ou arquivo…'; pg_addcmd = '＋ Comando cmd…'; pg_run = '▶ Executar agora'
        pg_pick = 'Escolher um programa ou arquivo para abrir'; pg_filter = 'Todos os arquivos (*.*)|*.*'
        pg_args = "Argumentos (opcional) para:`n{0}"; args_t = 'Argumentos'; pg_cmdq = 'Comando a executar no cmd:'; pg_cmdt = 'Comando cmd'
        tag_app = '[programa]'
        opt_manual = 'Somente manual'; opt_start = 'Ao iniciar o temporizador'; opt_before = 'Antes do desligamento'; opt_min = 'min antes do desligamento'
        kl_title = 'Processos a encerrar (taskkill)'; kl_now = '▶ Encerrar agora'; kl_confirm = "Forçar o encerramento destes processos?`n`n"
        set_desktop = 'Atalho na área de trabalho'
        set_tray = 'Minimizar para a bandeja do sistema'
        set_minimize = 'Minimizar a janela (barra de tarefas)'
        set_close = 'Fechar o ShutTimer após iniciar o temporizador'
        tip_close = "O temporizador continua ativo para Desligar/Reiniciar. Ignorado para Suspender, Hibernar, Encerrar sessão, Bloquear, ou se uma lista estiver em 'Antes do desligamento' (o aplicativo precisa ficar aberto)."
        err_shortcut = "Não foi possível alterar o atalho:`n{0}"
    }
    ru = @{
        set_upd = "Искать обновления при старте"; set_updbtn = "Проверить"
        upd_title = "Обновление"; upd_new = "Доступна новая версия: {0}`n(установлена: {1})"; upd_none = "ShutTimer обновлён (версия {0})."; upd_err = "Не удалось проверить обновления.`n`nПроверьте подключение к интернету."
        upd_auto = "Автоматическое обновление"; upd_manual = "Обновить вручную (открыть GitHub)"; upd_dl = "Загрузка…"; upd_fail = "Не удалось обновить:`n{0}"
        upd_nofile = "Файл {0} не найден в релизе."; upd_badfile = "Скачанный файл недействителен."; upd_hash = "Проверка контрольной суммы (SHA-256) не пройдена."; upd_nopath = "Для автоматического обновления ShutTimer должен быть запущен из сохранённого файла."; upd_done = "ShutTimer обновлён до версии {0}."
        set_action = 'Действие в конце'
        head_in = 'через…'
        act_shutdown = 'Выключить'; act_restart = 'Перезагрузить'; act_sleep = 'Спящий режим'; act_hibernate = 'Гибернация'; act_logoff = 'Выйти из системы'; act_lock = 'Заблокировать'
        quit_q2 = "Это действие (спящий режим, гибернация, выход, блокировка) выполняет сам ShutTimer: если закрыть программу, оно не будет выполнено.`n`nВыйти?"; opt_launch = 'При запуске ShutTimer'
        settings = '⚙ Настройки'; custom = 'Своё время'; start = '▶  Старт'; cancel = '✖  Отменить таймер'
        st_active = '{0} в {1:HH:mm}   -   осталось {2}:{3:00}:{4:00}'; st_now = 'Выполняется…'; st_none = 'Таймер не запущен'
        tray_active = '{0} в {1:HH:mm} (осталось {2}:{3:00})'; balloon = '{0} в {1:HH:mm}'
        m_show = 'Показать окно'; m_cancel = 'Отменить таймер'; m_quit = 'Выход'
        quit_q = "Выключение останется запланированным, но действия «перед выключением» больше не будут выполняться.`n`nВыйти?"
        err_shutdown = 'shutdown.exe вернул код {0}.'
        err_launch = "Не удалось запустить:`n{0}`n`n{1}"
        need_file = 'Сначала сохраните скрипт как файл .ps1 и запустите его из этого файла.'
        err_auto = "Не удалось изменить автозапуск:`n{0}"
        lnk_desc = 'Выключить ПК через заданное время'
        set_title = 'Настройки'; lang = 'Язык'; set_prog = 'Программы / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'Изменить готовые значения времени…'; set_auto = 'Запускать вместе с Windows'; set_menu = 'Добавить в меню «Пуск»'
        close = 'Закрыть'; delete = 'Удалить'; add = 'Добавить'
        pre_title = 'Изменить готовые значения времени'; pre_btn = 'Кнопка {0}'; save = 'Сохранить'; default = 'По умолчанию'; cancel_btn = 'Отмена'
        pg_title = 'Программы / команды'; pg_addprog = '＋ Программа или файл…'; pg_addcmd = '＋ Команда cmd…'; pg_run = '▶ Запустить сейчас'
        pg_pick = 'Выберите программу или файл для запуска'; pg_filter = 'Все файлы (*.*)|*.*'
        pg_args = "Аргументы (необязательно) для:`n{0}"; args_t = 'Аргументы'; pg_cmdq = 'Команда для выполнения в cmd:'; pg_cmdt = 'Команда cmd'
        tag_app = '[программа]'
        opt_manual = 'Только вручную'; opt_start = 'При запуске таймера'; opt_before = 'Перед выключением'; opt_min = 'мин до выключения'
        kl_title = 'Процессы для завершения (taskkill)'; kl_now = '▶ Завершить сейчас'; kl_confirm = "Принудительно завершить эти процессы?`n`n"
        set_desktop = 'Ярлык на рабочем столе'
        set_tray = 'Сворачивать в системный трей'
        set_minimize = 'Сворачивать окно (на панель задач)'
        set_close = 'Закрывать ShutTimer после запуска таймера'
        tip_close = "Таймер остаётся активным для выключения и перезагрузки. Игнорируется для спящего режима, гибернации, выхода и блокировки, а также если для списка выбрано «Перед выключением» (приложение должно оставаться открытым)."
        err_shortcut = "Не удалось изменить ярлык:`n{0}"
    }
    ja = @{
        set_upd = "起動時に更新を確認"; set_updbtn = "確認"
        upd_title = "アップデート"; upd_new = "新しいバージョンがあります: {0}`n(現在のバージョン: {1})"; upd_none = "ShutTimer は最新です (バージョン {0})。"; upd_err = "更新を確認できませんでした。`n`nインターネット接続を確認してください。"
        upd_auto = "自動更新"; upd_manual = "手動で更新 (GitHub を開く)"; upd_dl = "ダウンロード中…"; upd_fail = "更新に失敗しました:`n{0}"
        upd_nofile = "リリースにファイル {0} が見つかりません。"; upd_badfile = "ダウンロードしたファイルが無効です。"; upd_hash = "チェックサム (SHA-256) の検証に失敗しました。"; upd_nopath = "自動更新は、保存されたファイルから ShutTimer を起動している必要があります。"; upd_done = "ShutTimer をバージョン {0} に更新しました。"
        set_action = '終了時の動作'
        head_in = '後に…'
        act_shutdown = 'シャットダウン'; act_restart = '再起動'; act_sleep = 'スリープ'; act_hibernate = '休止状態'; act_logoff = 'サインアウト'; act_lock = 'ロック'
        quit_q2 = "この動作 (スリープ、休止状態、サインアウト、ロック) は ShutTimer が実行します。終了すると実行されません。`n`n終了しますか？"; opt_launch = 'ShutTimer 起動時'
        settings = '⚙ 設定'; custom = '時間を指定'; start = '▶  開始'; cancel = '✖  タイマーを取り消す'
        st_active = '{1:HH:mm} に{0}   -   残り {2}:{3:00}:{4:00}'; st_now = '実行中…'; st_none = 'タイマーは動作していません'
        tray_active = '{1:HH:mm} に{0} (残り {2}:{3:00})'; balloon = '{1:HH:mm} に{0}'
        m_show = 'ウィンドウを表示'; m_cancel = 'タイマーを取り消す'; m_quit = '終了'
        quit_q = "シャットダウンの予約は残りますが、「シャットダウン前」の動作は実行されなくなります。`n`n終了しますか？"
        err_shutdown = 'shutdown.exe がコード {0} を返しました。'
        err_launch = "起動できません:`n{0}`n`n{1}"
        need_file = '先にスクリプトを .ps1 ファイルとして保存し、そのファイルから実行してください。'
        err_auto = "自動起動を変更できません:`n{0}"
        lnk_desc = '指定した時間後に PC をシャットダウンする'
        set_title = '設定'; lang = '言語'; set_prog = 'プログラム / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = 'プリセット時間を編集…'; set_auto = 'Windows と同時に起動'; set_menu = 'スタートメニューに追加'
        close = '閉じる'; delete = '削除'; add = '追加'
        pre_title = 'プリセット時間を編集'; pre_btn = 'ボタン {0}'; save = '保存'; default = '初期値'; cancel_btn = 'キャンセル'
        pg_title = 'プログラム / コマンド'; pg_addprog = '＋ プログラムまたはファイル…'; pg_addcmd = '＋ cmd コマンド…'; pg_run = '▶ 今すぐ実行'
        pg_pick = '開くプログラムまたはファイルを選択'; pg_filter = 'すべてのファイル (*.*)|*.*'
        pg_args = "引数 (省略可):`n{0}"; args_t = '引数'; pg_cmdq = 'cmd で実行するコマンド:'; pg_cmdt = 'cmd コマンド'
        tag_app = '[プログラム]'
        opt_manual = '手動のみ'; opt_start = 'タイマー開始時'; opt_before = 'シャットダウン前'; opt_min = '分前'
        kl_title = '終了するプロセス (taskkill)'; kl_now = '▶ 今すぐ終了'; kl_confirm = "これらのプロセスを強制終了しますか？`n`n"
        set_desktop = 'デスクトップにショートカットを作成'
        set_tray = 'システムトレイに最小化'
        set_minimize = 'ウィンドウを最小化 (タスクバー)'
        set_close = 'タイマー開始後に ShutTimer を閉じる'
        tip_close = "シャットダウン/再起動ではタイマーは有効なままです。スリープ、休止状態、サインアウト、ロックの場合、またはリストが「シャットダウン前」の場合は無視されます (アプリを開いたままにする必要があります)。"
        err_shortcut = "ショートカットを変更できません:`n{0}"
    }
    zh = @{
        set_upd = "启动时检查更新"; set_updbtn = "检查"
        upd_title = "更新"; upd_new = "有新版本可用：{0}`n（当前版本：{1}）"; upd_none = "ShutTimer 已是最新版本 (版本 {0})。"; upd_err = "无法检查更新。`n`n请检查网络连接。"
        upd_auto = "自动更新"; upd_manual = "手动更新（打开 GitHub）"; upd_dl = "正在下载…"; upd_fail = "更新失败：`n{0}"
        upd_nofile = "在发布中找不到文件 {0}。"; upd_badfile = "下载的文件无效。"; upd_hash = "校验和 (SHA-256) 验证失败。"; upd_nopath = "自动更新要求 ShutTimer 从已保存的文件运行。"; upd_done = "ShutTimer 已更新到版本 {0}。"
        set_action = '结束时的操作'
        head_in = '后…'
        act_shutdown = '关机'; act_restart = '重启'; act_sleep = '睡眠'; act_hibernate = '休眠'; act_logoff = '注销'; act_lock = '锁定'
        quit_q2 = "此操作 (睡眠、休眠、注销、锁定) 由 ShutTimer 执行：退出后将不会执行。`n`n确定退出吗？"; opt_launch = 'ShutTimer 启动时'
        settings = '⚙ 设置'; custom = '自定义时间'; start = '▶  开始'; cancel = '✖  取消计时器'
        st_active = '{0}于 {1:HH:mm}   -   剩余 {2}:{3:00}:{4:00}'; st_now = '正在执行…'; st_none = '没有正在运行的计时器'
        tray_active = '{0}于 {1:HH:mm} (剩余 {2}:{3:00})'; balloon = '{0}于 {1:HH:mm}'
        m_show = '显示窗口'; m_cancel = '取消计时器'; m_quit = '退出'
        quit_q = "关机计划仍然有效，但「关机前」的操作将不再执行。`n`n确定退出？"
        err_shutdown = 'shutdown.exe 返回代码 {0}。'
        err_launch = "无法启动:`n{0}`n`n{1}"
        need_file = '请先将脚本保存为 .ps1 文件，然后从该文件运行。'
        err_auto = "无法更改开机自启动:`n{0}"
        lnk_desc = '在设定时间后关闭电脑'
        set_title = '设置'; lang = '语言'; set_prog = '程序 / cmd ({0})…'; set_kill = 'Taskkill ({0})…'
        set_pre = '修改预设时间…'; set_auto = '随 Windows 启动'; set_menu = '添加到开始菜单'
        close = '关闭'; delete = '删除'; add = '添加'
        pre_title = '修改预设时间'; pre_btn = '按钮 {0}'; save = '保存'; default = '默认'; cancel_btn = '取消'
        pg_title = '程序 / 命令'; pg_addprog = '＋ 程序或文件…'; pg_addcmd = '＋ cmd 命令…'; pg_run = '▶ 立即运行'
        pg_pick = '选择要打开的程序或文件'; pg_filter = '所有文件 (*.*)|*.*'
        pg_args = "参数（可选）:`n{0}"; args_t = '参数'; pg_cmdq = '要在 cmd 中运行的命令:'; pg_cmdt = 'cmd 命令'
        tag_app = '[程序]'
        opt_manual = '仅手动'; opt_start = '计时器启动时'; opt_before = '关机前'; opt_min = '分钟前'
        kl_title = '要结束的进程 (taskkill)'; kl_now = '▶ 立即结束'; kl_confirm = "强制结束这些进程？`n`n"
        set_desktop = '在桌面创建快捷方式'
        set_tray = '最小化到系统托盘'
        set_minimize = '最小化窗口 (任务栏)'
        set_close = '计时器启动后关闭 ShutTimer'
        tip_close = "关机/重启时计时器保持有效。睡眠、休眠、注销、锁定，或某个列表设置为「关机前」时将被忽略（应用必须保持打开）。"
        err_shortcut = "无法更改快捷方式:`n{0}"
    }
}
$sysLang = (Get-UICulture).TwoLetterISOLanguageName
$DefaultLang = if ($Strings.ContainsKey($sysLang)) { $sysLang } else { 'en' }

# Returns the translated string for a key (falls back to French)
function T($k) {
    $l = $Cfg.Lang
    if (-not $Strings.ContainsKey($l)) { $l = 'fr' }
    return $Strings[$l][$k]
}

$DefaultPresets = @(40, 50, 80, 120, 240)   # the 5 preset buttons (editable in the app)

# ============================== Config ==============================
function Get-BootTime {
    # Cheap path: creation time of the System process (no WMI / CIM assemblies loaded)
    $t = [ShutNative]::BootTicks()
    if ($t -gt 0) { return [datetime]::new($t) }
    try { (Get-CimInstance Win32_OperatingSystem).LastBootUpTime } catch { $null }   # fallback
}

function Save-Config {
    try {
        New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
        $script:Cfg | ConvertTo-Json -Depth 5 | Set-Content -Path $ConfigFile -Encoding UTF8
    } catch {}
}

function Load-Config {
    $c = [pscustomobject]@{
        Minutes         = 80
        Action          = 'shutdown'    # action chosen in the main window
        ActiveAction    = 'shutdown'    # action of the timer currently running
        EndTicks        = [int64]0      # shutdown time (ticks), 0 = none scheduled
        BootTicks       = [int64]0      # boot time when the shutdown was scheduled
        ProgMode        = 1
        ProgMin         = 1
        KillMode        = 0
        KillMin         = 1
        Presets         = @($DefaultPresets)
        Lang            = $DefaultLang
        MinToTray       = $true
        MinimizeWindow  = $false
        CloseAfterStart = $false
        CheckUpdates    = $false       # check GitHub for a newer release at startup (off by default)
        Programs        = New-Object System.Collections.ArrayList
        Kills           = New-Object System.Collections.ArrayList
    }
    if (Test-Path $ConfigFile) {
        try {
            $j = Get-Content $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($j.Minutes)   { $c.Minutes   = [int]$j.Minutes }
            if ($ActionKeys -contains [string]$j.Action)       { $c.Action       = [string]$j.Action }
            if ($ActionKeys -contains [string]$j.ActiveAction) { $c.ActiveAction = [string]$j.ActiveAction }
            if ($j.EndTicks)  { $c.EndTicks  = [int64]$j.EndTicks }
            if ($j.BootTicks) { $c.BootTicks = [int64]$j.BootTicks }
            if ($null -ne $j.ProgMode) { $c.ProgMode = [int]$j.ProgMode }
            if ($null -ne $j.KillMode) { $c.KillMode = [int]$j.KillMode }
            if ($j.ProgMin) { $c.ProgMin = [int]$j.ProgMin }
            if ($j.KillMin) { $c.KillMin = [int]$j.KillMin }
            if ($j.Presets -and @($j.Presets).Count -eq 5) { $c.Presets = @($j.Presets | ForEach-Object { [int]$_ }) }
            if ($Strings.ContainsKey([string]$j.Lang)) { $c.Lang = [string]$j.Lang }
            if ($null -ne $j.MinToTray)       { $c.MinToTray       = [bool]$j.MinToTray }
            if ($null -ne $j.MinimizeWindow)  { $c.MinimizeWindow  = [bool]$j.MinimizeWindow }
            if ($null -ne $j.CloseAfterStart) { $c.CloseAfterStart = [bool]$j.CloseAfterStart }
            if ($null -ne $j.CheckUpdates)    { $c.CheckUpdates    = [bool]$j.CheckUpdates }
            foreach ($p in @($j.Programs)) {
                if ($p) { [void]$c.Programs.Add([pscustomobject]@{ Type = [string]$p.Type; Path = [string]$p.Path; Args = [string]$p.Args }) }
            }
            foreach ($k in @($j.Kills)) { if ($k) { [void]$c.Kills.Add([string]$k) } }
        } catch {}
    }
    $c
}

function Get-EndTime {
    if ($Cfg.EndTicks -gt 0) { [datetime]::new([int64]$Cfg.EndTicks) } else { $null }
}

$ActionKeys = @('shutdown', 'restart', 'sleep', 'hibernate', 'logoff', 'lock')
function Get-ActionName([string]$k) { return (T "act_$k") }
# Sleep, hibernate, sign out and lock have no Windows timer: ShutTimer itself must stay open and perform them
function Test-AppAction([string]$k) { return [bool]($k -in @('sleep', 'hibernate', 'logoff', 'lock')) }

function Test-Active {
    $e = Get-EndTime
    return [bool]($e -and ($e -gt (Get-Date)))
}

# Import the config of the old version (ArretPC) the first time
$legacyConfig = Join-Path $env:APPDATA 'ArretPC\config.json'
if (-not (Test-Path $ConfigFile) -and (Test-Path $legacyConfig)) {
    try { New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null; Copy-Item $legacyConfig $ConfigFile } catch {}
}

$script:Cfg = Load-Config

# Clear a stale shutdown (time already passed, or the PC rebooted since)
$end  = Get-EndTime
$boot = Get-BootTime
if ($end) {
    $bootOk = (-not $boot) -or ($Cfg.BootTicks -eq 0) -or ([math]::Abs($boot.Ticks - $Cfg.BootTicks) -lt 50000000)
    if (($end -le (Get-Date)) -or -not $bootOk) { $Cfg.EndTicks = 0; $Cfg.BootTicks = 0; Save-Config }
}

# "Before shutdown" actions already fired? (so they are not replayed if the script is reopened late)
$script:firedProg = $false
$script:firedKill = $false
$end = Get-EndTime
if ($end -and ($end -gt (Get-Date))) {
    $rem = ($end - (Get-Date)).TotalSeconds
    $script:firedProg = ($rem -le $Cfg.ProgMin * 60)
    $script:firedKill = ($rem -le $Cfg.KillMin * 60)
}
$script:quitting = $false

# ============================== Icons ==============================
$script:IconIssues = @()   # problems found while loading the icons (shown once at startup)

# Decodes a base64 .ico (also accepts a "data:...;base64," prefix). Returns $null if empty or invalid.
function ConvertFrom-IconBase64([string]$b64, [string]$name) {
    $clean = ($b64 -replace '^\s*data:[^,]*,', '') -replace '\s', ''
    if (-not $clean) { return $null }
    try {
        $bytes = [Convert]::FromBase64String($clean)
    } catch {
        $script:IconIssues += "$name`: the text is not valid base64."
        return $null
    }
    if ($bytes.Length -lt 6 -or $bytes[0] -ne 0 -or $bytes[1] -ne 0 -or $bytes[2] -ne 1 -or $bytes[3] -ne 0) {
        $head = ($bytes[0..([math]::Min(3, $bytes.Length - 1))] | ForEach-Object { '{0:X2}' -f $_ }) -join ' '
        $script:IconIssues += "$name`: the data is not an .ico file (first bytes: $head). A PNG starts with 89 50 4E 47."
        return $null
    }
    return ,$bytes
}

# Fallback: draws the biggest image of the .ico into a bitmap of the wanted size and makes an icon from it
function New-IconFromBitmap([byte[]]$bytes, [int]$size) {
    $ms  = New-Object System.IO.MemoryStream(, $bytes)
    $src = [System.Drawing.Image]::FromStream($ms)
    $bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.InterpolationMode = 'HighQualityBicubic'
    $g.DrawImage($src, 0, 0, $size, $size)
    $g.Dispose(); $src.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

function New-IconFromBytes([byte[]]$bytes, [int]$w, [int]$h, [string]$name) {
    try {
        $ms = New-Object System.IO.MemoryStream(, $bytes)
        return (New-Object System.Drawing.Icon($ms, $w, $h))
    } catch {
        try { return (New-IconFromBitmap $bytes $w) }
        catch {
            $script:IconIssues += "$name`: the icon could not be loaded ($($_.Exception.Message))."
            return $null
        }
    }
}

$script:AppIconBytes  = ConvertFrom-IconBase64 $IconAppBase64 'App icon'
$script:TrayIconBytes = ConvertFrom-IconBase64 $IconTrayBase64 'Tray icon'
if (-not $script:TrayIconBytes) { $script:TrayIconBytes = $script:AppIconBytes }   # tray falls back to the app icon

$script:FormIcon = $null
if ($script:AppIconBytes) { $script:FormIcon = New-IconFromBytes ([byte[]]$script:AppIconBytes) 32 32 'App icon' }
$IconAppBase64 = $null; $IconTrayBase64 = $null   # no longer needed, free the memory

# Writes the app icon next to the config (shortcuts need a file). Returns its path, or $null.
function Save-IconFile {
    if (-not $script:AppIconBytes) { return $null }
    try {
        New-Item -ItemType Directory -Force -Path $ConfigDir | Out-Null
        [System.IO.File]::WriteAllBytes($IconFile, [byte[]]$script:AppIconBytes)
        return $IconFile
    } catch { return $null }
}

# ============================== UI helpers ==============================
# Formats minutes as "40 min", "1h20", "2h"
function Format-Duration([int]$min) {
    $h = [int][math]::Floor($min / 60); $m = $min % 60
    if ($h -eq 0) { return "$m min" }
    if ($m -eq 0) { return "${h}h" }
    return ('{0}h{1:00}' -f $h, $m)
}

function New-BaseForm($title, $w, $h) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = $title
    $f.AutoScaleMode = 'None'   # scaling is done by S()
    $f.Font = New-Object System.Drawing.Font('Segoe UI', 10)
    $f.ClientSize = New-Object System.Drawing.Size((S $w), (S $h))
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false
    $f.MinimizeBox = $false
    if ($script:FormIcon) { $f.Icon = $script:FormIcon }
    $f
}

function New-Btn($text, $x, $y, $w, $h, $size = 10, $bold = $false) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text
    $b.Location = New-Object System.Drawing.Point((S $x), (S $y))
    $b.Size = New-Object System.Drawing.Size((S $w), (S $h))
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $b.Font = New-Object System.Drawing.Font('Segoe UI', $size, $style)
    $b.UseVisualStyleBackColor = $true
    $b
}

function New-Label($text, $x, $y, $w, $h, $size = 10, $bold = $false) {
    $l = New-Object System.Windows.Forms.Label
    $l.AutoSize = $false   # keep the size and the text alignment we set
    $l.Text = $text
    $l.Location = New-Object System.Drawing.Point((S $x), (S $y))
    $l.Size = New-Object System.Drawing.Size((S $w), (S $h))
    $l.TextAlign = 'MiddleCenter'
    $style = if ($bold) { [System.Drawing.FontStyle]::Bold } else { [System.Drawing.FontStyle]::Regular }
    $l.Font = New-Object System.Drawing.Font('Segoe UI', $size, $style)
    $l
}

function New-Check($text, $y, $checked) {
    $c = New-Object System.Windows.Forms.CheckBox
    $c.Text = $text
    $c.Location = New-Object System.Drawing.Point((S 18), (S $y))
    $c.Size = New-Object System.Drawing.Size((S 340), (S 28))
    $c.Checked = [bool]$checked
    $c
}

# Small text input box. Microsoft.VisualBasic is only loaded the first time it is needed.
function Read-Input([string]$prompt, [string]$title) {
    if (-not ('Microsoft.VisualBasic.Interaction' -as [type])) { Add-Type -AssemblyName Microsoft.VisualBasic }
    return [Microsoft.VisualBasic.Interaction]::InputBox($prompt, $title, '')
}

function Show-Msg($text, $icon = 'Information') {
    [void][System.Windows.Forms.MessageBox]::Show($text, $AppName, 'OK', $icon)
}

# ============================== Dark theme ==============================
function Set-Dark($c) {
    $bg   = [System.Drawing.Color]::FromArgb(30, 30, 30)
    $box  = [System.Drawing.Color]::FromArgb(45, 45, 48)
    $btn  = [System.Drawing.Color]::FromArgb(55, 55, 58)
    $fg   = [System.Drawing.Color]::FromArgb(230, 230, 230)
    $line = [System.Drawing.Color]::FromArgb(90, 90, 90)
    if ($c -is [System.Windows.Forms.Form]) {
        $c.BackColor = $bg; $c.ForeColor = $fg
        # Dark title bar (Windows 10 1809+ / 11)
        $c.Add_HandleCreated({
            param($s, $e)
            try {
                $v = 1
                [void][ShutNative]::DwmSetWindowAttribute($s.Handle, 20, [ref]$v, 4)
                [void][ShutNative]::DwmSetWindowAttribute($s.Handle, 19, [ref]$v, 4)
            } catch {}
        })
        foreach ($ch in $c.Controls) { Set-Dark $ch }
    }
    elseif ($c -is [System.Windows.Forms.Button]) {
        $c.FlatStyle = 'Flat'
        $c.FlatAppearance.BorderColor = $line
        $c.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(75, 75, 80)
        $c.FlatAppearance.MouseDownBackColor = [System.Drawing.Color]::FromArgb(100, 100, 105)
        $c.BackColor = $btn; $c.ForeColor = $fg
    }
    elseif ($c -is [System.Windows.Forms.ComboBox]) {
        $c.FlatStyle = 'Flat'; $c.BackColor = $box; $c.ForeColor = $fg
    }
    elseif (($c -is [System.Windows.Forms.ListBox]) -or ($c -is [System.Windows.Forms.NumericUpDown])) {
        $c.BackColor = $box; $c.ForeColor = $fg; $c.BorderStyle = 'FixedSingle'
    }
    else {
        $c.BackColor = $bg; $c.ForeColor = $fg
    }
}

# ============================== Actions ==============================
function Start-Programs {
    foreach ($p in $Cfg.Programs) {
        try {
            if ($p.Type -eq 'cmd') {
                # Extra quotes so cmd /c keeps the whole command line intact
                Start-Process cmd.exe -ArgumentList '/c', "`"$($p.Path)`""
            } else {
                $sp = @{ FilePath = $p.Path }
                if ($p.Args) { $sp.ArgumentList = $p.Args }
                if (Test-Path -LiteralPath $p.Path -PathType Leaf) { $sp.WorkingDirectory = (Split-Path $p.Path -Parent) }
                Start-Process @sp
            }
        } catch {
            Show-Msg ((T 'err_launch') -f $p.Path, $_.Exception.Message) 'Warning'
        }
    }
}

function Invoke-Kills {
    foreach ($k in $Cfg.Kills) {
        Start-Process taskkill.exe -ArgumentList '/F', '/T', '/IM', "`"$k`"" -WindowStyle Hidden -Wait
    }
}

function Stop-Shutdown {
    Start-Process shutdown.exe -ArgumentList '/a' -WindowStyle Hidden -Wait
    $Cfg.EndTicks = 0; $Cfg.BootTicks = 0
    $script:firedProg = $false; $script:firedKill = $false
    Save-Config
}

# True if a list is set to "before shutdown" and has entries: the app must then stay running
function Test-NeedsApp {
    return [bool](($Cfg.ProgMode -eq 2 -and $Cfg.Programs.Count -gt 0) -or ($Cfg.KillMode -eq 2 -and $Cfg.Kills.Count -gt 0) -or
        ((Test-Active) -and (Test-AppAction $Cfg.ActiveAction)))
}

# Text of the "quit?" question (depends on why the app must stay open)
function Get-QuitText {
    if ((Test-Active) -and (Test-AppAction $Cfg.ActiveAction)) { return (T 'quit_q2') }
    return (T 'quit_q')
}

# What happens to the window once the timer is started
function Invoke-AfterStart {
    if ($Cfg.CloseAfterStart -and -not (Test-NeedsApp)) {
        # The shutdown stays scheduled in Windows, so closing the app is safe
        $script:quitting = $true
        $form.Close()
        return
    }
    if ($Cfg.MinToTray) {
        $tray.ShowBalloonTip(3000, $AppName, ((T 'balloon') -f (Get-ActionName $Cfg.ActiveAction), (Get-EndTime)), 'Info')
        $form.Hide()
    } elseif ($Cfg.MinimizeWindow) {
        $form.WindowState = 'Minimized'
    }
}

function Start-Shutdown([int]$min) {
    $wasActive = Test-Active

    Start-Process shutdown.exe -ArgumentList '/a' -WindowStyle Hidden -Wait
    $secs = $min * 60
    $action = $Cfg.Action
    if (-not (Test-AppAction $action)) {
        # Shut down / restart: the timer is handled by Windows (survives closing ShutTimer)
        $flag = if ($action -eq 'restart') { '/r' } else { '/s' }
        $p = Start-Process shutdown.exe -ArgumentList $flag, '/t', "$secs" -WindowStyle Hidden -Wait -PassThru
        if ($p.ExitCode -ne 0) {
            Show-Msg ((T 'err_shutdown') -f $p.ExitCode) 'Error'
            return
        }
    }
    $Cfg.ActiveAction = $action
    $Cfg.Minutes  = $min
    $Cfg.EndTicks = (Get-Date).AddSeconds($secs).Ticks
    $b = Get-BootTime
    $Cfg.BootTicks = if ($b) { $b.Ticks } else { 0 }
    Save-Config

    if (-not $wasActive) {
        $script:firedProg = $false; $script:firedKill = $false
        # "When the timer starts" actions (only on the first start, not when just changing the duration)
        if ($Cfg.KillMode -eq 1) { Invoke-Kills }
        if ($Cfg.ProgMode -eq 1) { Start-Programs }
    }
    Update-Status
    Invoke-AfterStart
}

# Performs sleep / hibernate / sign out / lock when the timer ends (these have no Windows timer)
function Complete-AppAction {
    $action = $Cfg.ActiveAction
    $late = ((Get-Date) - (Get-EndTime)).TotalSeconds
    $Cfg.EndTicks = 0; $Cfg.BootTicks = 0
    $script:firedProg = $false; $script:firedKill = $false
    Save-Config
    Update-Status
    if ($late -gt 120) { return }   # far too late (e.g. the PC was asleep): do nothing
    try {
        switch ($action) {
            'sleep'     { [void][System.Windows.Forms.Application]::SetSuspendState('Suspend', $false, $false) }
            'hibernate' { Start-Process shutdown.exe -ArgumentList '/h' -WindowStyle Hidden }
            'logoff'    { Start-Process shutdown.exe -ArgumentList '/l' -WindowStyle Hidden }
            'lock'      { Start-Process rundll32.exe -ArgumentList 'user32.dll,LockWorkStation' -WindowStyle Hidden }
        }
    } catch {}
}

# Fires the "X min before shutdown" actions, and the end of timers handled by the app
function Invoke-Scheduled {
    $end = Get-EndTime
    if (-not $end) { return }
    $rem = ($end - (Get-Date)).TotalSeconds
    if ($rem -le 0) {
        if (Test-AppAction $Cfg.ActiveAction) { Complete-AppAction }
        return
    }
    if ($Cfg.KillMode -eq 2 -and -not $script:firedKill -and $rem -le $Cfg.KillMin * 60) {
        $script:firedKill = $true; Invoke-Kills
    }
    if ($Cfg.ProgMode -eq 2 -and -not $script:firedProg -and $rem -le $Cfg.ProgMin * 60) {
        $script:firedProg = $true; Start-Programs
    }
}

# ============================== Autostart and shortcuts ==============================
function Test-Autostart {
    try { return [bool](Get-ItemProperty -Path $RunKey -Name ShutTimer -ErrorAction Stop).ShutTimer } catch { return $false }
}

# How to start this app again (autostart / shortcuts): the .exe itself, or powershell.exe -File script.ps1
function Get-LaunchInfo {
    if (-not $SelfPath) { return $null }
    if ($IsExe) { return @{ File = $SelfPath; Args = ''; Dir = (Split-Path $SelfPath -Parent) } }
    return @{
        File = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
        Args = '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -STA -File "' + $SelfPath + '" -Relaunched'
        Dir  = (Split-Path $SelfPath -Parent)
    }
}

# Enables/disables starting with Windows. Returns $true on success.
function Set-Autostart([bool]$on) {
    try {
        if ($on) {
            $li = Get-LaunchInfo
            if (-not $li) { Show-Msg (T 'need_file') 'Warning'; return $false }
            $cmd = '"' + $li.File + '"'
            if ($li.Args) { $cmd += ' ' + $li.Args }
            Set-ItemProperty -Path $RunKey -Name ShutTimer -Value $cmd
        } else {
            Remove-ItemProperty -Path $RunKey -Name ShutTimer -ErrorAction SilentlyContinue
        }
        return $true
    } catch {
        Show-Msg ((T 'err_auto') -f $_.Exception.Message) 'Warning'
        return $false
    }
}

# Creates or removes a .lnk shortcut (desktop or Start menu). Returns $true on success.
function Set-Shortcut([string]$path, [bool]$on) {
    try {
        if ($on) {
            $li = Get-LaunchInfo
            if (-not $li) { Show-Msg (T 'need_file') 'Warning'; return $false }
            $sh  = New-Object -ComObject WScript.Shell
            $lnk = $sh.CreateShortcut($path)
            $lnk.TargetPath = $li.File
            $lnk.Arguments = $li.Args
            $lnk.WorkingDirectory = $li.Dir
            $ico = Save-IconFile
            if ($ico) { $lnk.IconLocation = "$ico,0" }   # ",0" = first icon of the file
            $lnk.WindowStyle = if ($IsExe) { 1 } else { 7 }   # the .exe has a real window; the script host stays hidden
            $lnk.Description = T 'lnk_desc'
            $lnk.Save()
        } else {
            Remove-Item -LiteralPath $path -ErrorAction SilentlyContinue
        }
        return $true
    } catch {
        Show-Msg ((T 'err_shortcut') -f $_.Exception.Message) 'Warning'
        return $false
    }
}

# Migrates the autostart entry and Start menu shortcut of the old version (ArretPC)
function Convert-LegacyEntries {
    $hadAuto = $false
    try {
        if (Get-ItemProperty -Path $RunKey -Name ArretPC -ErrorAction Stop) {
            $hadAuto = $true
            Remove-ItemProperty -Path $RunKey -Name ArretPC -ErrorAction SilentlyContinue
        }
    } catch {}
    if ($hadAuto) { [void](Set-Autostart $true) }
    $legacyLnk = Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Arrêt programmé du PC.lnk'
    if (Test-Path -LiteralPath $legacyLnk) {
        Remove-Item -LiteralPath $legacyLnk -ErrorAction SilentlyContinue
        [void](Set-Shortcut $StartMenuLnk $true)
    }
}

# ============================== Update check ==============================
# Asks the GitHub API for the latest release (asynchronous, 10 s timeout). Nothing is installed
# unless you click "Automatic update" in the update window.
$script:updBusy = $false
$script:updManual = $false
$script:updClient = $null
$script:updWin = $null
$script:updTimeout = New-Object System.Windows.Forms.Timer
$script:updTimeout.Interval = 10000
$script:updTimeout.Add_Tick({ $script:updTimeout.Stop(); try { $script:updClient.CancelAsync() } catch {} })

# Download URL of a release asset (only https://github.com/ links are accepted)
function Get-UpdateAsset($assets, [string]$name) {
    foreach ($a in @($assets)) {
        if ([string]$a.name -eq $name) {
            $u = [string]$a.browser_download_url
            if ($u -like 'https://github.com/*') { return $u }
        }
    }
    return $null
}

# Downloads a file (async + DoEvents so the window stays alive), 60 s limit
function Save-UpdateFile([string]$url, [string]$dest) {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $wc = New-Object System.Net.WebClient
    $wc.Headers.Add('User-Agent', "$AppName/$Version")
    $script:dlDone = $false; $script:dlErr = $null
    $wc.Add_DownloadFileCompleted({
        param($s, $e)
        if ($e.Cancelled) { $script:dlErr = 'timeout' } elseif ($e.Error) { $script:dlErr = $e.Error.Message }
        $script:dlDone = $true
    })
    try {
        $wc.DownloadFileAsync([uri]$url, $dest)
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $cancelled = $false
        while (-not $script:dlDone) {
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 50
            if (-not $cancelled -and $sw.Elapsed.TotalSeconds -gt 60) { $cancelled = $true; $wc.CancelAsync() }
            if ($sw.Elapsed.TotalSeconds -gt 75) { break }
        }
    } finally { $wc.Dispose() }
    if (-not $script:dlDone) { throw 'timeout' }
    if ($script:dlErr) { throw $script:dlErr }
    if (-not (Test-Path -LiteralPath $dest)) { throw 'download failed' }
}

# Downloads the file matching how ShutTimer runs (.exe or .ps1), checks it, replaces itself, restarts.
# Throws a readable message on failure (the current installation is never touched before the checks pass).
function Install-Update($info) {
    if (-not $SelfPath -or -not (Test-Path -LiteralPath $SelfPath)) { throw (T 'upd_nopath') }
    $name = if ($IsExe) { 'ShutTimer.exe' } else { 'ShutTimer.ps1' }
    $url = Get-UpdateAsset $info.Assets $name
    if (-not $url) { throw ((T 'upd_nofile') -f $name) }
    $new = "$SelfPath.new"
    try {
        Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue
        Save-UpdateFile $url $new

        # Optional checksum: <file>.sha256 attached to the release
        $shaUrl = Get-UpdateAsset $info.Assets "$name.sha256"
        if ($shaUrl) {
            $shaFile = "$new.sha256"
            Save-UpdateFile $shaUrl $shaFile
            $expected = ((Get-Content -LiteralPath $shaFile -Raw) -split '\s+' | Where-Object { $_ })[0].ToLower()
            Remove-Item -LiteralPath $shaFile -Force -ErrorAction SilentlyContinue
            $actual = (Get-FileHash -LiteralPath $new -Algorithm SHA256).Hash.ToLower()
            if ($expected -ne $actual) { throw (T 'upd_hash') }
        }

        # Sanity checks on the downloaded file
        if ($IsExe) {
            $bytes = [System.IO.File]::ReadAllBytes($new)
            if ($bytes.Length -lt 10000 -or $bytes[0] -ne 77 -or $bytes[1] -ne 90) { throw (T 'upd_badfile') }
        } else {
            $tok = $null; $errs = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($new, [ref]$tok, [ref]$errs)
            if ((Get-Item -LiteralPath $new).Length -lt 5000 -or $errs.Count -gt 0) { throw (T 'upd_badfile') }
        }

        Save-Config
        if ($IsExe) {
            # A running .exe cannot replace itself: a hidden helper waits for this process to end, swaps the file and restarts it
            $id  = [System.Diagnostics.Process]::GetCurrentProcess().Id
            $q   = { param($p) "'" + ($p -replace "'", "''") + "'" }
            $exe = & $q $SelfPath; $nw = & $q $new; $bak = & $q "$SelfPath.bak"
            $cmd = "Wait-Process -Id $id -Timeout 30 -ErrorAction SilentlyContinue; `$ok = `$false; " +
                   "for (`$i = 0; `$i -lt 20 -and -not `$ok; `$i++) { try { Copy-Item -LiteralPath $exe -Destination $bak -Force; " +
                   "Move-Item -LiteralPath $nw -Destination $exe -Force; `$ok = `$true } catch { Start-Sleep -Milliseconds 500 } }; " +
                   "if (`$ok) { Start-Process -FilePath $exe -ArgumentList '-Updated' }"
            $enc = [Convert]::ToBase64String([System.Text.Encoding]::Unicode.GetBytes($cmd))
            Start-Process powershell.exe -WindowStyle Hidden -ArgumentList '-NoProfile', '-ExecutionPolicy', 'Bypass', '-EncodedCommand', $enc
        } else {
            Copy-Item -LiteralPath $SelfPath -Destination "$SelfPath.bak" -Force
            Move-Item -LiteralPath $new -Destination $SelfPath -Force
            Start-Process powershell.exe -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-STA',
                '-File', "`"$SelfPath`"", '-Relaunched', '-Updated')
        }
    } catch {
        Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue
        throw
    }
    # Quit; the new version starts by itself (a running timer lives in Windows or is read again from the config)
    $script:quitting = $true
    $tray.Visible = $false
    [System.Windows.Forms.Application]::Exit()
}

# The update window: result of the check + "Automatic update" / "Manual update" buttons
function Show-UpdateWindow($info) {
    if ($script:updWin) { return }
    $isNew = ($info.Status -eq 'new')
    $text = switch ($info.Status) {
        'new'   { (T 'upd_new') -f $info.Latest, $Version }
        'none'  { (T 'upd_none') -f $Version }
        default { T 'upd_err' }
    }
    $f = New-BaseForm (T 'upd_title') 420 200
    $f.StartPosition = 'CenterScreen'
    $f.TopMost = $true
    $lbl = New-Label $text 16 14 388 70 10
    $lbl.AutoSize = $false
    $y = 96
    $bAuto = $null; $bMan = $null
    if ($isNew) { $bAuto = New-Btn (T 'upd_auto') 16 $y 388 40 10 $true; $y += 48 }
    if ($isNew -or $info.Status -eq 'error') { $bMan = New-Btn (T 'upd_manual') 16 $y 388 36 10; $y += 44 }
    $bClose = New-Btn (T 'close') 16 $y 388 34 10
    $bClose.DialogResult = 'Cancel'
    $f.CancelButton = $bClose
    $f.ClientSize = New-Object System.Drawing.Size((S 420), (S ($y + 46)))
    foreach ($c in @($lbl, $bAuto, $bMan, $bClose)) { if ($c) { $f.Controls.Add($c) } }
    $script:updWin = @{ Form = $f; Label = $lbl; Auto = $bAuto; Man = $bMan; Close = $bClose; Info = $info }
    if ($bMan) { $bMan.Add_Click({ try { Start-Process $script:updWin.Info.Url } catch {}; $script:updWin.Form.Close() }) }
    if ($bAuto) {
        $bAuto.Add_Click({
            $w = $script:updWin
            $w.Auto.Enabled = $false; $w.Man.Enabled = $false; $w.Close.Enabled = $false
            $w.Label.Text = T 'upd_dl'
            [System.Windows.Forms.Application]::DoEvents()
            try { Install-Update $w.Info }
            catch {
                $w.Label.Text = ((T 'upd_fail') -f $_.Exception.Message)
                $w.Auto.Enabled = $true; $w.Man.Enabled = $true; $w.Close.Enabled = $true
            }
        })
    }
    Set-Dark $f
    [void]$f.ShowDialog()
    $f.Dispose()
    $script:updWin = $null
}

function Complete-UpdateCheck($e) {
    $script:updTimeout.Stop()
    $manual = $script:updManual
    $script:updBusy = $false
    try { $script:updClient.Dispose() } catch {}
    $script:updClient = $null
    $info = @{ Status = 'error'; Latest = $null; Url = ($RepoUrl + '/releases/latest'); Assets = @() }
    if (-not $e.Cancelled -and -not $e.Error) {
        try {
            $r = $e.Result | ConvertFrom-Json
            $latest = [version](([string]$r.tag_name) -replace '^[vV]', '')
            if ([string]$r.html_url -like 'https://github.com/*') { $info.Url = [string]$r.html_url }
            $info.Assets = @($r.assets)
            $info.Latest = $latest
            $info.Status = if ($latest -gt [version]$Version) { 'new' } else { 'none' }
        } catch {}
    }
    # At startup the window only appears when a newer version exists; the "Check" button always shows the result
    if ($manual -or $info.Status -eq 'new') { Show-UpdateWindow $info }
}

function Start-UpdateCheck([bool]$manual) {
    if ($script:updBusy) { return }
    $script:updBusy = $true
    $script:updManual = $manual
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object System.Net.WebClient
        $wc.Headers.Add('User-Agent', "$AppName/$Version")
        $wc.Encoding = [System.Text.Encoding]::UTF8
        $wc.Add_DownloadStringCompleted({ param($s, $e) Complete-UpdateCheck $e })
        $script:updClient = $wc
        $script:updTimeout.Start()
        $wc.DownloadStringAsync([uri]$ApiUrl)
    } catch {
        $script:updTimeout.Stop()
        $script:updBusy = $false
        if ($manual) { Show-UpdateWindow @{ Status = 'error'; Latest = $null; Url = ($RepoUrl + '/releases/latest'); Assets = @() } }
    }
}

# ============================== Main window ==============================
$form = New-BaseForm $AppName 440 384
$form.StartPosition = 'CenterScreen'
$form.MinimizeBox = $true

function Update-Header { $lblHead.Text = (Get-ActionName $Cfg.Action) + ' ' + (T 'head_in') }
$lblHead = New-Label '' 14 10 290 32 13 $true
$lblHead.TextAlign = 'MiddleLeft'
Update-Header
$form.Controls.Add($lblHead)

$btnSettings = New-Btn (T 'settings') 306 12 120 28 9
$btnSettings.Add_Click({ Show-Settings })
$form.Controls.Add($btnSettings)
$btnSettings.BringToFront()
$script:owner = $form   # parent window for dialogs

# Preset buttons
$script:presetBtns = @()
$x = 14
for ($i = 0; $i -lt 5; $i++) {
    $b = New-Btn (Format-Duration ([int]$Cfg.Presets[$i])) $x 48 76 56 11 $true
    $b.Tag = [int]$Cfg.Presets[$i]
    $b.Add_Click({
        param($s, $e)
        $track.Value = [int]([int]$s.Tag / 5)
        Start-Shutdown ([int]$s.Tag)
    })
    $form.Controls.Add($b)
    $script:presetBtns += $b
    $x += 84
}

# Custom time
$lblCustom = New-Label (T 'custom') 14 116 412 22 9
$form.Controls.Add($lblCustom)
$lblCustomTime = New-Label '' 14 136 412 46 24 $true
$form.Controls.Add($lblCustomTime)

$track = New-Object System.Windows.Forms.TrackBar
$track.Minimum = 1
$track.Maximum = [int]($MaxMinutes / 5)
$track.TickFrequency = 12
$track.SmallChange = 1
$track.LargeChange = 3
$track.Location = New-Object System.Drawing.Point((S 14), (S 186))
$track.Size = New-Object System.Drawing.Size((S 412), (S 45))
$v = [int][math]::Round($Cfg.Minutes / 5)
$track.Value = [math]::Max(1, [math]::Min($track.Maximum, $v))
$form.Controls.Add($track)

$btnMinus = New-Btn '- 5 min' 14 238 80 46 10
$btnStart = New-Btn (T 'start') 102 238 236 46 12 $true
$btnPlus  = New-Btn '+ 5 min' 346 238 80 46 10
$form.Controls.AddRange(@($btnMinus, $btnStart, $btnPlus))

$btnMinus.Add_Click({ $track.Value = [math]::Max($track.Minimum, $track.Value - 1) })
$btnPlus.Add_Click({  $track.Value = [math]::Min($track.Maximum, $track.Value + 1) })
$btnStart.Add_Click({ Start-Shutdown ($track.Value * 5) })

function Update-CustomTime {
    $min = $track.Value * 5
    $Cfg.Minutes = $min
    $lblCustomTime.Text = Format-Duration $min
    Save-Config
}
$track.Add_ValueChanged({ Update-CustomTime })
Update-CustomTime

# Status + cancel
$lblStatus = New-Label '' 14 298 412 28 11
$form.Controls.Add($lblStatus)
$btnCancel = New-Btn (T 'cancel') 14 330 412 40 11
$form.Controls.Add($btnCancel)

# Tray icon (notification area)
$tray = New-Object System.Windows.Forms.NotifyIcon
$trayIcon = $null
if ($script:TrayIconBytes) { $trayIcon = New-IconFromBytes ([byte[]]$script:TrayIconBytes) ([System.Windows.Forms.SystemInformation]::SmallIconSize.Width) ([System.Windows.Forms.SystemInformation]::SmallIconSize.Height) 'Tray icon' }
$tray.Icon = if ($trayIcon) { $trayIcon } else { [System.Drawing.SystemIcons]::Application }
$script:TrayIconBytes = $null
$tray.Text = $AppName
$tray.Visible = [bool]$Cfg.MinToTray

$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miShow   = $menu.Items.Add((T 'm_show'))
$miCancel = $menu.Items.Add((T 'm_cancel'))
$miQuit   = $menu.Items.Add((T 'm_quit'))
$tray.ContextMenuStrip = $menu
$menu.ShowImageMargin = $false
$menu.Renderer = New-Object System.Windows.Forms.ToolStripProfessionalRenderer((New-Object DarkColors))
$menu.BackColor = [System.Drawing.Color]::FromArgb(45, 45, 48)
$menu.ForeColor = [System.Drawing.Color]::FromArgb(230, 230, 230)
foreach ($mi in $menu.Items) { $mi.BackColor = $menu.BackColor; $mi.ForeColor = $menu.ForeColor }

function Update-TrayVisibility { $tray.Visible = [bool]$Cfg.MinToTray }

# NotifyIcon.Text is limited to 63 characters
function Set-TrayText([string]$t) {
    $tray.Text = $t.Substring(0, [math]::Min(63, $t.Length))
}

function Show-Main {
    $form.Show()
    $form.WindowState = 'Normal'
    [void]$form.Activate()
}

function Update-Status {
    $end = Get-EndTime
    $now = Get-Date
    if ($end -and ($end -gt $now)) {
        $rem = $end - $now
        $h = [int][math]::Floor($rem.TotalHours)
        $an = Get-ActionName $Cfg.ActiveAction
        $lblStatus.Text = ((T 'st_active') -f $an, $end, $h, $rem.Minutes, $rem.Seconds)
        $btnCancel.Enabled = $true
        $miCancel.Enabled = $true
        Set-TrayText ((T 'tray_active') -f $an, $end, $h, $rem.Minutes)
    } elseif ($end) {
        $lblStatus.Text = T 'st_now'
        $btnCancel.Enabled = $false
        $miCancel.Enabled = $false
        Set-TrayText (T 'st_now')
    } else {
        $lblStatus.Text = T 'st_none'
        $btnCancel.Enabled = $false
        $miCancel.Enabled = $false
        Set-TrayText (T 'st_none')
    }
}

# Re-applies the current language to the main window and the tray menu
function Apply-Language {
    Update-Header
    $btnSettings.Text = T 'settings'
    $lblCustom.Text = T 'custom'
    $btnStart.Text = T 'start'
    $btnCancel.Text = T 'cancel'
    $miShow.Text = T 'm_show'
    $miCancel.Text = T 'm_cancel'
    $miQuit.Text = T 'm_quit'
    Update-Status
}

$btnCancel.Add_Click({ Stop-Shutdown; Update-Status })
$miCancel.Add_Click({ Stop-Shutdown; Update-Status })
$miShow.Add_Click({ Show-Main })
$tray.Add_DoubleClick({ Show-Main })
$miQuit.Add_Click({
    if (Test-Active) {
        $r = [System.Windows.Forms.MessageBox]::Show((Get-QuitText), (T 'm_quit'), 'YesNo', 'Question')
        if ($r -ne 'Yes') { return }
    }
    $script:quitting = $true
    $form.Close()
})

# "When to run this list" row (mode combo + minutes)
function Add-OptionRow($parent, $y, $modeProp, $minProp) {
    $cb = New-Object System.Windows.Forms.ComboBox
    $cb.DropDownStyle = 'DropDownList'
    $cb.Items.AddRange(@((T 'opt_manual'), (T 'opt_start'), (T 'opt_before'), (T 'opt_launch')))
    $cb.Location = New-Object System.Drawing.Point((S 12), (S $y))
    $cb.Size = New-Object System.Drawing.Size((S 230), (S 28))

    $nu = New-Object System.Windows.Forms.NumericUpDown
    $nu.Minimum = 1; $nu.Maximum = 600
    $nu.Value = [math]::Max(1, [math]::Min(600, [int]$Cfg.$minProp))
    $nu.Location = New-Object System.Drawing.Point((S 250), (S $y))
    $nu.Size = New-Object System.Drawing.Size((S 60), (S 28))
    $nu.Tag = $minProp

    $lb = New-Label (T 'opt_min') 316 $y 190 28 10
    $lb.TextAlign = 'MiddleLeft'

    $cb.SelectedIndex = [int]$Cfg.$modeProp
    $nu.Enabled = ($cb.SelectedIndex -eq 2)
    $lb.Enabled = $nu.Enabled
    $cb.Tag = @{ Prop = $modeProp; Num = $nu; Lbl = $lb }

    $cb.Add_SelectedIndexChanged({
        param($s, $e)
        $Cfg.($s.Tag.Prop) = [int]$s.SelectedIndex
        $on = ($s.SelectedIndex -eq 2)
        $s.Tag.Num.Enabled = $on
        $s.Tag.Lbl.Enabled = $on
        Save-Config
    })
    $nu.Add_ValueChanged({
        param($s, $e)
        $Cfg.($s.Tag) = [int]$s.Value
        Save-Config
    })
    $parent.Controls.AddRange(@($cb, $nu, $lb))
}

# ============================== Edit preset times window ==============================
function Update-PresetButtons {
    for ($k = 0; $k -lt 5; $k++) {
        $script:presetBtns[$k].Text = Format-Duration ([int]$Cfg.Presets[$k])
        $script:presetBtns[$k].Tag  = [int]$Cfg.Presets[$k]
    }
}

function Show-Presets {
    $f = New-BaseForm (T 'pre_title') 360 310
    $script:nuPre = @()
    for ($k = 0; $k -lt 5; $k++) {
        $y = 14 + $k * 46
        $f.Controls.Add((New-Label ((T 'pre_btn') -f ($k + 1)) 12 $y 90 32 10))
        $nu = New-Object System.Windows.Forms.NumericUpDown
        $nu.Minimum = 1; $nu.Maximum = $MaxMinutes; $nu.Increment = 5
        $nu.Value = [math]::Max(1, [math]::Min($MaxMinutes, [int]$Cfg.Presets[$k]))
        $nu.Location = New-Object System.Drawing.Point((S 110), (S $y))
        $nu.Size = New-Object System.Drawing.Size((S 90), (S 32))
        $lb = New-Label (Format-Duration ([int]$nu.Value)) 210 $y 130 32 11 $true
        $nu.Tag = $lb
        $nu.Add_ValueChanged({ param($s, $e) $s.Tag.Text = Format-Duration ([int]$s.Value) })
        $f.Controls.AddRange(@($nu, $lb))
        $script:nuPre += $nu
    }
    $bOk  = New-Btn (T 'save') 12 250 130 40 10 $true
    $bDef = New-Btn (T 'default') 150 250 100 40
    $bNo  = New-Btn (T 'cancel_btn') 258 250 90 40
    $bOk.DialogResult = 'OK'
    $bNo.DialogResult = 'Cancel'
    $f.AcceptButton = $bOk
    $f.CancelButton = $bNo
    $bDef.Add_Click({
        for ($j = 0; $j -lt 5; $j++) { $script:nuPre[$j].Value = $DefaultPresets[$j] }
    })
    $f.Controls.AddRange(@($bOk, $bDef, $bNo))
    Set-Dark $f
    if ($f.ShowDialog($script:owner) -eq 'OK') {
        $Cfg.Presets = @($script:nuPre | ForEach-Object { [int]$_.Value })
        Save-Config
        Update-PresetButtons
    }
    $f.Dispose()
    [ShutNative]::TrimMemory()
}

# ============================== Programs / cmd window ==============================
function Format-Prog($p) {
    if ($p.Type -eq 'cmd') { return "[cmd]  $($p.Path)" }
    $name = $p.Path
    try { $leaf = Split-Path $p.Path -Leaf; if ($leaf) { $name = $leaf } } catch {}
    $txt = "$(T 'tag_app')  $name"
    if ($p.Args) { $txt += "  $($p.Args)" }
    $txt
}

function Update-ProgList {
    $script:lbProg.Items.Clear()
    foreach ($p in $Cfg.Programs) { [void]$script:lbProg.Items.Add((Format-Prog $p)) }
}

function Show-Programs {
    $f = New-BaseForm (T 'pg_title') 520 350

    $script:lbProg = New-Object System.Windows.Forms.ListBox
    $script:lbProg.Location = New-Object System.Drawing.Point((S 12), (S 12))
    $script:lbProg.Size = New-Object System.Drawing.Size((S 496), (S 190))
    $script:lbProg.HorizontalScrollbar = $true

    $bAddProg = New-Btn (T 'pg_addprog') 12 252 190 38
    $bAddCmd  = New-Btn (T 'pg_addcmd') 208 252 160 38
    $bDel     = New-Btn (T 'delete') 374 252 134 38
    $bRun     = New-Btn (T 'pg_run') 12 300 190 38
    $bClose   = New-Btn (T 'close') 408 300 100 38
    $bClose.DialogResult = 'OK'
    $f.CancelButton = $bClose

    $bAddProg.Add_Click({
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = T 'pg_pick'
        $dlg.Filter = T 'pg_filter'
        $dlg.DereferenceLinks = $false   # keep .lnk files as they are
        if ($dlg.ShowDialog() -eq 'OK') {
            $argLine = Read-Input ((T 'pg_args') -f $dlg.FileName) (T 'args_t')
            [void]$Cfg.Programs.Add([pscustomobject]@{ Type = 'prog'; Path = $dlg.FileName; Args = $argLine.Trim() })
            Save-Config; Update-ProgList
        }
    })
    $bAddCmd.Add_Click({
        $c = Read-Input (T 'pg_cmdq') (T 'pg_cmdt')
        if ($c.Trim()) {
            [void]$Cfg.Programs.Add([pscustomobject]@{ Type = 'cmd'; Path = $c.Trim(); Args = '' })
            Save-Config; Update-ProgList
        }
    })
    $bDel.Add_Click({
        $i = $script:lbProg.SelectedIndex
        if ($i -ge 0) { $Cfg.Programs.RemoveAt($i); Save-Config; Update-ProgList }
    })
    $bRun.Add_Click({ Start-Programs })

    $f.Controls.AddRange(@($script:lbProg, $bAddProg, $bAddCmd, $bDel, $bRun, $bClose))
    Add-OptionRow $f 210 'ProgMode' 'ProgMin'
    Update-ProgList
    Set-Dark $f
    [void]$f.ShowDialog($script:owner)
    $f.Dispose()
    Update-Counts
    [ShutNative]::TrimMemory()
}

# ============================== Taskkill window ==============================
function Update-KillList {
    $script:lbKill.Items.Clear()
    foreach ($k in $Cfg.Kills) { [void]$script:lbKill.Items.Add($k) }
}

function Show-Taskkill {
    $f = New-BaseForm (T 'kl_title') 460 335

    $script:cbKill = New-Object System.Windows.Forms.ComboBox
    $script:cbKill.DropDownStyle = 'DropDown'
    $script:cbKill.AutoCompleteMode = 'SuggestAppend'
    $script:cbKill.AutoCompleteSource = 'ListItems'
    $script:cbKill.MaxDropDownItems = 15
    $script:cbKill.Location = New-Object System.Drawing.Point((S 12), (S 12))
    $script:cbKill.Size = New-Object System.Drawing.Size((S 340), (S 28))
    # Running processes, to pick from with the mouse
    $names = @(Get-Process | Select-Object -ExpandProperty Name -Unique | Sort-Object | ForEach-Object { "$_.exe" })
    $script:cbKill.Items.AddRange([object[]]$names)

    $bAdd = New-Btn (T 'add') 360 10 88 32

    $script:lbKill = New-Object System.Windows.Forms.ListBox
    $script:lbKill.Location = New-Object System.Drawing.Point((S 12), (S 52))
    $script:lbKill.Size = New-Object System.Drawing.Size((S 436), (S 170))

    $bDel   = New-Btn (T 'delete') 12 276 120 40
    $bNow   = New-Btn (T 'kl_now') 138 276 190 40
    $bClose = New-Btn (T 'close') 348 276 100 40
    $bClose.DialogResult = 'OK'
    $f.CancelButton = $bClose

    $bAdd.Add_Click({
        $n = $script:cbKill.Text.Trim()
        if ($n) {
            if ($n -notmatch '\.[A-Za-z0-9]{1,4}$') { $n += '.exe' }
            if ($Cfg.Kills -notcontains $n) { [void]$Cfg.Kills.Add($n); Save-Config; Update-KillList }
            $script:cbKill.Text = ''
        }
    })
    $bDel.Add_Click({
        $i = $script:lbKill.SelectedIndex
        if ($i -ge 0) { $Cfg.Kills.RemoveAt($i); Save-Config; Update-KillList }
    })
    $bNow.Add_Click({
        if ($Cfg.Kills.Count -eq 0) { return }
        $r = [System.Windows.Forms.MessageBox]::Show((T 'kl_confirm') + ($Cfg.Kills -join "`n"), 'Taskkill', 'YesNo', 'Question')
        if ($r -eq 'Yes') { Invoke-Kills }
    })

    $f.Controls.AddRange(@($script:cbKill, $bAdd, $script:lbKill, $bDel, $bNow, $bClose))
    Add-OptionRow $f 232 'KillMode' 'KillMin'
    Update-KillList
    Set-Dark $f
    [void]$f.ShowDialog($script:owner)
    $f.Dispose()
    Update-Counts
    [ShutNative]::TrimMemory()
}

# ============================== Settings window ==============================
function Update-Counts {
    if ($script:btnProg) { $script:btnProg.Text = ((T 'set_prog') -f $Cfg.Programs.Count) }
    if ($script:btnKill) { $script:btnKill.Text = ((T 'set_kill') -f $Cfg.Kills.Count) }
}

function Show-Settings {
    $prev = $script:owner
    do {
        $script:reopen = $false
        $f = New-BaseForm (T 'set_title') 380 500

        # Language selector
        $lbl = New-Label (T 'lang') 14 14 150 30 10
        $lbl.TextAlign = 'MiddleLeft'
        $cbL = New-Object System.Windows.Forms.ComboBox
        $cbL.DropDownStyle = 'DropDownList'
        $cbL.Items.AddRange([object[]]@($Languages.Values))
        $cbL.Location = New-Object System.Drawing.Point((S 170), (S 14))
        $cbL.Size = New-Object System.Drawing.Size((S 196), (S 30))
        $cbL.SelectedIndex = [math]::Max(0, [array]::IndexOf([string[]]@($Languages.Keys), [string]$Cfg.Lang))

        # Action at the end of the timer
        $lblA = New-Label (T 'set_action') 14 54 150 30 10
        $lblA.TextAlign = 'MiddleLeft'
        $cbA = New-Object System.Windows.Forms.ComboBox
        $cbA.DropDownStyle = 'DropDownList'
        foreach ($k in $ActionKeys) { [void]$cbA.Items.Add((Get-ActionName $k)) }
        $cbA.Location = New-Object System.Drawing.Point((S 170), (S 54))
        $cbA.Size = New-Object System.Drawing.Size((S 196), (S 30))
        $cbA.SelectedIndex = [math]::Max(0, [array]::IndexOf($ActionKeys, $Cfg.Action))
        $cbA.Add_SelectedIndexChanged({
            param($s, $e)
            $Cfg.Action = $ActionKeys[$s.SelectedIndex]
            Save-Config
            Update-Header
        })

        $script:btnProg = New-Btn '' 14 92 352 42 10
        $script:btnKill = New-Btn '' 14 140 352 42 10
        $bPre = New-Btn (T 'set_pre') 14 188 352 42 10

        $script:chkAuto    = New-Check (T 'set_auto')     242 (Test-Autostart)
        $script:chkMenu    = New-Check (T 'set_menu')     270 (Test-Path -LiteralPath $StartMenuLnk)
        $script:chkDesktop = New-Check (T 'set_desktop')  298 (Test-Path -LiteralPath $DesktopLnk)
        $script:chkTray    = New-Check (T 'set_tray')     326 $Cfg.MinToTray
        $script:chkMin     = New-Check (T 'set_minimize') 354 $Cfg.MinimizeWindow
        $script:chkClose   = New-Check (T 'set_close')    382 $Cfg.CloseAfterStart
        $script:chkUpd = New-Check (T 'set_upd') 410 $Cfg.CheckUpdates
        $script:chkUpd.Size = New-Object System.Drawing.Size((S 260), (S 28))
        $script:btnUpd = New-Btn (T 'set_updbtn') 280 410 86 28 9
        $lblVer = New-Label ("v$Version") 14 460 100 28 9
        $lblVer.TextAlign = 'MiddleLeft'
        $script:chkMin.Enabled = -not $Cfg.MinToTray      # only available when "minimize to tray" is off

        $tip = New-Object System.Windows.Forms.ToolTip
        $tip.AutoPopDelay = 15000
        $tip.SetToolTip($script:chkClose, (T 'tip_close'))

        $bClose = New-Btn (T 'close') 266 456 100 34
        $bClose.DialogResult = 'OK'
        $f.CancelButton = $bClose

        $cbL.Add_SelectedIndexChanged({
            param($s, $e)
            $new = @($Languages.Keys)[$s.SelectedIndex]
            if ($new -ne $Cfg.Lang) {
                $Cfg.Lang = $new
                Save-Config
                Apply-Language
                $script:reopen = $true      # reopen this window in the new language
                $s.FindForm().Close()
            }
        })
        $script:btnProg.Add_Click({ Show-Programs })
        $script:btnKill.Add_Click({ Show-Taskkill })
        $bPre.Add_Click({ Show-Presets })
        $script:chkAuto.Add_CheckedChanged({
            if (-not (Set-Autostart $script:chkAuto.Checked) -and $script:chkAuto.Checked) { $script:chkAuto.Checked = $false }
        })
        $script:chkMenu.Add_CheckedChanged({
            if (-not (Set-Shortcut $StartMenuLnk $script:chkMenu.Checked) -and $script:chkMenu.Checked) { $script:chkMenu.Checked = $false }
        })
        $script:chkDesktop.Add_CheckedChanged({
            if (-not (Set-Shortcut $DesktopLnk $script:chkDesktop.Checked) -and $script:chkDesktop.Checked) { $script:chkDesktop.Checked = $false }
        })
        $script:chkTray.Add_CheckedChanged({
            $Cfg.MinToTray = $script:chkTray.Checked
            $script:chkMin.Enabled = -not $Cfg.MinToTray
            Save-Config
            Update-TrayVisibility
        })
        $script:chkMin.Add_CheckedChanged({ $Cfg.MinimizeWindow = $script:chkMin.Checked; Save-Config })
        $script:chkUpd.Add_CheckedChanged({ $Cfg.CheckUpdates = $script:chkUpd.Checked; Save-Config })
        $script:btnUpd.Add_Click({ Start-UpdateCheck $true })
        $script:chkClose.Add_CheckedChanged({ $Cfg.CloseAfterStart = $script:chkClose.Checked; Save-Config })

        $f.Controls.AddRange(@($lbl, $cbL, $lblA, $cbA, $script:btnProg, $script:btnKill, $bPre,
            $script:chkAuto, $script:chkMenu, $script:chkDesktop, $script:chkTray, $script:chkMin, $script:chkClose, $script:chkUpd, $script:btnUpd, $lblVer, $bClose))
        Update-Counts
        Set-Dark $f
        $script:owner = $f
        [void]$f.ShowDialog($prev)
        $script:owner = $prev
        $script:btnProg = $null; $script:btnKill = $null
        $script:chkAuto = $null; $script:chkMenu = $null; $script:chkDesktop = $null
        $script:chkTray = $null; $script:chkMin = $null; $script:chkClose = $null; $script:chkUpd = $null; $script:btnUpd = $null
        $f.Dispose()
    } while ($script:reopen)
    [ShutNative]::TrimMemory()
}

# ============================== Startup ==============================
# The window is "shown" when it is visible and not minimized
function Test-WindowShown { return [bool]($form.Visible -and $form.WindowState -ne 'Minimized') }

# Tick every second while the window is shown. While hidden (tray / minimized) there is nothing to
# redraw, so the timer sleeps up to 30 s, and wakes up exactly when a "before shutdown" action is due.
function Update-TimerInterval {
    if (Test-WindowShown) { $timer.Interval = 1000; return }
    $ms = 30000.0
    $end = Get-EndTime
    if ($end) {
        $rem = ($end - (Get-Date)).TotalSeconds
        if (Test-AppAction $Cfg.ActiveAction) { $ms = [math]::Min($ms, $rem * 1000 + 300) }
        if ($Cfg.ProgMode -eq 2 -and -not $script:firedProg) { $ms = [math]::Min($ms, ($rem - $Cfg.ProgMin * 60) * 1000 + 300) }
        if ($Cfg.KillMode -eq 2 -and -not $script:firedKill) { $ms = [math]::Min($ms, ($rem - $Cfg.KillMin * 60) * 1000 + 300) }
    }
    $timer.Interval = [int][math]::Max(500, $ms)
}

# Called when the window is shown/hidden/minimized: adapts the timer and releases memory when it goes away
$script:wasShown = $true
function Sync-WindowState {
    $shown = Test-WindowShown
    if ($shown -eq $script:wasShown) { return }
    $script:wasShown = $shown
    Update-TimerInterval
    if ($shown) { Update-Status } else { [ShutNative]::TrimMemory() }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 1000
$timer.Add_Tick({
    Invoke-Scheduled
    Update-Status
    Update-TimerInterval
    if (-not (Test-WindowShown)) { [ShutNative]::TrimMemory() }
})
$timer.Start()
$form.Add_VisibleChanged({ Sync-WindowState })
$form.Add_Resize({ Sync-WindowState })

# One-shot: a few seconds after startup, release the memory used by the initialization
$trimOnce = New-Object System.Windows.Forms.Timer
$trimOnce.Interval = 3000
$trimOnce.Add_Tick({ param($s, $e) $s.Stop(); [ShutNative]::TrimMemory() })

# Closing the window: goes to the tray if enabled; otherwise closes (asks first if a
# "before shutdown" action is still pending, since it needs the app to stay open)
$form.Add_FormClosing({
    param($s, $e)
    Save-Config
    if ($script:quitting -or $e.CloseReason -ne 'UserClosing' -or -not (Test-Active)) { return }
    if ($Cfg.MinToTray) {
        $e.Cancel = $true
        $form.Hide()
        return
    }
    if (Test-NeedsApp) {
        $r = [System.Windows.Forms.MessageBox]::Show((Get-QuitText), (T 'm_quit'), 'YesNo', 'Question')
        if ($r -ne 'Yes') { $e.Cancel = $true }
    }
})

Convert-LegacyEntries
# Refresh autostart/shortcuts (updates the path if the script was moved, and the icon)
if (Test-Autostart) { [void](Set-Autostart $true) }
if (Test-Path -LiteralPath $StartMenuLnk) { [void](Set-Shortcut $StartMenuLnk $true) }
if (Test-Path -LiteralPath $DesktopLnk)   { [void](Set-Shortcut $DesktopLnk $true) }

Update-Status
if ($script:FormIcon) { $form.Icon = $script:FormIcon }
Set-Dark $form
$btnStart.BackColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
$btnStart.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(0, 120, 215)
$btnStart.FlatAppearance.MouseOverBackColor = [System.Drawing.Color]::FromArgb(30, 144, 235)
# When relaunched with -WindowStyle Hidden, Windows applies "hidden" to the first window the process
# shows, so the form would stay invisible (tray only). Showing it once more fixes that.
$form.Add_Shown({
    $trimOnce.Start()
    if ($Updated) { Show-Msg ((T 'upd_done') -f $Version) }
    if ($Cfg.CheckUpdates) { Start-UpdateCheck $false }
    if ($Relaunched) {
        [void][ShutNative]::ShowWindow($form.Handle, 9)   # 9 = SW_RESTORE
        [void]$form.Activate()
    }
})
if ($script:IconIssues.Count -gt 0) { Show-Msg ($script:IconIssues -join "`n`n") 'Warning' }
# "When ShutTimer starts" lists (taskkill first, then programs)
# (skipped right after an automatic update, since they already ran when the previous version started)
if (-not $Updated) {
    if ($Cfg.KillMode -eq 3) { Invoke-Kills }
    if ($Cfg.ProgMode -eq 3) { Start-Programs }
}
[System.Windows.Forms.Application]::Run($form)

$timer.Stop()
$trimOnce.Stop()
$tray.Visible = $false
$tray.Dispose()