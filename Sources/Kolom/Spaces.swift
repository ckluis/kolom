import AppKit
import KolomCore

/// Which Space each display shows. macOS has no public API for this; the
/// WindowServer's own (SkyLight, the one yabai and Amethyst read) is looked up at
/// run time. Without it Kolom keeps its older behaviour: a Space change pauses.
enum Spaces {
    struct Display {
        /// The Space it shows now.
        let current: UInt64
        /// Every Space it has, in Mission Control order.
        let ordered: [UInt64]
        /// The Space it shows belongs to a full-screen app, or two side by side.
        let fullScreen: Bool
    }
    /// The WindowServer's type for such a Space; a desktop is 0.
    private static let fullScreenType = 4

    private typealias Connection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private static let connection: Connection? = symbol("SLSMainConnectionID") ?? symbol("CGSMainConnectionID")
    private static let copySpaces: CopySpaces? =
        symbol("SLSCopyManagedDisplaySpaces") ?? symbol("CGSCopyManagedDisplaySpaces")
    private typealias CopyWindowSpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private static let copyWindowSpaces: CopyWindowSpaces? =
        symbol("SLSCopySpacesForWindows") ?? symbol("CGSCopySpacesForWindows")

    /// The Spaces a window is on, from the WindowServer. Accessibility lists some
    /// windows while they are on a Space not shown, so its list cannot say this.
    /// Empty for windows on every Space; nil when unavailable.
    static func spaces(ofWindow number: UInt32) -> [UInt64]? {
        guard let connection, let copyWindowSpaces,
            let list = copyWindowSpaces(connection(), 0x7, [NSNumber(value: number)] as CFArray)?
                .takeRetainedValue() as? [NSNumber]
        else { return nil }
        return list.map(\.uint64Value)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let skyLight, let pointer = dlsym(skyLight, name) else { return nil }
        return unsafeBitCast(pointer, to: T.self)
    }

    static var available: Bool { connection != nil && copySpaces != nil }

    /// By display UUID (the ids Kolom uses for displays); nil when unavailable.
    /// With "Displays have separate Spaces" off, every display reports the shared Space.
    static func current() -> [String: Display]? {
        guard let connection, let copySpaces,
            let list = copySpaces(connection())?.takeRetainedValue() as? [[String: Any]]
        else { return nil }
        var result: [String: Display] = [:]
        for entry in list {
            guard let id = entry["Display Identifier"] as? String,
                let space = entry["Current Space"] as? [String: Any],
                let current = (space["ManagedSpaceID"] as? NSNumber)?.uint64Value
            else { continue }
            let ordered = (entry["Spaces"] as? [[String: Any]] ?? []).compactMap {
                ($0["ManagedSpaceID"] as? NSNumber)?.uint64Value
            }
            result[id] = Display(
                current: current, ordered: ordered,
                fullScreen: (space["type"] as? NSNumber)?.intValue == fullScreenType)
        }
        // "Main" stands for every display when Spaces are shared.
        if let shared = result["Main"] {
            for screen in NSScreen.screens {
                if let id = uuid(screen), result[id] == nil { result[id] = shared }
            }
        }
        return result.isEmpty ? nil : result
    }

    /// In the form the strips use.
    static func shown() -> [String: SpaceStrips.Shown]? {
        current()?.mapValues { SpaceStrips.Shown(current: $0.current, ordered: $0.ordered) }
    }

    static func uuid(_ screen: NSScreen) -> String? {
        guard
            let number = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue()
        else { return nil }
        return CFUUIDCreateString(nil, uuid) as String
    }
}
