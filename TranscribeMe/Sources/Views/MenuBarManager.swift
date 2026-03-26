import AppKit
import SwiftUI
import Combine

class MenuBarManager: NSObject {
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    
    override init() {
        super.init()
        setupStatusItem()
        observeAppState()
    }
    
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "Transcribe-Me")
            button.action = #selector(handleStatusItemAction)
            button.target = self
        }
        
        updateMenu()
    }
    
    private func observeAppState() {
        AppState.shared.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] status in
                self?.updateIcon(for: status)
                self?.updateMenu()
            }
            .store(in: &cancellables)
    }
    
    private func updateIcon(for status: AppStatus) {
        guard let button = statusItem.button else { return }
        
        let imageName: String
        switch status {
        case .unconfigured: imageName = "gearshape"
        case .idle: imageName = "waveform"
        case .recording: imageName = "record.circle.fill"
        case .finalizing: imageName = "hourglass"
        case .transcribing: imageName = "arrow.clockwise.icloud"
        case .inserting: imageName = "pencil.tip"
        case .clipboardFallback: imageName = "clipboard"
        case .hotkeyUnavailable: imageName = "exclamationmark.triangle"
        case .error: imageName = "exclamationmark.circle"
        }
        
        button.image = NSImage(systemSymbolName: imageName, accessibilityDescription: "Transcribe-Me: \(status.rawValue)")
    }
    
    private func updateMenu() {
        let menu = NSMenu()
        
        let statusItemMenu = NSMenuItem(title: "Status: \(AppState.shared.status.rawValue)", action: nil, keyEquivalent: "")
        statusItemMenu.isEnabled = false
        menu.addItem(statusItemMenu)
        
        if let errorMessage = AppState.shared.errorMessage {
            let errorItem = NSMenuItem(title: errorMessage, action: nil, keyEquivalent: "")
            errorItem.isEnabled = false
            menu.addItem(errorItem)
        }
        
        menu.addItem(NSMenuItem.separator())
        
        if AppState.shared.status == .hotkeyUnavailable {
            let retryHotkeyItem = NSMenuItem(title: "Retry Hotkey Registration", action: #selector(retryHotkey), keyEquivalent: "")
            retryHotkeyItem.target = self
            menu.addItem(retryHotkeyItem)
        }
        
        if AppState.shared.status == .error {
            let resetItem = NSMenuItem(title: "Reset to Idle State", action: #selector(resetState), keyEquivalent: "")
            resetItem.target = self
            menu.addItem(resetItem)
        }
        
        let copyLastItem = NSMenuItem(title: "Copy Last Transcript", action: #selector(copyLastTranscript), keyEquivalent: "")
        copyLastItem.target = self
        menu.addItem(copyLastItem)

        menu.addItem(NSMenuItem.separator())
        
        let settingsItem = NSMenuItem(title: "Settings...", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        
        menu.addItem(NSMenuItem.separator())
        
        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)
        
        self.statusItem.menu = menu
    }
    
    @objc func retryHotkey() {
        let success = HotkeyMonitor.shared.register()
        if success {
            if SettingsManager.shared.isConfigured {
                AppState.shared.transition(to: .idle)
            } else {
                AppState.shared.transition(to: .unconfigured)
            }
        }
    }
    
    @objc func resetState() {
        if SettingsManager.shared.isConfigured {
            AppState.shared.transition(to: .idle)
        } else {
            AppState.shared.transition(to: .unconfigured)
        }
    }
    
    @objc func copyLastTranscript() {
        TranscriptionCoordinator.shared.copyLastTranscript()
    }
    
    @objc func handleStatusItemAction() {
        // If unconfigured, show settings immediately
        if AppState.shared.status == .unconfigured {
            showSettings()
        }
    }
    
    @objc func showSettings() {
        if settingsWindow == nil {
            let settingsView = SettingsView()
            let hostingController = NSHostingController(rootView: settingsView)
            
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 580),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.center()
            window.title = "Transcribe-Me Settings"
            window.contentViewController = hostingController
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
