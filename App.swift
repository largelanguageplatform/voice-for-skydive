import AVFoundation
import Carbon
import SwiftUI

@main
struct LlynxApp: App {
    @NSApplicationDelegateAdaptor private var windows: Windows

    // The scene is here for the standard menus, so that paste works. Windows makes the windows.
    var body: some Scene {
        Settings { EmptyView() }.commands {
            CommandGroup(replacing: .appSettings) { Button("Setup…", action: windows.openSetup).keyboardShortcut(",") }
        }
    }
}

@MainActor
final class Windows: NSObject, NSApplicationDelegate {
    private let reader = Reader(key: Keychain.load())
    private lazy var widget = WidgetPanel(WidgetView(reader: reader, toggle: toggle, openSetup: openSetup))
    private lazy var setup = {
        let window = NSWindow(contentViewController: NSHostingController(rootView: SetupView(reader: reader, toggle: toggle)))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Llynx for Skydive"
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }()

    func applicationDidFinishLaunching(_: Notification) {
        widget.orderFrontRegardless()
        if !Shortcut.register(toggle) { reader.note("\(Shortcut.label) could not be set up.") }
        if reader.key.isEmpty || AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { openSetup() }
    }
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openSetup()
        return false
    }

    func openSetup() {
        NSApp.activate()
        setup.makeKeyAndOrderFront(nil)
    }
    private func toggle() {
        if reader.key.isEmpty { openSetup() } else { reader.toggle() }
    }
}

// One shortcut that works in every app. It needs no permission.
enum Shortcut {
    static let label = "⌃⌥L"
    private static var action: (() -> Void)?

    static func register(_ action: @escaping () -> Void) -> Bool {
        self.action = action
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)), key: EventHotKeyRef?
        return InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in Shortcut.action?(); return noErr }, 1, &pressed, nil, nil) == noErr
            && RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }
}
