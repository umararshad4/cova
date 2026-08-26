import Foundation

/// The current Focus mode, beside the notch.
@MainActor
final class FocusDroplet: Droplet {
    let id = "focus"
    let title = L("Focus")
    let symbol = "moon.fill"
    let summary = L("Shows which Focus mode is on.")

    let enabled = Pref(key: "showFocus", path: \Settings.showFocus)
    let slots = ["focus"]
    /// Focus and recording used to be one service called `activities`, and that token is documented
    /// in the README as a `debugSkipServices` value. Keeping it means the incantation still works.
    let legacySkipToken: String? = "activities"

    var state = DropletState()

    private let source: ActivitySource

    init(source: ActivitySource) { self.source = source }

    func attach(to context: DropletContext) {
        state.context = context

        source.onFocus = { [weak self] name, symbol in
            // The source may be running for the *recording* droplet while this one is off, so the
            // guard is load-bearing: without it, switching Focus off would still show Focus.
            guard let self, self.isRunning else { return }
            if let name {
                self.ctx.islands.push(.focus(name: name, symbol: symbol))
            } else {
                self.ctx.islands.withdraw(slot: "focus")
            }
        }
    }

    func start() { source.retain(id) }
    func stop() { source.release(id) }
}
