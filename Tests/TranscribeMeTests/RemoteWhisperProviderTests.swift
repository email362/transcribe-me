import XCTest
@testable import TranscribeMe

class MockURLSession: URLSessionProtocol {
    var data: Data?
    var response: URLResponse?
    var error: Error?
    var lastRequest: URLRequest?
    
    func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        lastRequest = request
        if let error = error {
            throw error
        }
        return (data ?? Data(), response ?? HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

final class RemoteWhisperProviderTests: XCTestCase {
    var session: MockURLSession!
    var settings: SettingsManager!
    var keychain: MockKeychain!
    var provider: RemoteWhisperProvider!
    
    override func setUp() {
        super.setUp()
        session = MockURLSession()
        let defaults = UserDefaults(suiteName: "RemoteWhisperProviderTests")!
        defaults.removePersistentDomain(forName: "RemoteWhisperProviderTests")
        keychain = MockKeychain()
        settings = SettingsManager(defaults: defaults, keychain: keychain)
        provider = RemoteWhisperProvider(session: session, settings: settings, keychain: keychain)
    }
    
    func testTranscribeSuccess() async throws {
        let json = "{\"text\": \"Hello world\"}"
        session.data = json.data(using: .utf8)
        
        // Create a dummy file
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.wav")
        try "dummy audio".data(using: .utf8)?.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        
        keychain.apiKey = "test-key"
        
        let result = try await provider.transcribe(audioURL: fileURL)
        
        XCTAssertEqual(result, "Hello world")
        XCTAssertEqual(session.lastRequest?.httpMethod, "POST")
        XCTAssertEqual(session.lastRequest?.value(forHTTPHeaderField: "Authorization"), "Bearer test-key")
        
        let contentType = session.lastRequest?.value(forHTTPHeaderField: "Content-Type")
        XCTAssertTrue(contentType?.contains("multipart/form-data") ?? false)
    }
    
    func testTranscribeApiError() async throws {
        session.data = "Error message".data(using: .utf8)
        session.response = HTTPURLResponse(url: URL(string: "https://api.openai.com")!, statusCode: 401, httpVersion: nil, headerFields: nil)
        
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent("test.wav")
        try "dummy audio".data(using: .utf8)?.write(to: fileURL)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        
        do {
            _ = try await provider.transcribe(audioURL: fileURL)
            XCTFail("Should have thrown an error")
        } catch TranscriptionError.apiError(let message) {
            XCTAssertTrue(message.contains("401"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
