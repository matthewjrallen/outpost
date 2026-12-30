import AppKit
import Sparkle
import Observation

@MainActor @Observable
final class Updates: NSObject, SPUUpdaterDelegate {
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observation: NSKeyValueObservation?
    var automatic = false
    var available: Bool { controller != nil }
    var prerelease = UserDefaults.standard.object(forKey: "prerelease") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(prerelease, forKey: "prerelease")
            controller?.updater.resetUpdateCycle()
        }
    }

    override init() {
        super.init()
        guard Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") != nil else { return }
        let updater = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        controller = updater
        observation = updater.updater.observe(\.automaticallyChecksForUpdates, options: [.initial, .new]) {
            [weak self] updater, _ in
            Task { @MainActor [weak self] in self?.automatic = updater.automaticallyChecksForUpdates }
        }
        updater.startUpdater()
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        prerelease ? ["stable", "prerelease"] : ["stable"]
    }

    func setAutomatic(_ enabled: Bool) { controller?.updater.automaticallyChecksForUpdates = enabled }
    func check() { controller?.checkForUpdates(nil) }
}
