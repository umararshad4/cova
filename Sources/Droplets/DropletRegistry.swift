/// The one place a feature is registered.
///
/// Everything that used to enumerate features by hand — the reconcile loop, the settings window,
/// onboarding's permission list — reads this instead.
enum DropletRegistry {
    @MainActor static let all: [any Droplet] = [
        BatteryDroplet(),
        BluetoothDroplet(),
        DownloadsDroplet(),
    ]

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
