import Foundation

// This iPhone's anonymous stats (Engine/Telemetry.swift): one counter for the whole app, used by the host's
// session, the joined phone's screens, the voices and the picture queue alike. Nothing is counted before the
// player answers "Share stats" (asked once, after their first chapter ends), and nothing is sent unless
// Settings > Privacy has an address to send to.
enum PhoneStats {
    static let local = LocalTelemetry(url: LocalTelemetry.appFile(), header: {
        let info = Bundle.main.infoDictionary
        return StatsHeader(app: info?["CFBundleShortVersionString"] as? String ?? "0",
                           build: info?["CFBundleVersion"] as? String ?? "0",
                           platform: "ios", osVersion: ThisPhone.facts.osVersion,
                           tier: ThisPhone.answer(.pictures).verdict)
    })

    static let telemetry: TelemetryPort = AddressedTelemetry(local: local) {
        UserDefaults.standard.string(forKey: AppSettings.statsAddressKey) ?? ""
    }

    /// For the question, Settings > Privacy and Table stats.
    @MainActor static let model = StatsModel(stats: local)

    /// A feature was used. Never waits.
    static func used(_ feature: StatsFeature) { telemetry.record(.feature(feature)) }

    /// Rolls finished days up and sends them if there is an address; on launch and whenever the app comes forward.
    /// In the background, and it never holds anything up: a send that fails waits for next time.
    static func flush() {
        Task.detached(priority: .background) { await telemetry.flush() }
    }
}
