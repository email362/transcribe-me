import XCTest
import Combine
@testable import TranscribeMe

class MockTranscriptionProvider: TranscriptionProvider {
    var lastAudioURL: URL?
    var resultText = "mock transcript"
    var errorToThrow: Error?
    
    func transcribe(audioURL: URL) async throws -> String {
        lastAudioURL = audioURL
        if let error = errorToThrow { throw error }
        return resultText
    }
}

class MockAudioRecorder: AudioRecorder {
    var startRecordingCalled = false
    var stopRecordingCalled = false
    var mockURL = URL(fileURLWithPath: "/tmp/mock.wav")
    
    override func startRecording() async throws -> URL {
        startRecordingCalled = true
        return mockURL
    }
    
    override func stopRecording() async throws -> URL {
        stopRecordingCalled = true
        return mockURL
    }
    
    override func cleanup(url: URL) {}
}

@MainActor
final class TranscriptionCoordinatorTests: XCTestCase {
    var appState: AppState!
    var settings: SettingsManager!
    var recorder: MockAudioRecorder!
    var remoteProvider: MockTranscriptionProvider!
    var offlineProvider: MockTranscriptionProvider!
    var coordinator: TranscriptionCoordinator!
    
    override func setUp() {
        super.setUp()
        appState = AppState()
        let defaults = UserDefaults(suiteName: "TranscriptionCoordinatorTests")!
        defaults.removePersistentDomain(forName: "TranscriptionCoordinatorTests")
        settings = SettingsManager(defaults: defaults)
        recorder = MockAudioRecorder()
        remoteProvider = MockTranscriptionProvider()
        offlineProvider = MockTranscriptionProvider()
        
        coordinator = TranscriptionCoordinator(
            appState: appState,
            recorder: recorder,
            remoteProvider: remoteProvider,
            offlineProvider: offlineProvider,
            settings: settings
        )
    }
    
    func testProviderSelection() async {
        // Test remote provider selection
        settings.providerKind = .openAICompatible
        
        // Simulating the recording flow to trigger transcription
        appState.status = .recording
        await coordinator.handleStopRecording()
        
        XCTAssertNotNil(remoteProvider.lastAudioURL)
        XCTAssertNil(offlineProvider.lastAudioURL)
        
        // Reset and test offline provider selection
        remoteProvider.lastAudioURL = nil
        settings.providerKind = .whisperCppOffline
        
        appState.status = .recording
        await coordinator.handleStopRecording()
        
        XCTAssertNil(remoteProvider.lastAudioURL)
        XCTAssertNotNil(offlineProvider.lastAudioURL)
    }
    
    func testFailureWiring() async {
        settings.providerKind = .whisperCppOffline
        offlineProvider.errorToThrow = TranscriptionError.modelNotFound
        
        appState.status = .recording
        await coordinator.handleStopRecording()
        
        // Wait for task to finish transition if needed, though handleStopRecording is async
        // but it doesn't await the entire transcription inside the test if we're not careful.
        // Wait, handleStopRecording() is async and it does await transcription.
        
        XCTAssertEqual(appState.status, .error)
        XCTAssertTrue(appState.errorMessage?.contains("Offline model not found") ?? false)
    }
}
