import Foundation
import os.log

extension Logger {
    private static var subsystem = Bundle.main.bundleIdentifier ?? "com.transcribe-me.app"

    static let hotkey = Logger(subsystem: subsystem, category: "Hotkey")
    static let audio = Logger(subsystem: subsystem, category: "Audio")
    static let transcription = Logger(subsystem: subsystem, category: "Transcription")
    static let insertion = Logger(subsystem: subsystem, category: "Insertion")
    static let permissions = Logger(subsystem: subsystem, category: "Permissions")
    static let settings = Logger(subsystem: subsystem, category: "Settings")
    static let keychain = Logger(subsystem: subsystem, category: "Keychain")
}
