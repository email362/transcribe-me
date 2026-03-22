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
        // KD-018: Fresh installs default to offline mode
        XCTAssertEqual(manager.providerKind, .whisperCppOffline)
        XCTAssertEqual(manager.offlineSelectedModelID, "tiny")
    }
    
    func testPreserveExistingRemoteConfig() {
        // KD-018: Existing users with remote config should preserve it.
        // Create a new instance of defaults for this test
        let existingDefaults = UserDefaults(suiteName: "ExistingUserTest")!
        existingDefaults.removePersistentDomain(forName: "ExistingUserTest")
        
        // Simulating an existing user who had baseURL set but maybe not providerKind (older version)
        // or just existing baseURL.
        existingDefaults.set("https://api.example.com", forKey: "baseURL")
        
        let existingManager = SettingsManager(defaults: existingDefaults, keychain: keychain)
        XCTAssertEqual(existingManager.providerKind, .openAICompatible, "Existing user with baseURL should stay on remote provider")
        XCTAssertEqual(existingManager.baseURL, "https://api.example.com")
    }
    
    func testEffectiveModel() {
        manager.providerKind = .openAICompatible
        manager.selectedPresetModel = "preset-1"
        XCTAssertEqual(manager.effectiveModel, "preset-1")
        
        manager.customModelEnabled = true
        manager.customModelName = "custom-1"
        XCTAssertEqual(manager.effectiveModel, "custom-1")
        
        manager.customModelName = ""
        XCTAssertEqual(manager.effectiveModel, "preset-1")
    }
    
    func testIsConfiguredRemote() {
        manager.providerKind = .openAICompatible
        // Initially not configured (no API key)
        XCTAssertFalse(manager.isConfigured)
        
        keychain.apiKey = "test-key"
        XCTAssertTrue(manager.isConfigured)
        
        manager.baseURL = "http://api.openai.com" // non-https
        XCTAssertFalse(manager.isConfigured)
        
        manager.baseURL = "https://api.openai.com"
        XCTAssertTrue(manager.isConfigured)
        
        // KD-034: Remote URL validation should require both https scheme and non-empty host
        manager.baseURL = "https://"
        XCTAssertFalse(manager.isConfigured, "Empty host should not be valid")
        
        manager.baseURL = "https:///api"
        XCTAssertFalse(manager.isConfigured, "Empty host with path should not be valid")
    }
    
    func testIsConfiguredOffline() async {
        manager.providerKind = .whisperCppOffline
        // In test environment, bundled "tiny" may not be resolvable via Bundle.main.
        // isConfigured should reflect whether the model actually resolves.
        let tinyExists = OfflineModelManager.shared.getModelURL(for: "tiny") != nil
        XCTAssertEqual(manager.isConfigured, tinyExists)
        
        // Use a non-existent ID
        manager.offlineSelectedModelID = "invalid-id"
        
        // isConfigured should reflect the effective resolved model (which is tiny)
        XCTAssertEqual(manager.isConfigured, tinyExists)
        
        // Authoritative fallback: should update offlineSelectedModelID
        await manager.performAuthoritativeOfflineFallback()
        XCTAssertEqual(manager.offlineSelectedModelID, "tiny")
    }
    
    func testOfflineFallback() async {
        manager.providerKind = .whisperCppOffline
        manager.offlineSelectedModelID = "non-existent-model"
        
        // At initialization, validateOfflineModel is called
        // Since this model doesn't exist, it should have a warning
        manager.validateOfflineModel()
        XCTAssertNotNil(manager.offlineFallbackWarning)
        XCTAssertTrue(manager.offlineFallbackWarning?.contains("Falling back") ?? false)
        
        // Authoritative fallback: resolving should update the selected ID
        await manager.performAuthoritativeOfflineFallback()
        XCTAssertEqual(manager.offlineSelectedModelID, "tiny")
    }
    
    func testCustomModelSelection() {
        let testPath = "/tmp/fake-model.bin"
        let testURL = URL(fileURLWithPath: testPath)
        
        manager.setOfflineCustomModel(url: testURL)
        XCTAssertTrue(manager.offlineCustomModelEnabled)
        XCTAssertFalse(manager.customModelEnabled) // Should be independent
        XCTAssertEqual(manager.offlineCustomModelPath, testPath)
        
        // bookmark logic might not work in unit tests (macOS sandbox), 
        // but it should at least fall back to path if the file exists.
        // Let's create a dummy file.
        try? "test".data(using: .utf8)?.write(to: testURL)
        defer { try? FileManager.default.removeItem(at: testURL) }
        
        XCTAssertEqual(manager.resolveEffectiveOfflineModelURL()?.path, testPath)
        
        // isConfigured should be true when the custom model path exists
        manager.providerKind = .whisperCppOffline
        XCTAssertTrue(manager.isConfigured)
    }
    
    func testToggleIndependence() {
        manager.customModelEnabled = true
        manager.offlineCustomModelEnabled = false
        
        XCTAssertTrue(manager.customModelEnabled)
        XCTAssertFalse(manager.offlineCustomModelEnabled)
        
        manager.offlineCustomModelEnabled = true
        manager.customModelEnabled = false
        
        XCTAssertFalse(manager.customModelEnabled)
        XCTAssertTrue(manager.offlineCustomModelEnabled)
    }
}
