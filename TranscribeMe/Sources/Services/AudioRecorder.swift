import Foundation
import AVFoundation
import OSLog

class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    static let shared = AudioRecorder()
    
    private var recorder: AVAudioRecorder?
    private var recordingTimer: Timer?
    private let maxDuration: TimeInterval = 120
    private let logger = Logger(subsystem: "com.transcribe-me", category: "AudioRecorder")
    
    var onAutoStop: (() -> Void)?
    
    private var stopContinuation: CheckedContinuation<URL, Error>?
    
    init(recordingsDirectoryOverride: URL? = nil) {
        super.init()
    }
    
    private var recordingsDirectory: URL {
        let paths = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
        let recordingsPath = paths[0].appendingPathComponent("recordings", isDirectory: true)
        if !FileManager.default.fileExists(atPath: recordingsPath.path) {
            try? FileManager.default.createDirectory(at: recordingsPath, withIntermediateDirectories: true)
        }
        return recordingsPath
    }
    
    func startRecording() async throws -> URL {
        let hasAccess = await AVCaptureDevice.requestAccess(for: .audio)
        guard hasAccess else {
            logger.error("Microphone access denied.")
            throw AudioRecorderError.microphoneAccessDenied
        }
        
        let audioSession = AVAudioApplication.shared.recordPermission
        if audioSession == .denied {
            logger.error("Microphone access denied via AVAudioApplication.")
            throw AudioRecorderError.microphoneAccessDenied
        }
        
        let filename = "recording-\(UUID().uuidString).wav"
        let audioURL = recordingsDirectory.appendingPathComponent(filename)
        
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000.0,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false
        ]
        
        do {
            let newRecorder = try AVAudioRecorder(url: audioURL, settings: settings)
            newRecorder.delegate = self
            
            guard newRecorder.record() else {
                logger.error("Failed to start recording (record() returned false)")
                throw AudioRecorderError.failedToStart
            }
            
            self.recorder = newRecorder
            logger.info("Started recording to \(audioURL.path)")
            
            // Start 120s timer
            DispatchQueue.main.async {
                self.recordingTimer = Timer.scheduledTimer(withTimeInterval: self.maxDuration, repeats: false) { [weak self] _ in
                    self?.logger.info("Max duration reached, auto-stopping.")
                    self?.onAutoStop?()
                }
            }
            
            return audioURL
        } catch {
            logger.error("Failed to start recording: \(error.localizedDescription)")
            throw error
        }
    }
    
    func stopRecording() async throws -> URL {
        recordingTimer?.invalidate()
        recordingTimer = nil
        
        guard let currentRecorder = recorder, currentRecorder.isRecording else {
            logger.error("Stop requested but recorder is not active.")
            throw AudioRecorderError.notRecording
        }
        
        return try await withCheckedThrowingContinuation { continuation in
            self.stopContinuation = continuation
            currentRecorder.stop()
            logger.info("Requested recording stop. Awaiting finalization...")
        }
    }
    
    // MARK: - AVAudioRecorderDelegate
    
    func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {
        logger.info("AVAudioRecorder finished recording. Success: \(flag)")
        
        let url = recorder.url
        let continuation = self.stopContinuation
        self.stopContinuation = nil
        self.recorder = nil
        
        if flag {
            continuation?.resume(returning: url)
        } else {
            logger.error("AVAudioRecorder failed to finalize recording.")
            continuation?.resume(throwing: AudioRecorderError.recordingFailed)
        }
    }
    
    func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: Error?) {
        if let error = error {
            logger.error("Audio recording encode error: \(error.localizedDescription)")
        }
    }
    
    func cleanup(url: URL) {
        do {
            if FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
                logger.info("Cleaned up recording file at \(url.path)")
            }
        } catch {
            logger.error("Failed to cleanup recording file: \(error.localizedDescription)")
        }
    }
}

enum AudioRecorderError: Error, LocalizedError {
    case microphoneAccessDenied
    case failedToStart
    case notRecording
    case recordingFailed
    
    var errorDescription: String? {
        switch self {
        case .microphoneAccessDenied:
            return "Microphone access is denied. Please enable it in System Settings."
        case .failedToStart:
            return "Failed to start audio recording."
        case .notRecording:
            return "No recording in progress."
        case .recordingFailed:
            return "Audio recording failed to finalize."
        }
    }
}
