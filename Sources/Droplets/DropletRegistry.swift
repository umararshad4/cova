/// The one place a feature is registered.
///
/// Everything that used to enumerate features by hand — the reconcile loop, the settings window,
/// onboarding's permission list — reads this instead.
enum DropletRegistry {
    // Named, because a few need each other by concrete type: the waveform reads whether media is
    // playing, and the island's transport buttons drive `media` directly. Lazy globals, so the
    // declaration order below does not matter — only that no two of them reference each other in
    // their initialisers.
    @MainActor static let media = MediaDroplet()
    @MainActor static let waveform = WaveformDroplet(media: media)
    @MainActor static let calendar = CalendarDroplet()
    @MainActor static let routes = RouteDroplet(calendar: calendar)
    /// Focus and recording are two features over one service — see `ActivitySource`.
    @MainActor static let activitySource = ActivitySource()
    @MainActor static let lockScreen = LockScreenDroplet()
    @MainActor static let shelf = ShelfDroplet()
    @MainActor static let clipboard = ClipboardDroplet()
    @MainActor static let timer = TimerDroplet()
    @MainActor static let audioOutput = AudioOutputDroplet()
    @MainActor static let weather = WeatherDroplet()
    @MainActor static let notes = NotesDroplet()
    @MainActor static let quickActions = QuickActionsDroplet()
    @MainActor static let emoji = EmojiDroplet()
    @MainActor static let reminders = RemindersDroplet()
    @MainActor static let windows = WindowSnapDroplet()
    @MainActor static let launcher = LauncherDroplet()
    @MainActor static let menuBar = MenuBarDroplet()
    @MainActor static let notifications = NotificationsDroplet()
    @MainActor static let lyrics = LyricsDroplet()
    @MainActor static let vpn = VPNDroplet()
    @MainActor static let agents = AgentProgressDroplet()
    @MainActor static let transcribe = TranscribeDroplet()

    @MainActor static let all: [any Droplet] = [
        media,
        waveform,
        BatteryDroplet(),
        BluetoothDroplet(),
        calendar,
        routes,
        FocusDroplet(source: activitySource),
        RecordingDroplet(source: activitySource),
        DownloadsDroplet(),
        shelf,
        clipboard,
        timer,
        audioOutput,
        weather,
        notes,
        quickActions,
        emoji,
        reminders,
        windows,
        launcher,
        menuBar,
        notifications,
        lyrics,
        vpn,
        agents,
        transcribe,
        lockScreen,
    ]

    /// Every droplet gets a chance to re-evaluate when the island's visibility or expansion
    /// changes. The audio tap is the reason this exists: it must not stay alive behind a hidden
    /// island, and playback state alone does not answer that.
    @MainActor static func presentationDidChange() {
        for droplet in all { droplet.presentationDidChange() }
    }

    /// Existentials are not `Hashable`, so views drive `ForEach` off ids and look the instance
    /// back up rather than iterating `all` directly.
    @MainActor static var ids: [String] { all.map(\.id) }

    @MainActor static func droplet(_ id: String) -> (any Droplet)? { all.first { $0.id == id } }

    /// Replaces `Permission.neededBy` — a second hand-maintained list that had to be kept in step
    /// with the first, and silently wasn't.
    @MainActor static func consumers(of permission: Permission) -> [any Droplet] {
        all.filter { $0.requiredPermissions.contains(permission) }
    }
}
