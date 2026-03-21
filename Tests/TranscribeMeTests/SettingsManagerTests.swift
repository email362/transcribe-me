import XCTest
@testable import TranscribeMe

class MockKeychain: KeychainProtocol {
    var apiKey: String?
    func saveApiKey(_ key: String) throws { apiKey = key }
    func getApiKey() -> String? { return apiKey }
    func deleteApiKey() throws { apiKey = nil }
}

final class SettingsManagerTests: XCTestCase {
    var defaults: UserDefaults!
    var keychain: MockKeychain!
    var manager: SettingsManager!
    
    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "SettingsManagerTests")!
        defaults.removePersistentDomain(forName: "SettingsManagerTests")
        keychain = MockKeychain()
        manager = SettingsManager(defaults: defaults, keychain: keychain)
    }
    
    func testInitialDefaults() {
        XCTAssertEqual(manager.providerKind, "openAICompatible")
        XCTAssertEqual(manager.baseURL, "https://api.openai.com/v1")
        XCTAssertEqual(manager.selectedPresetModel, "gpt-4o-mini-transcribe")
        XCTAssertFalse(manager.customModelEnabled)
    }
    
    func testEffectiveModel() {
        manager.selectedPresetModel = "preset-1"
        XCTAssertEqual(manager.effectiveModel, "preset-1")
        
        manager.customModelEnabled = true
        manager.customModelName = "custom-1"
        XCTAssertEqual(manager.effectiveModel, "custom-1")
        
        manager.customModelName = ""
        XCTAssertEqual(manager.effectiveModel, "preset-1")
    }
    
    func testIsConfigured() {
        // Initially not configured (no API key)
        XCTAssertFalse(manager.isConfigured)
        
        keychain.apiKey = "test-key"
        XCTAssertTrue(manager.isConfigured)
        
        manager.baseURL = "http://api.openai.com" // non-https
        XCTAssertFalse(manager.isConfigured)
        
        manager.baseURL = "https://api.openai.com"
        XCTAssertTrue(manager.isConfigured)
    }
}
