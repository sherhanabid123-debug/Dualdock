# DualDock

DualDock is a lightweight native macOS menu bar app that adds an independent secondary Dock to an external display while leaving the built-in macOS Dock untouched on your primary screen.

## Download and Install

You can install DualDock directly without cloning or building the project:

1. Download `DualDock-1.0.1.dmg` (or `DualDock-1.0.1.zip`) from the [Releases](https://github.com/sherhanabid123-debug/Dualdock/releases/latest) page.
2. Open the disk image and drag **DualDock.app** into **Applications**.
3. Open **DualDock** from Applications or Spotlight (`Cmd + Space`).

Because this release is ad-hoc signed rather than notarized with an Apple Developer ID certificate, macOS Gatekeeper may block it on first launch. If prompted, open **System Settings > Privacy & Security** and click **Open Anyway**, or run:

```bash
xattr -cr /Applications/DualDock.app
```

DualDock runs as a menu bar utility (`LSUIElement = YES`), so look for the dual-display icon in the top-right menu bar after launching.

## Requirements

- macOS 15.0 or later (uses `NSGlassEffectView` on macOS 26+ with `NSVisualEffectView` fallback)
- Apple Silicon (`arm64`)
- Xcode 26+ / macOS 26+ SDK if building from source

## Building from Source

Clone the repository and build with Xcode or `xcodebuild`:

```bash
git clone https://github.com/sherhanabid123-debug/Dualdock.git
cd Dualdock
xcodebuild -project DualDock.xcodeproj -scheme DualDock -configuration Release -destination 'platform=macOS,arch=arm64' build
```

You can also open `DualDock.xcodeproj` directly in Xcode and run the `DualDock` scheme (`Cmd+R`). If you modify `project.yml`, regenerate the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
```

To copy the built Release app to `/Applications`:

```bash
cp -R ~/Library/Developer/Xcode/DerivedData/DualDock-*/Build/Products/Release/DualDock.app /Applications/
open /Applications/DualDock.app
```

DualDock runs as a menu bar utility (`LSUIElement = YES`), so look for the dual-display icon in the menu bar after launching.

## Modes and Usage

DualDock supports two independent modes:

- **Mirror Native Dock**: Reads `~/Library/Preferences/com.apple.dock.plist` (falling back to `UserDefaults(suiteName: "com.apple.dock")`) in read-only mode to match the pinned apps in your primary Dock. Changes to the native Dock are watched passively via a `DispatchSource` file monitor, and a manual refresh option is also available.
- **Custom Dock**: Lets you maintain a separate set of apps for your external monitor. You can add apps via the installed-app picker, browse for `.app` bundles, drag apps directly from Finder onto the Dock or Settings list, reorder items by dragging, and switch between Mirror and Custom modes without losing your custom layout.

Custom items are saved immediately to `UserDefaults` with an atomic JSON backup at `~/Library/Application Support/DualDock/custom-dock.json`.

### Controls

- **Left-click** an icon to launch, activate, or reopen the app.
- **Right-click** an icon for `Open`, `Show in Finder`, `Hide`/`Show`, `Quit`, `Keep in Dock`, or `Remove from Dock` (Custom mode only).
- **Right-click** the Dock background or divider for quick toggles (`Magnification`, `Dock Size`, `Position on Screen`, `Dock Mode`, and `Settings`).

## Display and Power Behaviour

- External displays are tracked by stable `CGDisplayCreateUUIDFromDisplayID` identifiers and support arbitrary screen arrangements, negative coordinates, and mixed Retina / non-Retina scaling.
- When the target external monitor is disconnected, DualDock tears down its `NSPanel`, SwiftUI hosting view, glass surfaces, icon cache, and workspace/plist observers (`enterDormantState`), keeping only display-change notifications active until a monitor reconnects.
- Auto-hide uses a thin edge-tracking `NSPanel` (`NSTrackingArea`) rather than global cursor polling, and fullscreen suppression inspects public `CGWindowListCopyWindowInfo` bounds/layer metadata on Space and app-activation notifications.

## Permissions and Sandbox Notes

DualDock does not require Accessibility, Screen Recording, Input Monitoring, Full Disk Access, or administrator privileges, and makes no network requests.

App Sandbox is disabled (`ENABLE_APP_SANDBOX = NO` with Hardened Runtime enabled) because reading `com.apple.dock.plist` directly in Mirror mode and calling `NSRunningApplication.terminate()` on other apps from the contextual menu are restricted inside an App Sandbox container.

## Project Layout

```text
DualDock/
├── App/          App entry point, menu bar item, and settings window management
├── Core/         Display tracking, Dock window controller, managers, and observers
├── Models/       Dock items, modes, positions, and display metadata
├── Settings/     SwiftUI settings tabs
├── Utilities/    OSLog wrapper and magnification curve math
├── Views/        Dock UI, glass backdrop, icon rendering, and app picker
├── Resources/    Info.plist and asset catalog
└── Tests/        XCTest unit suite
```

## Running Tests

```bash
xcodebuild -project DualDock.xcodeproj -scheme DualDock -configuration Debug -destination 'platform=macOS,arch=arm64' test
```

## License

MIT — see [LICENSE](LICENSE).
