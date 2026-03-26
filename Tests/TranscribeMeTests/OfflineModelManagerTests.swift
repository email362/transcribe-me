import XCTest
@testable import TranscribeMe

final class OfflineModelManagerTests: XCTestCase {
    var manager: OfflineModelManager!
    
    override func setUp() {
        super.setUp()
        manager = OfflineModelManager.shared
        // Reset shared state to ensure tests don't rely on stale verification from prior runs (KD-051)
        manager.verifiedModelIDs = []
        manager.downloadedModelIDs = []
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
        
        // Ensure the manager sees the tampered file state (KD-051)
        manager.refreshDownloadedModels()
        
        // Even if it was somehow considered downloaded, getModelURL should verify it at runtime (KD-051)
        let url = manager.getModelURL(for: "base")
        XCTAssertNil(url, "Corrupted model should not be returned at runtime")
    }
    
    func testCatalogChecksums() {
        let expected: [String: String] = [
            "tiny": "bd577a113a864445d4c299885e0cb97d4ba92b5f",
            "base": "465707469ff3a37a2b9b8d8f89f2f99de7299dac",
            "small": "55356645c2b361a969dfd0ef2c5a50d530afd8d5",
            "medium": "fd9727b6e1217c2f614f9b698455c4ffd82463b4",
            "large-v3-turbo": "4af2b29d7ec73d781377bfd1758ca957a807e941"
        ]
        
        for (id, expectedChecksum) in expected {
            let model = manager.catalog.first(where: { $0.id == id })
            XCTAssertNotNil(model, "Model \(id) should be in the catalog")
            XCTAssertEqual(model?.checksum, expectedChecksum, "Checksum for \(id) should match expected upstream value")
        }
    }
}
