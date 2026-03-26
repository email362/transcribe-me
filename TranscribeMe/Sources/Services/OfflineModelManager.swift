import Foundation
import OSLog
import Combine
import CryptoKit

struct OfflineModel: Identifiable, Codable {
    let id: String
    let name: String
    let filename: String
    let size: String
    let url: URL?
    let checksum: String?
    let notes: String?
    
    var isBundled: Bool { url == nil }
}

class OfflineModelManager: ObservableObject {
    static let shared = OfflineModelManager()
    private let logger = Logger(subsystem: "com.transcribe-me", category: "OfflineModelManager")
    
    @Published var models: [OfflineModel] = []
    @Published var downloadedModelIDs: Set<String> = []
    @Published var verifiedModelIDs: Set<String> = []
    @Published var downloadingModelID: String?
    @Published var downloadProgress: Double = 0
    @Published var lastError: String?
    
    private let fileManager = FileManager.default
    private let modelsDirectory: URL
    
    let catalog: [OfflineModel] = [
        OfflineModel(id: "tiny", name: "Tiny (Bundled)", filename: "ggml-tiny.bin", size: "75 MB", url: nil, checksum: "bd577a113a864445d4c299885e0cb97d4ba92b5f", notes: "Fastest, lowest accuracy"),
        OfflineModel(id: "base", name: "Base", filename: "ggml-base.bin", size: "141 MB", url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-base.bin"), checksum: "465707469ff3a37a2b9b8d8f89f2f99de7299dac", notes: "Good balance of speed and accuracy"),
        OfflineModel(id: "small", name: "Small", filename: "ggml-small.bin", size: "466 MB", url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small.bin"), checksum: "55356645c2b361a969dfd0ef2c5a50d530afd8d5", notes: "Better accuracy, slower than base"),
        OfflineModel(id: "medium", name: "Medium", filename: "ggml-medium.bin", size: "1.4 GB", url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-medium.bin"), checksum: "fd9727b6e1217c2f614f9b698455c4ffd82463b4", notes: "High accuracy, high resource usage"),
        OfflineModel(id: "large-v3-turbo", name: "Large V3 Turbo", filename: "ggml-large-v3-turbo.bin", size: "1.5 GB", url: URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-large-v3-turbo.bin"), checksum: "4af2b29d7ec73d781377bfd1758ca957a807e941", notes: "Latest large model with turbo speed")
    ]
    
    init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        modelsDirectory = appSupport.appendingPathComponent("TranscribeMe/OfflineModels", isDirectory: true)
        
        createDirectoryIfNeeded()
        refreshDownloadedModels()
        self.models = catalog
    }
    
    private func createDirectoryIfNeeded() {
        do {
            try fileManager.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        } catch {
            logger.error("Failed to create models directory: \(error.localizedDescription)")
        }
    }
    
    func refreshDownloadedModels() {
        var downloaded: Set<String> = []
        var verified: Set<String> = []
        for model in catalog {
            if model.isBundled {
                if Bundle.main.url(forResource: model.filename.replacingOccurrences(of: ".bin", with: ""), withExtension: "bin") != nil {
                    downloaded.insert(model.id)
                    verified.insert(model.id)
                }
            } else {
                let fileURL = modelsDirectory.appendingPathComponent(model.filename)
                if fileManager.fileExists(atPath: fileURL.path) {
                    // KD-051: Robust verification beyond just file existence
                    if let expectedChecksum = model.checksum {
                        do {
                            if try verifyChecksum(at: fileURL, expected: expectedChecksum) {
                                downloaded.insert(model.id)
                                verified.insert(model.id)
                            } else {
                                logger.error("Model \(model.id) at \(fileURL.path) is corrupted (checksum mismatch).")
                            }
                        } catch {
                            logger.error("Failed to verify model \(model.id): \(error.localizedDescription)")
                        }
                    } else {
                        // For models without checksum (if any), check size
                        if let attrs = try? fileManager.attributesOfItem(atPath: fileURL.path),
                           let size = attrs[.size] as? Int64, size > 1_000_000 {
                            downloaded.insert(model.id)
                            verified.insert(model.id)
                        }
                    }
                }
            }
        }
        self.downloadedModelIDs = downloaded
        self.verifiedModelIDs = verified
    }
    
    func verifyModel(id: String) async -> Bool {
        if verifiedModelIDs.contains(id) { return true }
        
        guard let model = catalog.first(where: { $0.id == id }) else { return false }
        
        if model.isBundled {
            let exists = Bundle.main.url(forResource: model.filename.replacingOccurrences(of: ".bin", with: ""), withExtension: "bin") != nil
            if exists { await MainActor.run { self.verifiedModelIDs.insert(id) } }
            return exists
        } else {
            let fileURL = modelsDirectory.appendingPathComponent(model.filename)
            guard fileManager.fileExists(atPath: fileURL.path) else { return false }
            
            // For catalog models, verify checksum if we have it
            if let expectedChecksum = model.checksum {
                do {
                    // Use a Task to avoid blocking if called from UI, though this func is already async
                    let isValid = try await Task.detached(priority: .userInitiated) {
                        try self.verifyChecksum(at: fileURL, expected: expectedChecksum)
                    }.value
                    
                    if isValid {
                        await MainActor.run { self.verifiedModelIDs.insert(id) }
                    }
                    return isValid
                } catch {
                    logger.error("Checksum verification failed for \(id): \(error.localizedDescription)")
                    return false
                }
            }
            return true
        }
    }
    
    func getModelURL(for id: String) -> URL? {
        guard let model = catalog.first(where: { $0.id == id }) else { return nil }
        
        if model.isBundled {
            return Bundle.main.url(forResource: model.filename.replacingOccurrences(of: ".bin", with: ""), withExtension: "bin")
        } else {
            let fileURL = modelsDirectory.appendingPathComponent(model.filename)
            guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
            
            // Re-verify checksum via cache check at runtime resolution to catch tampering (KD-051)
            // Use cached validity instead of synchronously hashing the model every time
            if model.checksum != nil {
                if verifiedModelIDs.contains(id) {
                    return fileURL
                } else {
                    logger.error("Model \(id) not yet verified or corrupted.")
                    return nil
                }
            }
            return fileURL
        }
    }
    
    func deleteModel(id: String) {
        guard let model = catalog.first(where: { $0.id == id }), !model.isBundled else { return }
        let fileURL = modelsDirectory.appendingPathComponent(model.filename)
        do {
            if fileManager.fileExists(atPath: fileURL.path) {
                try fileManager.removeItem(at: fileURL)
                refreshDownloadedModels()
                
                // Fallback if currently selected
                if SettingsManager.shared.offlineSelectedModelID == id {
                    SettingsManager.shared.offlineSelectedModelID = "tiny"
                }
            }
        } catch {
            logger.error("Failed to delete model \(id): \(error.localizedDescription)")
        }
    }
    
    func downloadModel(id: String) async {
        guard let model = catalog.first(where: { $0.id == id }), let url = model.url else { return }
        
        await MainActor.run {
            self.downloadingModelID = id
            self.downloadProgress = 0
            self.lastError = nil
        }
        
        do {
            let (tempURL, response) = try await URLSession.shared.download(from: url)
            
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw NSError(domain: "OfflineModelManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "Download failed (HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0))"])
            }
            
            // Checksum verification (KD-017, KD-051)
            if let expectedChecksum = model.checksum {
                let isValid = try verifyChecksum(at: tempURL, expected: expectedChecksum)
                if !isValid {
                    throw NSError(domain: "OfflineModelManager", code: 2, userInfo: [NSLocalizedDescriptionKey: "Checksum verification failed - file may be corrupted"])
                }
            }
            
            let destinationURL = modelsDirectory.appendingPathComponent(model.filename)
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.moveItem(at: tempURL, to: destinationURL)
            
            await MainActor.run {
                self.downloadingModelID = nil
                self.refreshDownloadedModels()
            }
        } catch {
            let errorMsg = error.localizedDescription
            logger.error("Download failed for \(id): \(errorMsg)")
            await MainActor.run {
                self.downloadingModelID = nil
                self.lastError = errorMsg
            }
        }
    }
    
    private func verifyChecksum(at url: URL, expected: String) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        
        var hasher = Insecure.SHA1()
        let bufferSize = 1024 * 1024 // 1MB buffer
        
        while true {
            guard let data = try handle.read(upToCount: bufferSize), !data.isEmpty else {
                break
            }
            hasher.update(data: data)
        }
        
        let hash = hasher.finalize()
        let hashString = hash.map { String(format: "%02x", $0) }.joined()
        return hashString == expected
    }
}
