import ServiceManagement
import SwiftUI

/// User preferences.
///
/// Every entry is a single `@Stored` declaration: key, default and storage in one line. The previous
/// shape needed the same setting written in three places, and five toggles had drifted into writing
/// a value that nothing read — a third of the shipped preference pane did nothing.
///
/// Key names are historic and must not be renamed: they are what is already on users' disks.
@MainActor
final class Settings: ObservableObject {
    static let shared = Settings()

    // MARK: - General

    @Stored("expandNotchOnHover") var expandOnHover = true
    @Stored("hoverDuration") var hoverDuration = 0.0
    @Stored("hideMenuBarIcon") var hideMenuBarIcon = false
    @Stored("hideFromScreenCapture") var hideFromScreenCapture = false
    @Stored("hideWhileInFullscreen") var hideWhileInFullscreen = true
    /// Which display the island lives on: `builtInDisplay` or `activeDisplay`.
    @Stored("showOnDisplay") var showOnDisplay = "builtInDisplay"

    // MARK: - Widgets
    //
    // These replace `debugSkipServices`, which was a documented Terminal incantation and the only
    // way to turn any feature off.

    @Stored("showNowPlaying") var showNowPlaying = true
    @Stored("showWaveform") var showWaveform = true
    @Stored("showCalendar") var showCalendar = true
    @Stored("showRoute") var showRoute = true
    @Stored("showDownloads") var showDownloads = true
    @Stored("showFocus") var showFocus = true
    @Stored("showRecording") var showRecording = true
    @Stored("showBluetooth") var showBluetooth = true
    @Stored("showBattery") var showBattery = true
    @Stored("showParticles") var showParticles = true

    // MARK: - Timing

    /// How long a volume/brightness nudge lingers, and the two slower classes that scale off it.
    @Stored("hudDismissDelay") var hudDismissDelay = 1.4
    @Stored("powerDismissDelay") var powerDismissDelay = 3.0
    @Stored("deviceDismissDelay") var deviceDismissDelay = 4.0

    // MARK: - Gestures

    /// Swipe direction follows the trackpad's natural-scroll setting.
    @Stored("naturalMovement") var naturalMovement = true
    /// Tint gesture and device feedback with the system accent colour.
    @Stored("useAccentColorOnGestures") var useAccentColorOnGestures = true
    /// Scroll distance before a swipe counts, and how long before another can fire.
    @Stored("gestureThreshold") var gestureThreshold = 18.0
    @Stored("gestureCooldown") var gestureCooldown = 0.45

    // MARK: - Battery

    @Stored("lowBatteryThreshold") var lowBatteryThreshold = 20
    @Stored("warnOnLowConnectBattery") var warnOnLowConnectBattery = true
    @Stored("deviceLowBatteryThreshold") var deviceLowBatteryThreshold = 20

    // MARK: - Calendar and route

    @Stored("calendarLookaheadHours") var calendarLookaheadHours = 18
    @Stored("calendarEventLimit") var calendarEventLimit = 4
    /// Padding added to travel time, so "leave now" lands before it actually is now.
    @Stored("routeBufferMinutes") var routeBufferMinutes = 0
    @Stored("routeTransportType") var routeTransportType = "automobile"
    @Stored("routeUrgentMinutes") var routeUrgentMinutes = 15

    // MARK: - Downloads

    /// Extra folders to watch. Empty means ~/Downloads alone.
    @Stored("downloadFolders") var downloadFolders: [String] = []
    /// Chromium persists a download's total size in its History database, which is the only way to
    /// show a determinate progress bar for those browsers. Only `target_path`, `total_bytes` and
    /// `start_time` are ever read — never URLs or history — but it is still the user's browsing
    /// database, so it is a switch they own.
    @Stored("readBrowserDownloadTotals") var readBrowserDownloadTotals = true

    // MARK: - Shelf

    @Stored("shelf.enabled") var shelfEnabled = true
    @Stored("shelf.maxItems") var shelfMaxItems = 50
    @Stored("shelf.badge") var shelfBadgeEnabled = true
    /// Whether dragging an item off the shelf into another app also takes it off the shelf.
    @Stored("shelf.removeOnDragOut") var shelfRemoveOnDragOut = false
    /// How long the "N files" confirmation lingers after a drop.
    @Stored("shelf.confirmDelay") var shelfConfirmDelay = 2.5
    /// How far down the screen the drop target reaches.
    @Stored("shelf.dropZoneHeight") var shelfDropZoneHeight = 150.0
    /// How hard you have to shake mid-drag before the basket appears. 0 = deliberate, 1 = twitchy.
    @Stored("shelf.shakeSensitivity") var basketShakeSensitivity = 0.5

    // MARK: - Island panes

    /// Which face the island opens onto: `auto`, `home`, `tray` or `clipboard`.
    @Stored("island.defaultPane") var islandDefaultPane = "auto"
    /// The Home grid, as JSON. One key rather than a pile, because the shape is a list.
    @Stored("island.homeLayout") var shelfHomeLayout = ""

    // MARK: - Dictation

    @Stored("transcribe.enabled") var transcribeEnabled = false

    // MARK: - VPN and agents

    @Stored("vpn.enabled") var vpnEnabled = false
    @Stored("agents.enabled") var agentsEnabled = false

    // MARK: - Lyrics

    @Stored("lyrics.enabled") var lyricsEnabled = false

    // MARK: - Notifications

    @Stored("notifications.enabled") var notificationsEnabled = false

    // MARK: - Menu bar

    @Stored("menuBar.enabled") var menuBarEnabled = false
    /// Seconds of the menu bar being untouched before the items tuck away again. 0 = never.
    @Stored("menuBar.autoHide") var menuBarAutoHideSeconds = 15

    // MARK: - Launcher

    @Stored("launcher.enabled") var launcherEnabled = true

    // MARK: - Windows

    @Stored("windows.enabled") var windowSnapEnabled = false
    /// Space left around a snapped window, in points.
    @Stored("windows.gap") var windowSnapGap = 8

    // MARK: - Reminders

    @Stored("reminders.enabled") var remindersEnabled = false
    @Stored("reminders.limit") var reminderLimit = 6

    // MARK: - Utilities

    @Stored("notes.enabled") var notesEnabled = true
    @Stored("quickActions.enabled") var quickActionsEnabled = true
    /// Paths and URLs. `NSWorkspace.open` treats an app, a document, a folder, an https link and a
    /// shortcuts:// link identically, so one string per action is the whole model.
    @Stored("quickActions.items") var quickActions: [String] = []
    @Stored("emoji.enabled") var emojiEnabled = true
    @Stored("emoji.recents") var emojiRecents: [String] = []

    // MARK: - Weather
    //
    // Off by default. It is the one feature that sends anything off this Mac, and an app that
    // quietly starts making network requests is not the app this one claims to be.

    @Stored("weather.enabled") var weatherEnabled = false
    @Stored("weather.fahrenheit") var weatherFahrenheit = false

    // MARK: - Output device

    @Stored("audioOutput.enabled") var audioOutputEnabled = true

    // MARK: - Timer

    @Stored("timer.enabled") var timerEnabled = true
    @Stored("timer.pomodoroWork") var pomodoroWorkMinutes = 25
    @Stored("timer.pomodoroShortBreak") var pomodoroShortBreakMinutes = 5
    @Stored("timer.pomodoroLongBreak") var pomodoroLongBreakMinutes = 15
    /// Work intervals before the long break.
    @Stored("timer.pomodoroCycle") var pomodoroCycle = 4

    // MARK: - Clipboard
    //
    // Off by default, deliberately. An app that silently starts recording everything you copy is
    // how a product ends up in a screenshot on Hacker News.

    @Stored("clipboard.enabled") var clipboardEnabled = false
    @Stored("clipboard.maxItems") var clipboardMaxItems = 200
    @Stored("clipboard.maxMegabytes") var clipboardMaxMegabytes = 200
    @Stored("clipboard.retentionDays") var clipboardRetentionDays = 15
    /// Bundle ids whose copies are never recorded, on top of the concealed-type convention.
    @Stored("clipboard.excludedApps") var clipboardExcludedApps: [String] = []
    /// User-made groupings. Colour is derived from the name, so there is nothing else to keep
    /// in sync when one is renamed.
    @Stored("clipboard.collections") var clipboardCollections: [String] = []
    /// Synthesises ⌘V. Needs Accessibility, which is why it is opt-in — see `Paster`.
    @Stored("clipboard.pasteDirectly") var clipboardPasteDirectly = false
    /// A pill on every copy. Off: most people do not want a toast every ⌘C.
    @Stored("clipboard.hudOnCopy") var clipboardHUDOnCopy = false
    @Stored("clipboard.ocr") var ocrEnabled = true

    // MARK: - Sounds

    @Stored("soundsEnabled") var soundsEnabled = true
    @Stored("soundTheme") var soundTheme = SoundTheme.synth.rawValue
    @Stored("soundVolume") var soundVolume = 0.6

    // MARK: - Media

    /// `system` uses the MediaRemote helper; the rest force an AppleScript backend.
    @Stored("musicApp") var musicApp = "system"

    // MARK: - Notch

    /// Point adjustments applied on top of the detected or synthetic notch size.
    @Stored("notchAdjustedWidth") var notchAdjustedWidth = 0.0
    @Stored("notchAdjustedHeight") var notchAdjustedHeight = 0.0

    // MARK: - Lock screen
    //
    // Previously reachable only through undocumented `defaults write` keys. Same keys, so anyone
    // who already enabled it keeps their setting.

    @Stored("lockScreenEnabled") var lockScreenEnabled = false
    @Stored("lockScreenPosition") var lockScreenPosition = 0.72

    // MARK: - First run

    /// Set once the onboarding window has been dismissed. Nothing that can prompt starts before it.
    @Stored("hasCompletedOnboarding") var hasCompletedOnboarding = false

    // MARK: - Login item

    @Published var launchAtLogin: Bool { didSet { applyLaunchAtLogin() } }

    /// Not private: `--self-test` builds a throwaway instance against a scratch defaults suite to
    /// prove every droplet's `Pref` key string and key path address the same preference.
    init() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    var resolvedSoundTheme: SoundTheme { SoundTheme(rawValue: soundTheme) ?? .synth }

    /// Calibration the geometry layer applies to the synthetic notch.
    var calibration: NotchGeometry.Calibration {
        NotchGeometry.Calibration(
            width: notchAdjustedWidth == 0 ? nil : NotchGeometry.syntheticSize.width + notchAdjustedWidth,
            height: notchAdjustedHeight == 0 ? nil : NotchGeometry.syntheticSize.height + notchAdjustedHeight
        )
    }

    /// Folders the downloads watcher should observe. Always includes ~/Downloads.
    var watchedDownloadFolders: [URL] {
        let home = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")
        var seen = Set<String>()
        return ([home] + downloadFolders.map { URL(fileURLWithPath: $0) })
            .filter { seen.insert($0.standardizedFileURL.path).inserted }
    }

    private func applyLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            Debug.log("launch at login failed: \(error.localizedDescription)")
        }
    }
}
