import Foundation
import OSLog
import Cocoa
import Combine

class TranscriptionCoordinator: ObservableObject {
    static let shared = TranscriptionCoordinator()
    
    private let logger = Logger(subsystem: "com.transcribe-me", category: "TranscriptionCoordinator")
    private let appState: AppState
    private let recorder: AudioRecorder
    private let remoteProvider: TranscriptionProvider
    private let offlineProvider: TranscriptionProvider
    private let accessibility: AccessibilityService
    private let settings: SettingsManager
    
    private var provider: TranscriptionProvider {
        switch settings.providerKind {
        case .openAICompatible:
            return remoteProvider
        case .whisperCppOffline:
            return offlineProvider
        }
    }
    
    private var currentRecordingURL: URL?
    private var lastTranscript: String?
    private var isStartingRecording = false
    private var cancellables = Set<AnyCancellable>()
    
    init(appState: AppState = .shared,
         recorder: AudioRecorder = .shared,
         remoteProvider: TranscriptionProvider = RemoteWhisperProvider(),
         offlineProvider: TranscriptionProvider = WhisperCppProvider(),
         accessibility: AccessibilityService = .shared,
         settings: SettingsManager = .shared) {
        self.appState = appState
        self.recorder = recorder
        self.remoteProvider = remoteProvider
        self.offlineProvider = offlineProvider
        self.accessibility = accessibility
        self.settings = settings
        
        recorder.onAutoStop = { [weak self] in
            Task { await self?.handleStopRecording() }
        }
        
        // Observe settings changes to update configuration state
        settings.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                // Delay slightly to allow @Published properties to update
                DispatchQueue.main.async {
                    self?.validateConfiguration()
                }
            }
            .store(in: &cancellables)
    }
    
    func toggleAction() {
        switch appState.status {
        case .idle:
            startRecording()
        case .recording:
            Task { await handleStopRecording() }
        case .error:
            // Allow recovery from ERROR state via hotkey
            resetToReadyState()
        case .unconfigured:
            // Check if configured now
            resetToReadyState()
        default:
            logger.info("Ignoring hotkey in state: \(self.appState.status.rawValue)")
            break
        }
    }
    
    func startRecording() {
        guard appState.status == .idle && !isStartingRecording else { return }
        isStartingRecording = true
        
        Task {
            defer { isStartingRecording = false }
            do {
                currentRecordingURL = try await recorder.startRecording()
                appState.transition(to: .recording)
            } catch {
                appState.transition(to: .error, message: error.localizedDescription)
            }
        }
    }
    
    func handleStopRecording() async {
        guard appState.status == .recording else { return }
        
        appState.transition(to: .finalizing)
        
        do {
            let url = try await recorder.stopRecording()
            appState.transition(to: .transcribing)
            
            let transcript = try await provider.transcribe(audioURL: url)
            self.lastTranscript = transcript
            recorder.cleanup(url: url)
            self.currentRecordingURL = nil
            
            await performInsertion(transcript: transcript)
        } catch {
            logger.error("Stop/transcribe failed: \(error.localizedDescription)")
            appState.transition(to: .error, message: error.localizedDescription)
            if let url = currentRecordingURL {
                recorder.cleanup(url: url)
                self.currentRecordingURL = nil
            }
        }
    }
    
    @MainActor
    private func performInsertion(transcript: String) {
        appState.transition(to: .inserting)
        
        let result = accessibility.insertOrCopy(text: transcript)
        
        switch result {
        case .directInserted:
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(transcript, forType: .string)
            resetToReadyState()
        case .clipboardFallback(let reason):
            appState.transition(to: .clipboardFallback, message: "Direct insertion failed (\(reason)). Transcript copied to clipboard.")
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                if self.appState.status == .clipboardFallback {
                    self.resetToReadyState()
                }
            }
        case .failure(let error):
            appState.transition(to: .error, message: error)
        }
    }
    
    func resetToReadyState() {
        if settings.isConfigured {
            appState.transition(to: .idle)
        } else {
            appState.transition(to: .unconfigured)
        }
    }
    
    private func validateConfiguration() {
        if !settings.isConfigured {
            if appState.status == .idle || appState.status == .error || appState.status == .clipboardFallback {
                appState.transition(to: .unconfigured)
            }
        } else {
            if appState.status == .unconfigured {
                appState.transition(to: .idle)
            }
        }
    }
    
    func copyLastTranscript() {
        if let transcript = lastTranscript {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(transcript, forType: .string)
        }
    }
}
