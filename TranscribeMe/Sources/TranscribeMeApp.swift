import SwiftUI
import AppKit

@main
struct TranscribeMeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Since we are using LSUIElement=1, we don't define a default WindowGroup.
        // The menu bar icon is our primary interaction point.
        Settings {
            SettingsView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    private var menuBarManager: MenuBarManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Setup Menu Bar
        menuBarManager = MenuBarManager()
        
        // Setup Hotkey
        setupHotkey()
        
        // Check configuration and set state ONLY if not already in an error state
        if AppState.shared.status != .hotkeyUnavailable {
            if !SettingsManager.shared.isConfigured {
                AppState.shared.transition(to: .unconfigured)
                // Auto-open settings on first launch when unconfigured
                menuBarManager?.showSettings()
            } else {
                AppState.shared.transition(to: .idle)
            }
        }
        
        // Ensure app doesn't show in Dock
        NSApp.setActivationPolicy(.accessory)
    }
    
    func setupHotkey() {
        HotkeyMonitor.shared.onHotKeyPress = {
            TranscriptionCoordinator.shared.toggleAction()
        }
        
        let success = HotkeyMonitor.shared.register()
        if !success {
            AppState.shared.transition(to: .hotkeyUnavailable, message: "Failed to register global hotkey Option+Space. Another app might be using it.")
        }
    }
}
