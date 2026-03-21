import Foundation
import Carbon
import OSLog

class HotkeyMonitor {
    static let shared = HotkeyMonitor()
    
    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var isRegistered = false
    
    var onHotKeyPress: (() -> Void)?
    
    private let logger = Logger(subsystem: "com.transcribe-me", category: "HotkeyMonitor")
    
    private init() {}
    
    func register(forceFail: Bool = false) -> Bool {
        if isRegistered {
            logger.info("Hotkey already registered, skipping.")
            return true
        }

        if forceFail {
            logger.error("Forced hotkey registration failure for testing.")
            return false
        }
        
        // 1. Define hotkey: Option + Space
        // kVK_Space = 49
        // optionKey = 0x0800 (2048)
        let hotKeyID = EventHotKeyID(signature: OSType(0x544D484B), id: 1) // 'TMHK'
        
        var eventSpec = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        
        // Install event handler once if not already installed
        if eventHandlerRef == nil {
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { (nextHandler, event, userData) -> OSStatus in
                    guard let event = event else { return OSStatus(eventNotHandledErr) }
                    
                    var hotKeyID = EventHotKeyID()
                    let status = GetEventParameter(
                        event,
                        EventParamName(kEventParamDirectObject),
                        EventParamType(typeEventHotKeyID),
                        nil,
                        MemoryLayout<EventHotKeyID>.size,
                        nil,
                        &hotKeyID
                    )
                    
                    if status == noErr && hotKeyID.signature == OSType(0x544D484B) && hotKeyID.id == 1 {
                        DispatchQueue.main.async {
                            HotkeyMonitor.shared.onHotKeyPress?()
                        }
                        return noErr
                    }
                    
                    return CallNextEventHandler(nextHandler, event)
                },
                1,
                &eventSpec,
                nil,
                &eventHandlerRef
            )
            
            if status != noErr {
                logger.error("Failed to install event handler: \(status)")
                return false
            }
        }
        
        let registerStatus = RegisterEventHotKey(
            UInt32(kVK_Space),
            UInt32(optionKey),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        
        if registerStatus != noErr {
            logger.error("Failed to register hotkey: \(registerStatus)")
            // Don't remove event handler here as it might be used for other things or re-tried
            return false
        }
        
        isRegistered = true
        logger.info("Hotkey Option+Space registered successfully.")
        return true
    }
    
    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        if let ref = eventHandlerRef {
            RemoveEventHandler(ref)
            eventHandlerRef = nil
        }
        isRegistered = false
    }
}
