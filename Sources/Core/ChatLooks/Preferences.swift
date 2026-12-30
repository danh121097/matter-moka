import AppKit

/// What the person chose for this Mac, by the names it is saved under.
public enum Preferences {
    public static let theme = "theme"
    public static let ownThemes = "ownThemes"
    public static let appearance = "appearance"
    public static let messageLook = "messageLook"
    public static let wallpaper = "wallpaper"
    /// Counts the pictures chosen for the wallpaper, so that a new one is shown.
    public static let wallpaperPicture = "wallpaperPicture"
    public static let showsSidebar = "showsSidebar"
    public static let sidebarWidth = "sidebarWidth"
    public static let threadWidth = "threadWidth"
}

public enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    public var id: String { rawValue }
    public var title: String { self == .system ? "Follow the Mac" : rawValue.capitalized }
    public var symbol: String { self == .system ? "laptopcomputer" : self == .light ? "sun.max" : "moon.stars" }

    /// `nil` follows the Mac.
    public var look: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

public enum MessageLook: String, CaseIterable, Identifiable {
    case rows, bubbles

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
    public var about: String { self == .rows ? "Everything at the left, like Slack" : "Yours at the right, like WhatsApp" }
}
