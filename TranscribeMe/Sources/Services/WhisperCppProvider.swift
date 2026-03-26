import Foundation
import OSLog

protocol ProcessRunner {
    func run(executableURL: URL, arguments: [String]) async throws -> (terminationStatus: Int32, terminationReason: Process.TerminationReason, stderr: String?)
}

class DefaultProcessRunner: ProcessRunner {
    func run(executableURL: URL, arguments: [String]) async throws -> (terminationStatus: Int32, terminationReason: Process.TerminationReason, stderr: String?) {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        
        let errorPipe = Pipe()
        process.standardError = errorPipe
        
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { process in
                let errorData = try? errorPipe.fileHandleForReading.readToEnd()
                let errorString = errorData.flatMap { String(data: $0, encoding: .utf8) }
                continuation.resume(returning: (process.terminationStatus, process.terminationReason, errorString))
            }
            
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

class WhisperCppProvider: TranscriptionProvider {
    private let logger = Logger(subsystem: "com.transcribe-me", category: "WhisperCppProvider")
    private let settings: SettingsManager
    private let modelManager: OfflineModelManager
    private let processRunner: ProcessRunner
    private let helperURLOverride: URL?
    
    init(settings: SettingsManager = .shared, modelManager: OfflineModelManager = .shared, processRunner: ProcessRunner = DefaultProcessRunner(), helperURLOverride: URL? = nil) {
        self.settings = settings
        self.modelManager = modelManager
        self.processRunner = processRunner
        self.helperURLOverride = helperURLOverride
    }
    
    func transcribe(audioURL: URL) async throws -> String {
        // Authoritative fallback: persist fallback selection if needed before resolving URL
        await settings.performAuthoritativeOfflineFallback()
        
        guard let modelURL = settings.resolveEffectiveOfflineModelURL() else {
            logger.error("No valid model URL resolved.")
            throw TranscriptionError.modelNotFound
        }
        
        let isSecurityScoped = modelURL.startAccessingSecurityScopedResource()
        defer {
            if isSecurityScoped {
                modelURL.stopAccessingSecurityScopedResource()
            }
        }
        
        return try await runInference(audioURL: audioURL, modelURL: modelURL)
    }
    
    private func runInference(audioURL: URL, modelURL: URL) async throws -> String {
        let helperURL = helperURLOverride ?? Bundle.main.url(forResource: "whisper-cli", withExtension: nil)
        guard let helperURL = helperURL else {
            logger.error("whisper-cli helper not found in bundle")
            throw TranscriptionError.helperNotFound
        }
        
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }
        
        let outputFile = outputDir.appendingPathComponent("output") // whisper-cli adds .json
        
        // whisper-cli arguments (assumed based on KD-012, KD-034, KD-063)
        // typical whisper.cpp cli args: -m model -f audio -oj (output json) -of output_prefix
        let arguments = [
            "-m", modelURL.path,
            "-f", audioURL.path,
            "-oj",
            "-of", outputFile.path,
            "-l", settings.language == "auto" ? "auto" : settings.language
        ]
        
        logger.info("Running whisper-cli: \(arguments.joined(separator: " "))")
        
        var (status, reason, stderr) = try await processRunner.run(executableURL: helperURL, arguments: arguments)
        
        // Retry logic: if crash-like status (11), retry with -ng (no GPU)
        if status == 11 {
            logger.warning("whisper-cli failed with status 11 (potential GPU crash, reason: \(reason.rawValue)). Stderr: \(stderr ?? "none"). Retrying with CPU (-ng)...")
            var retryArguments = arguments
            retryArguments.append("-ng")
            (status, reason, stderr) = try await processRunner.run(executableURL: helperURL, arguments: retryArguments)
            
            if status == 0 {
                logger.info("whisper-cli CPU retry succeeded.")
            } else {
                logger.error("whisper-cli CPU retry failed with status \(status) (reason: \(reason.rawValue)). Stderr: \(stderr ?? "none").")
            }
        }
        
        if status == 0 {
            let jsonURL = outputFile.appendingPathExtension("json")
            do {
                let data = try Data(contentsOf: jsonURL)
                let decoder = JSONDecoder()
                let response = try decoder.decode(WhisperCppOutput.self, from: data)
                let text = response.transcription.map { $0.text }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                return text
            } catch {
                throw TranscriptionError.parseError
            }
        } else {
            throw TranscriptionError.inferenceFailed(status: status)
        }
    }
}

// whisper-cli output JSON structure
struct WhisperCppOutput: Codable {
    struct Segment: Codable {
        let text: String
    }
    let transcription: [Segment]
}
