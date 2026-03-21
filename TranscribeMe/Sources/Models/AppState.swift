import SwiftUI
import Combine

enum AppStatus: String, Codable {
    case unconfigured = "UNCONFIGURED"
    case idle = "IDLE"
    case recording = "RECORDING"
    case finalizing = "FINALIZING"
    case transcribing = "TRANSCRIBING"
    case inserting = "INSERTING"
    case clipboardFallback = "CLIPBOARD_FALLBACK"
    case hotkeyUnavailable = "HOTKEY_UNAVAILABLE"
    case error = "ERROR"
}

class AppState: ObservableObject {
    @Published var status: AppStatus = .unconfigured
    @Published var errorMessage: String? = nil
    
    // Placeholder for other global states needed by the UI
    @Published var recordingDuration: TimeInterval = 0
    
    static let shared = AppState()
    
    private init() {}
    
    func transition(to newStatus: AppStatus, message: String? = nil) {
        if Thread.isMainThread {
            self.status = newStatus
            if let message = message {
                self.errorMessage = message
            } else if newStatus == .idle || newStatus == .recording || newStatus == .finalizing || newStatus == .transcribing || newStatus == .inserting {
                self.errorMessage = nil
            }
        } else {
            DispatchQueue.main.async {
                self.transition(to: newStatus, message: message)
            }
        }
    }
}
