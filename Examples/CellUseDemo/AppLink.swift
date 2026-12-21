import UIKit

@MainActor final class PairedLauncher {
    private var pendingLaunch: UInt64?
    private(set) var pickupMs: Int?
    private(set) var serviceMs: Int?
    func cancelLaunch() {
        if let id = pendingLaunch { _ = skydive_launch_poll(id,true) }
        pendingLaunch = nil
    }

    // The app service can bring an existing app forward without needing
    // that app to register a URL scheme. Only a fresh screen verifies it.
    func openApp(_ app:QuickLaunch, valid: () -> Bool) async throws -> (Bool,GlideReport.LinkPath) {
        pickupMs = nil
        serviceMs = nil
        try Task.checkCancellation()
        guard valid() else { throw GlideError("Launch cancelled.") }
        guard app == .routine || skydive_launch_available() else { return (false,.serviceUnavailable) }
        let id: UInt64
        switch app {
        case .clock: id = skydive_launch_begin(1)
        case .spotify: id = skydive_launch_begin(2)
        case .maps: id = skydive_launch_begin(3)
        case .instagram: id = skydive_launch_begin(4)
        case .installed(let name): id = name.withCString { skydive_launch_named($0) }
        case .routine:
            guard UIApplication.shared.applicationState == .active else { return (false,.launchExpired) }
            return (await UIApplication.shared.open(QuickLaunch.routineURL,options:[:]),.alarmShortcut)
        }
        guard id != 0 else { return (false,.launchExpired) }
        pendingLaunch = id
        defer {
            if pendingLaunch == id {
                let pickup = skydive_launch_ms(id,false)
                let service = skydive_launch_ms(id,true)
                if pickup >= 0 { pickupMs = Int(pickup) }
                if service >= 0 { serviceMs = Int(service) }
                cancelLaunch()
            }
        }
        // A named request needs time for both the app list and the launch.
        let deadline = ContinuousClock.now.advanced(by:.seconds(app.usesAppList ? 6 : 4))
        while pendingLaunch == id && valid() {
            try Task.checkCancellation()
            switch skydive_launch_poll(id,false) {
            case 1: return (true,.paired)
            case -2: return (false,.serviceUnavailable)
            case -3: return (false,.launchRejected)
            case 0:
                guard ContinuousClock.now < deadline else { return (false,.launchTimeout) }
                try await Task.sleep(for:.milliseconds(10))
            case -4: return (false,.launchTimeout)
            case -5: return (false,.noAppMatch)
            default: return (false,.launchExpired)
            }
        }
        throw GlideError("Launch cancelled.")
    }
}
