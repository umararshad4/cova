import Foundation

/// Connect and disconnect pills, with AirPods battery read out of the IORegistry.
@MainActor
final class BluetoothDroplet: Droplet {
    let id = "bluetooth"
    let title = L("Bluetooth devices")
    let symbol = "airpodspro"
    let summary = L("Shows a device and its battery when it connects, and a pill when it leaves.")

    let enabled = Pref(key: "showBluetooth", path: \Settings.showBluetooth)
    let requiredPermissions: [Permission] = [.bluetooth]
    let slots = ["device"]
    /// IOBluetooth registration blocks in `mach_msg` until the consent prompt is answered, and
    /// nothing else should wait behind it.
    let startDelay: Duration? = .milliseconds(600)

    var state = DropletState()

    private let service = BluetoothService()

    func attach(to context: DropletContext) {
        state.context = context

        service.onEvent = { [weak self] device in
            guard let self else { return }
            self.ctx.islands.each { $0.device = device.connected ? device : nil }
            self.ctx.islands.push(.device(device))
            self.ctx.sound.play(device.connected ? .deviceConnect : .deviceDisconnect)

            // `warnOnLowConnectBattery` promised this and nothing implemented it: a device could
            // connect at 5% and the island said nothing.
            let settings = self.ctx.settings
            guard settings.warnOnLowConnectBattery,
                  device.connected,
                  let level = device.ringPercent,
                  level <= settings.deviceLowBatteryThreshold
            else { return }
            self.ctx.sound.play(.lowBattery)
            Debug.log("device \(device.name) low at \(level)%")
        }
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        ctx.islands.each { $0.device = nil }
    }
}
