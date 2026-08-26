import Foundation

/// Battery percentage in the island, and a pill on plug, unplug, full charge and the low threshold.
@MainActor
final class BatteryDroplet: Droplet {
    let id = "battery"
    let title = L("Battery")
    let symbol = "battery.75"
    let summary = L("Shows charge in the island, and announces plugging in, charging and running low.")

    let enabled = Pref(key: "showBattery", path: \Settings.showBattery)
    let slots = ["power"]

    var state = DropletState()

    private let service = BatteryService()

    func attach(to context: DropletContext) {
        state.context = context

        service.onChange = { [weak self] batteryState in
            self?.ctx.islands.each { $0.battery = batteryState }
        }
        service.onEvent = { [weak self] event in
            guard let self else { return }
            self.ctx.islands.push(.power(event))
            switch event {
            case .pluggedIn: self.ctx.sound.play(.plugIn)
            case .fullyCharged: self.ctx.sound.play(.fullyCharged)
            case .lowBattery: self.ctx.sound.play(.lowBattery)
            case .unplugged: break
            }
        }
    }

    func apply(_ settings: Settings) {
        service.lowThreshold = settings.lowBatteryThreshold
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        // The charging accessory reads this field directly, so leaving it set would pin a bolt to
        // the island after the widget was switched off.
        ctx.islands.each { $0.battery = nil }
    }
}
