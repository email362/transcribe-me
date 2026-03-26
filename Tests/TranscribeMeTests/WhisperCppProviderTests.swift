import XCTest
@testable import TranscribeMe

final class MockProcessRunner: ProcessRunner {
    var lastExecutableURL: URL?
    var lastArguments: [String]?
    var returnValues: [(terminationStatus: Int32, terminationReason: Process.TerminationReason, stderr: String?)] = [(0, .exit, nil)]
    var callCount = 0
    var shouldCreateMockOutputFile = false
    var mockOutputJSON: String = ""
    
    func run(executableURL: URL, arguments: [String]) async throws -> (terminationStatus: Int32, terminationReason: Process.TerminationReason, stderr: String?) {
        lastExecutableURL = executableURL
        lastArguments = arguments
        
        let returnValue = returnValues[min(callCount, returnValues.count - 1)]
        callCount += 1
        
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
        
        mockRunner.returnValues = [(0, .exit, nil)]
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
        
        mockRunner.returnValues = [(1, .exit, nil)] // status 1
        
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
        // ... (rest of the file)
    }
    
    func testRetryWithNgAfterStatus11() async throws {
        let modelPath = "/tmp/fake-model-retry.bin"
        try? "test".data(using: .utf8)?.write(to: URL(fileURLWithPath: modelPath))
        defer { try? FileManager.default.removeItem(at: URL(fileURLWithPath: modelPath)) }
        
        settings.offlineCustomModelEnabled = true
        settings.offlineCustomModelPath = modelPath
        
        let fakeHelper = URL(fileURLWithPath: "/tmp/whisper-cli")
        provider = WhisperCppProvider(settings: settings, processRunner: mockRunner, helperURLOverride: fakeHelper)
        
        // Mock a failure (11) then a success (0)
        mockRunner.returnValues = [
            (11, .exit, "GPU OOM"),
            (0, .exit, nil)
        ]
        mockRunner.shouldCreateMockOutputFile = true
        mockRunner.mockOutputJSON = "{\"transcription\":[{\"text\":\"Retry worked\"}]}"
        
        let result = try await provider.transcribe(audioURL: URL(fileURLWithPath: "/tmp/input.wav"))
        
        XCTAssertEqual(result, "Retry worked")
        XCTAssertEqual(mockRunner.callCount, 2, "Should have retried exactly once")
        XCTAssertTrue(mockRunner.lastArguments?.contains("-ng") ?? false, "Second call should have included -ng")
    }
    
    func testNoRetryForNormalFailure() async throws {
        let modelPath = "/tmp/fake-model-no-retry.bin"
        try? "test".data(using: .utf8)?.write(to: URL(fileURLWithPath: modelPath))
        defer { try? FileManager.default.removeItem(at: URL(fileURLWithPath: modelPath)) }
        
        settings.offlineCustomModelEnabled = true
        settings.offlineCustomModelPath = modelPath
        
        let fakeHelper = URL(fileURLWithPath: "/tmp/whisper-cli")
        provider = WhisperCppProvider(settings: settings, processRunner: mockRunner, helperURLOverride: fakeHelper)
        
        // Mock a failure (1) which shouldn't trigger retry
        mockRunner.returnValues = [(1, .exit, nil)]
        
        do {
            _ = try await provider.transcribe(audioURL: URL(fileURLWithPath: "/tmp/input.wav"))
            XCTFail("Should have thrown error")
        } catch {
            XCTAssertEqual(mockRunner.callCount, 1, "Should NOT have retried for status 1")
        }
    }
    
    func testNoRetryOnSuccess() async throws {
        let modelPath = "/tmp/fake-model-success.bin"
        try? "test".data(using: .utf8)?.write(to: URL(fileURLWithPath: modelPath))
        defer { try? FileManager.default.removeItem(at: URL(fileURLWithPath: modelPath)) }
        
        settings.offlineCustomModelEnabled = true
        settings.offlineCustomModelPath = modelPath
        
        let fakeHelper = URL(fileURLWithPath: "/tmp/whisper-cli")
        provider = WhisperCppProvider(settings: settings, processRunner: mockRunner, helperURLOverride: fakeHelper)
        
        mockRunner.returnValues = [(0, .exit, nil)]
        mockRunner.shouldCreateMockOutputFile = true
        mockRunner.mockOutputJSON = "{\"transcription\":[{\"text\":\"Success first time\"}]}"
        
        _ = try await provider.transcribe(audioURL: URL(fileURLWithPath: "/tmp/input.wav"))
        
        XCTAssertEqual(mockRunner.callCount, 1, "Should NOT have retried on success")
        XCTAssertFalse(mockRunner.lastArguments?.contains("-ng") ?? true, "Should NOT have added -ng on success")
    }
}
