import ServiceManagement

/// Whether macOS opens the app when the person logs in.
public enum LoginItem {
    public static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// macOS refuses an app that is not in a usual place, such as a disk image.
    public static func set(_ isOn: Bool) throws {
        if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
