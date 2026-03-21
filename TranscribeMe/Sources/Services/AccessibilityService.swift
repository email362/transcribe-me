import Cocoa
import ApplicationServices
import OSLog

enum InsertionResult {
    case directInserted
    case clipboardFallback(String)
    case failure(String)
}

class AccessibilityService {
    static let shared = AccessibilityService()
    private let logger = Logger(subsystem: "com.transcribe-me", category: "AccessibilityService")
    
    private init() {}
    
    func insertOrCopy(text: String) -> InsertionResult {
        // 1. Check if the process is trusted for accessibility
        if !AXIsProcessTrusted() {
            logger.warning("Accessibility permission not granted.")
            return fallbackToClipboard(text, reason: "Accessibility permission not granted.")
        }
        
        // 2. Get System-Wide Focused Element
        let systemWideElement = AXUIElementCreateSystemWide()
        var focusedElement: AnyObject?
        let focusedError = AXUIElementCopyAttributeValue(systemWideElement, kAXFocusedUIElementAttribute as CFString, &focusedElement)
        
        guard focusedError == .success, let element = focusedElement as! AXUIElement? else {
            logger.warning("Could not get focused UI element.")
            return fallbackToClipboard(text, reason: "No focused text field found.")
        }
        
        // 3. Read Role & Subrole
        var role: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
        let roleString = role as? String ?? ""
        
        var subrole: AnyObject?
        AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &subrole)
        let subroleString = subrole as? String ?? ""
        
        // Reject if AXRole is not an editable text-supporting role
        if roleString == kAXStaticTextRole {
            return fallbackToClipboard(text, reason: "Focused element is static text.")
        }
        
        // Secure field detection: check role or subrole
        if roleString == "AXSecureTextField" || subroleString == "AXSecureTextField" || subroleString == kAXSecureTextFieldSubrole as String {
            return fallbackToClipboard(text, reason: "Focused element is a secure text field.")
        }
        
        if roleString != kAXTextFieldRole && roleString != kAXTextAreaRole {
            // Some apps use custom roles but might still support value attribute, 
            // but we'll stick to the approved algorithm for MVP.
            return fallbackToClipboard(text, reason: "Focused element is not an editable text field (\(roleString)).")
        }
        
        // Read-Only & Enabled Check
        var isWritable: DarwinBoolean = false
        AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &isWritable)
        if !isWritable.boolValue {
            return fallbackToClipboard(text, reason: "Focused element is read-only.")
        }
        
        var isEnabled: AnyObject?
        let enabledError = AXUIElementCopyAttributeValue(element, kAXEnabledAttribute as CFString, &isEnabled)
        if enabledError == .success, let enabledNum = isEnabled as? NSNumber, !enabledNum.boolValue {
            return fallbackToClipboard(text, reason: "Focused element is disabled.")
        }
        
        // 4. Read kAXSelectedTextRangeAttribute
        var selectedRangeValue: AnyObject?
        let rangeError = AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &selectedRangeValue)
        
        guard rangeError == .success, let axValue = selectedRangeValue as! AXValue? else {
            return fallbackToClipboard(text, reason: "Could not determine cursor position.")
        }
        
        var selectedRange = CFRange()
        if !AXValueGetValue(axValue, .cfRange, &selectedRange) {
            return fallbackToClipboard(text, reason: "Invalid cursor position.")
        }
        
        // 5. Read kAXValueAttribute
        var currentValue: AnyObject?
        _ = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &currentValue)
        
        let currentString = currentValue as? String ?? ""
        
        // 6. Compute New Full String safely using UTF-16/NSString offsets
        let nsString = currentString as NSString
        
        // Validate range against current text length to avoid crashes (emoji/non-ASCII/stale ranges)
        let safeLocation = max(0, min(selectedRange.location, nsString.length))
        let safeLength = max(0, min(selectedRange.length, nsString.length - safeLocation))
        let safeRange = NSRange(location: safeLocation, length: safeLength)
        
        let newString = nsString.replacingCharacters(in: safeRange, with: text)
        
        // 7. Set kAXValueAttribute and kAXSelectedTextRangeAttribute
        let setValueStatus = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, newString as CFString)
        
        let newLocation = safeLocation + (text as NSString).length
        var newRange = CFRange(location: newLocation, length: 0)
        var setRangeStatus: AXError = .failure
        if let newRangeValue = AXValueCreate(.cfRange, &newRange) {
            setRangeStatus = AXUIElementSetAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, newRangeValue)
        }
        
        // Success criteria: BOTH must succeed
        guard setValueStatus == .success && setRangeStatus == .success else {
            return fallbackToClipboard(text, reason: "Failed to set value or range (Value: \(setValueStatus.rawValue), Range: \(setRangeStatus.rawValue)).")
        }
        
        // 8. Verification (Re-read and verify)
        var verifiedValue: AnyObject?
        let verifyError = AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &verifiedValue)
        let verifiedString = verifiedValue as? String ?? ""
        
        if verifyError != .success {
            return fallbackToClipboard(text, reason: "Verification failed: could not re-read value.")
        }
        
        let expectedLength = (newString as NSString).length
        let actualLength = (verifiedString as NSString).length
        // Use a small tolerance for normalization (e.g. \r\n vs \n)
        if abs(expectedLength - actualLength) > 1 {
            logger.warning("Verification mismatch: expected length \(expectedLength), got \(actualLength)")
            return fallbackToClipboard(text, reason: "Verification failed: text content mismatch.")
        }
        
        logger.info("Successfully inserted text via accessibility and verified.")
        return .directInserted
    }
    
    private func fallbackToClipboard(_ text: String, reason: String) -> InsertionResult {
        logger.info("Falling back to clipboard: \(reason)")
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        return .clipboardFallback(reason)
    }
}
