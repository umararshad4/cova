import CoreAudio
import Foundation

/// Switch where sound comes out, without opening Sound settings.
@MainActor
final class AudioOutputDroplet: Droplet, ObservableObject {
    let id = "audioOutput"
    let title = L("Output device")
    let symbol = "airplayaudio"
    let summary = L("Switch speakers, headphones, HomePod or any AirPlay receiver from the island.")

    let enabled = Pref(key: "audioOutput.enabled", path: \Settings.audioOutputEnabled)

    var state = DropletState()

    @Published private(set) var devices: [AudioOutputService.Device] = []
    @Published private(set) var current: AudioDeviceID?

    private let service = AudioOutputService()

    func attach(to context: DropletContext) {
        state.context = context
        service.onChange = { [weak self] devices, current in
            guard let self else { return }
            self.devices = devices
            self.current = current
        }
    }

    func start() { service.start() }

    func stop() {
        service.stop()
        devices = []
        current = nil
    }

    func select(_ device: AudioOutputService.Device) {
        guard service.select(device.id) else { return }
        ctx.sound.play(.deviceConnect)
    }

    var currentName: String? {
        devices.first { $0.id == current }?.name
    }
}
