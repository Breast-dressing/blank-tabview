import Foundation
import OSLog

/// Minimal host shims for code adapted from NeoMusic's original Netease
/// transport. NeoMusic keeps these helpers in its app-level Core folder; the
/// implementations below preserve the same call sites without importing its
/// app shell, account store or UI.
enum AppDefaultsKey {
    static let neteaseDeviceID = "netease.device.id.v1"
}

enum AppLogger {
    private static let subsystem = "com.breastdressing.blanktabview.NeoMusicOnline"
    static let account = Logger(subsystem: subsystem, category: "Account")
    static let network = Logger(subsystem: subsystem, category: "Network")

    static func failure(_ logger: Logger, _ event: StaticString, error: any Error) {
        guard !(error is CancellationError), (error as? URLError)?.code != .cancelled else { return }
        logger.error("\(event.description, privacy: .public) code=\((error as NSError).code)")
    }
}
