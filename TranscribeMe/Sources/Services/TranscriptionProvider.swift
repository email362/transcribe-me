import Foundation
import OSLog

protocol TranscriptionProvider {
    func transcribe(audioURL: URL) async throws -> String
}

protocol URLSessionProtocol {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: URLSessionProtocol {}

class RemoteWhisperProvider: TranscriptionProvider {
    private let logger = Logger(subsystem: "com.transcribe-me", category: "TranscriptionProvider")
    private let session: URLSessionProtocol
    private let settings: SettingsManager
    private let keychain: KeychainProtocol
    
    init(session: URLSessionProtocol = URLSession.shared, settings: SettingsManager = .shared, keychain: KeychainProtocol = KeychainManager.shared) {
        self.session = session
        self.settings = settings
        self.keychain = keychain
    }
    
    func transcribe(audioURL: URL) async throws -> String {
        let apiKey = keychain.getApiKey() ?? ""
        
        let baseURLString = settings.baseURL.hasSuffix("/") ? String(settings.baseURL.dropLast()) : settings.baseURL
        guard let url = URL(string: "\(baseURLString)/transcribe") else {
            throw TranscriptionError.invalidURL
        }
        
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        
        let boundary = "Boundary-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        
        let audioData = try Data(contentsOf: audioURL)
        let filename = audioURL.lastPathComponent
        let model = settings.effectiveModel
        let language = settings.language
        
        var body = Data()
        
        // Model parameter
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"model\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(model)\r\n".data(using: .utf8)!)
        
        // Language parameter
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"language\"\r\n\r\n".data(using: .utf8)!)
        body.append("\(language)\r\n".data(using: .utf8)!)
        
        // File parameter
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"audio\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: audio/wav\r\n\r\n".data(using: .utf8)!)
        body.append(audioData)
        body.append("\r\n".data(using: .utf8)!)
        
        body.append("--\(boundary)--\r\n".data(using: .utf8)!)
        
        request.httpBody = body
        
        // KD-033: Do NOT log the entire header set, as it contains sensitive x-api-key.
        // logger.info("request headers: \(request.allHTTPHeaderFields.debugDescription)")
        logger.info("Sending transcription request to \(url.host ?? "unknown host") (size: \(body.count) bytes)")
        
        let (data, response) = try await session.data(for: request)
        
        guard let httpResponse = response as? HTTPURLResponse else {
            throw TranscriptionError.invalidResponse
        }
        
        if httpResponse.statusCode != 200 {
            let errorMessage = String(data: data, encoding: .utf8) ?? "Unknown API Error"
            logger.error("API Error: \(httpResponse.statusCode) - \(errorMessage)")
            throw TranscriptionError.apiError(message: "Status code \(httpResponse.statusCode): \(errorMessage)")
        }
        
        do {
            let decoder = JSONDecoder()
            let result = try decoder.decode(TranscriptionResponse.self, from: data)
            return result.transcription
        } catch {
            logger.error("Failed to parse API response: \(error.localizedDescription)")
            throw TranscriptionError.parseError
        }
    }
}

struct TranscriptionResponse: Codable {
    let transcription: String
}

enum TranscriptionError: Error, LocalizedError {
    case invalidURL
    case invalidResponse
    case apiError(message: String)
    case parseError
    case modelNotFound
    case helperNotFound
    case inferenceFailed(status: Int32)
    
    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid transcription API URL."
        case .invalidResponse: return "Invalid response from transcription API."
        case .apiError(let message): return "Transcription API Error: \(message)"
        case .parseError: return "Failed to parse transcription API response."
        case .modelNotFound: return "Offline model not found."
        case .helperNotFound: return "In-app helper (whisper-cli) missing."
        case .inferenceFailed(let status): return "Offline inference failed with exit code \(status)."
        }
    }
}
