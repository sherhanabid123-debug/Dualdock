import OSLog

enum Log {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "com.dualdock.app"

    static let general = Logger(subsystem: subsystem, category: "General")
    static let display = Logger(subsystem: subsystem, category: "Display")
    static let dock = Logger(subsystem: subsystem, category: "Dock")
    static let nativeDock = Logger(subsystem: subsystem, category: "NativeDock")
    static let visibility = Logger(subsystem: subsystem, category: "Visibility")
    static let apps = Logger(subsystem: subsystem, category: "Applications")
}
