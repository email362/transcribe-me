import XCTest
@testable import TranscribeMe

final class MockProcessRunner: ProcessRunner {
    var lastExecutableURL: URL?
    var lastArguments: [String]?
    var returnValue: (terminationStatus: Int32, outputData: Data?) = (0, nil)
    var shouldCreateMockOutputFile = false
    var mockOutputJSON: String = ""
    
    func run(executableURL: URL, arguments: [String]) async throws -> (terminationStatus: Int32, outputData: Data?) {
        lastExecutableURL = executableURL
        lastArguments = arguments
        
        if shouldCreateMockOutputFile, let ofIdx = arguments.firstIndex(of: "-of") {
            let outputPrefix = arguments[ofIdx + 1]
            let jsonURL = URL(fileURLWithPath: outputPrefix).appendingPathExtension("json")
            try mockOutputJSON.data(using: .utf8)?.write(to: jsonURL)
        }
        
        return returnValue
    }
}

final class WhisperCppProviderTests: XCTestCase {
    var provider: WhisperCppProvider!
    var settings: SettingsManager!
    var defaults: UserDefaults!
    var mockRunner: MockProcessRunner!
    
    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "WhisperCppProviderTests")!
        defaults.removePersistentDomain(forName: "WhisperCppProviderTests")
        settings = SettingsManager(defaults: defaults)
        mockRunner = MockProcessRunner()
        provider = WhisperCppProvider(settings: settings, processRunner: mockRunner)
    }
    
    func testArgumentsPassedCorrectly() async throws {
        let modelPath = "/tmp/fake-model.bin"
        try? "test".data(using: .utf8)?.write(to: URL(fileURLWithPath: modelPath))
        defer { try? FileManager.default.removeItem(at: URL(fileURLWithPath: modelPath)) }
        
        settings.offlineCustomModelEnabled = true
        settings.offlineCustomModelPath = modelPath
        settings.language = "fr"
        
        let audioURL = URL(fileURLWithPath: "/tmp/input.wav")
        let fakeHelper = URL(fileURLWithPath: "/tmp/whisper-cli")
        provider = WhisperCppProvider(settings: settings, processRunner: mockRunner, helperURLOverride: fakeHelper)
        
        mockRunner.returnValue = (0, nil)
        mockRunner.shouldCreateMockOutputFile = true
        mockRunner.mockOutputJSON = "{\"transcription\":[{\"text\":\"Bonjour le monde\"}]}"
        
        let result = try await provider.transcribe(audioURL: audioURL)
        
        XCTAssertEqual(result, "Bonjour le monde")
        XCTAssertEqual(mockRunner.lastExecutableURL, fakeHelper)
        
        // Verify arguments
        guard let args = mockRunner.lastArguments else {
            XCTFail("Arguments were nil")
            return
        }
        XCTAssertTrue(args.contains("-f"))
        XCTAssertTrue(args.contains(audioURL.path))
        XCTAssertTrue(args.contains("-l"))
        XCTAssertTrue(args.contains("fr"))
    }
    
    func testInferenceFailure() async throws {
        let modelPath = "/tmp/fake-model.bin"
        try? "test".data(using: .utf8)?.write(to: URL(fileURLWithPath: modelPath))
        defer { try? FileManager.default.removeItem(at: URL(fileURLWithPath: modelPath)) }
        
        settings.offlineCustomModelEnabled = true
        settings.offlineCustomModelPath = modelPath
        
        let fakeHelper = URL(fileURLWithPath: "/tmp/whisper-cli")
        provider = WhisperCppProvider(settings: settings, processRunner: mockRunner, helperURLOverride: fakeHelper)
        
        mockRunner.returnValue = (1, nil) // status 1
        
        do {
            _ = try await provider.transcribe(audioURL: URL(fileURLWithPath: "/tmp/input.wav"))
            XCTFail("Should have thrown error")
        } catch let error as TranscriptionError {
            // Check status code in error message
            XCTAssertTrue(error.localizedDescription.contains("1"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
    
    func testAuthoritativeFallbackToTiny() async throws {
        // Simulating a state where a model is selected but missing.
        settings.offlineSelectedModelID = "medium"
        settings.offlineCustomModelEnabled = false
        
        // Ensure "medium" is NOT available in OfflineModelManager.shared.verifiedModelIDs
        // For testing purposes, we can use a fresh OfflineModelManager if we could.
        // Actually, let's just use the shared one and restore it? No, better use dependency injection.
        let modelManager = OfflineModelManager()
        modelManager.verifiedModelIDs.remove("medium")
        
        provider = WhisperCppProvider(settings: settings, modelManager: modelManager, processRunner: mockRunner)
        
        // This should trigger the fallback. transcribe() calls performAuthoritativeOfflineFallback.
        // We expect it to throw modelNotFound if tiny also doesn't exist, but it should still update the ID.
        _ = try? await provider.transcribe(audioURL: URL(fileURLWithPath: "/tmp/input.wav"))
        
        XCTAssertEqual(settings.offlineSelectedModelID, "tiny", "Should have fallen back to 'tiny'")
    }
}
