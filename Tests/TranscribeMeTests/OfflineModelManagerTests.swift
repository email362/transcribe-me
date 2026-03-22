import XCTest
@testable import TranscribeMe

final class OfflineModelManagerTests: XCTestCase {
    var manager: OfflineModelManager!
    
    override func setUp() {
        super.setUp()
        manager = OfflineModelManager.shared
    }
    
    func testVerifyModelNonExistent() async {
        let exists = await manager.verifyModel(id: "base")
        XCTAssertFalse(exists)
    }
    
    func testRefreshModelsRejectsCorrupted() {
        // Mock a file for 'base' with WRONG content
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let modelsDirectory = appSupport.appendingPathComponent("TranscribeMe/OfflineModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        let baseFile = modelsDirectory.appendingPathComponent("ggml-base.bin")
        
        // Create a 2MB dummy file with wrong checksum
        let data = Data(count: 2 * 1024 * 1024)
        try? data.write(to: baseFile)
        defer { try? FileManager.default.removeItem(at: baseFile) }
        
        manager.refreshDownloadedModels()
        // KD-051: Should now be rejected due to checksum mismatch
        XCTAssertFalse(manager.downloadedModelIDs.contains("base"))
    }
    
    func testGetModelURLRuntimeVerification() {
        // Mock a file for 'base' with WRONG content
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let modelsDirectory = appSupport.appendingPathComponent("TranscribeMe/OfflineModels", isDirectory: true)
        try? FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        let baseFile = modelsDirectory.appendingPathComponent("ggml-base.bin")
        
        let data = "tampered data".data(using: .utf8)!
        try? data.write(to: baseFile)
        defer { try? FileManager.default.removeItem(at: baseFile) }
        
        // Even if it was somehow considered downloaded, getModelURL should verify it at runtime (KD-051)
        let url = manager.getModelURL(for: "base")
        XCTAssertNil(url, "Corrupted model should not be returned at runtime")
    }
}
