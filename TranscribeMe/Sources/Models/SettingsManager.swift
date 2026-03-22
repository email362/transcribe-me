import Foundation
import SwiftUI
import Combine
import OSLog

enum ProviderKind: String, CaseIterable, Identifiable {
    case openAICompatible = "openAICompatible"
    case whisperCppOffline = "whisperCppOffline"
    
    var id: String { self.rawValue }
    var displayName: String {
        switch self {
        case .openAICompatible: return "OpenAI Compatible"
        case .whisperCppOffline: return "Offline (whisper.cpp)"
        }
    }
}

class SettingsManager: ObservableObject {
    static let shared = SettingsManager()
    
    private let defaults: UserDefaults
    private let keychain: KeychainProtocol
    
    @Published var providerKind: ProviderKind {
        didSet { defaults.set(providerKind.rawValue, forKey: "providerKind") }
    }
    
    @Published var baseURL: String {
        didSet { defaults.set(baseURL, forKey: "baseURL") }
    }
    
    @Published var selectedPresetModel: String {
        didSet { defaults.set(selectedPresetModel, forKey: "selectedPresetModel") }
    }
    
    @Published var customModelEnabled: Bool {
        didSet {
            defaults.set(customModelEnabled, forKey: "customModelEnabled")
        }
    }
    
    @Published var offlineCustomModelEnabled: Bool {
        didSet {
            defaults.set(offlineCustomModelEnabled, forKey: "offlineCustomModelEnabled")
            validateOfflineModel()
        }
    }
    
    @Published var customModelName: String {
        didSet { defaults.set(customModelName, forKey: "customModelName") }
    }
    
    @Published var language: String {
        didSet { defaults.set(language, forKey: "language") }
    }
    
    @Published var launchAtLoginEnabled: Bool {
        didSet { defaults.set(launchAtLoginEnabled, forKey: "launchAtLoginEnabled") }
    }
    
    @Published var offlineSelectedModelID: String {
        didSet {
            defaults.set(offlineSelectedModelID, forKey: "offlineSelectedModelID")
            validateOfflineModel()
        }
    }
    
    @Published var offlineCustomModelPath: String {
        didSet { defaults.set(offlineCustomModelPath, forKey: "offlineCustomModelPath") }
    }
    
    @Published var offlineCustomModelBookmark: Data? {
        didSet { defaults.set(offlineCustomModelBookmark, forKey: "offlineCustomModelBookmark") }
    }
    
    @Published var offlineFallbackWarning: String?
    
    private var cancellables = Set<AnyCancellable>()
    
    var effectiveModel: String {
        if customModelEnabled && !customModelName.isEmpty {
            return customModelName
        } else {
            return selectedPresetModel
        }
    }
    
    var isConfigured: Bool {
        switch providerKind {
        case .openAICompatible:
            guard let url = URL(string: baseURL), url.scheme == "https", let host = url.host, !host.isEmpty else { return false }
            guard !effectiveModel.isEmpty else { return false }
            guard keychain.getApiKey() != nil else { return false }
            return true
        case .whisperCppOffline:
            return resolveEffectiveOfflineModelURL() != nil
        }
    }
    
    func resolveOfflineCustomModelURL() -> URL? {
        guard !offlineCustomModelPath.isEmpty else { return nil }
        
        // Try to resolve bookmark first
        if let bookmarkData = offlineCustomModelBookmark {
            var isStale = false
            do {
                let url = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
                if isStale {
                    // Update bookmark if stale
                    let updatedBookmark = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
                    self.offlineCustomModelBookmark = updatedBookmark
                }
                if url.startAccessingSecurityScopedResource() {
                    // Note: Caller should handle stopAccessingSecurityScopedResource if needed, 
                    // but for long running tasks it's tricky. 
                    // For now, we assume it's just checking existence.
                    let exists = FileManager.default.fileExists(atPath: url.path)
                    url.stopAccessingSecurityScopedResource()
                    if exists { return url }
                }
            } catch {
                Logger(subsystem: "com.transcribe-me.app", category: "Settings").error("Failed to resolve bookmark: \(error.localizedDescription)")
            }
        }
        
        // Fallback to path if bookmark fails (for non-sandboxed or just-in-case)
        let url = URL(fileURLWithPath: offlineCustomModelPath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    
    func setOfflineCustomModel(url: URL) {
        do {
            let bookmarkData = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            self.offlineCustomModelBookmark = bookmarkData
            self.offlineCustomModelPath = url.path
            self.offlineCustomModelEnabled = true
            self.offlineFallbackWarning = nil
        } catch {
            Logger(subsystem: "com.transcribe-me.app", category: "Settings").error("Failed to create bookmark: \(error.localizedDescription)")
            self.offlineCustomModelPath = url.path
            self.offlineCustomModelEnabled = true
        }
    }
    
    func validateOfflineModel() {
        if offlineCustomModelEnabled {
            if resolveOfflineCustomModelURL() == nil {
                offlineFallbackWarning = "Custom model not found. Falling back to bundled 'tiny'."
            } else {
                offlineFallbackWarning = nil
            }
        } else {
            let modelManager = OfflineModelManager.shared
            if !modelManager.verifiedModelIDs.contains(offlineSelectedModelID) {
                if offlineSelectedModelID != "tiny" {
                    offlineFallbackWarning = "Selected model '\(offlineSelectedModelID)' not found or corrupted. Falling back to bundled 'tiny'."
                    // Note: performAuthoritativeOfflineFallback will handle the actual persistence of fallback.
                } else {
                    // Even tiny is missing? That's bad.
                    offlineFallbackWarning = "Bundled 'tiny' model not found. Please check app installation."
                }
            } else {
                offlineFallbackWarning = nil
            }
        }
    }
    
    func resolveEffectiveOfflineModelURL() -> URL? {
        let modelManager = OfflineModelManager.shared
        
        if offlineCustomModelEnabled {
            return resolveOfflineCustomModelURL() ?? modelManager.getModelURL(for: "tiny")
        }
        
        return modelManager.getModelURL(for: offlineSelectedModelID) ?? modelManager.getModelURL(for: "tiny")
    }
    
    /// Persists fallback to 'tiny' if the selected model is missing.
    @MainActor
    func performAuthoritativeOfflineFallback() {
        if !offlineCustomModelEnabled && offlineSelectedModelID != "tiny" {
            if OfflineModelManager.shared.getModelURL(for: offlineSelectedModelID) == nil {
                offlineSelectedModelID = "tiny"
            }
        }
    }
    
    init(defaults: UserDefaults = .standard, keychain: KeychainProtocol = KeychainManager.shared) {
        self.defaults = defaults
        self.keychain = keychain
        
        // KD-018: Fresh installs default to offline mode; existing users preserve their stored provider choice.
        let isFirstLaunch = defaults.object(forKey: "providerKind") == nil && defaults.object(forKey: "baseURL") == nil
        let initialProviderKind = defaults.string(forKey: "providerKind") ?? (isFirstLaunch ? ProviderKind.whisperCppOffline.rawValue : ProviderKind.openAICompatible.rawValue)
        self.providerKind = ProviderKind(rawValue: initialProviderKind) ?? .whisperCppOffline
        
        self.baseURL = defaults.string(forKey: "baseURL") ?? "https://nano-gpt.com/api"
        self.selectedPresetModel = defaults.string(forKey: "selectedPresetModel") ?? "whisper-1"
        self.customModelEnabled = defaults.bool(forKey: "customModelEnabled")
        self.customModelName = defaults.string(forKey: "customModelName") ?? ""
        self.language = defaults.string(forKey: "language") ?? "auto"
        self.launchAtLoginEnabled = defaults.bool(forKey: "launchAtLoginEnabled")
        
        self.offlineSelectedModelID = defaults.string(forKey: "offlineSelectedModelID") ?? "tiny"
        self.offlineCustomModelEnabled = defaults.bool(forKey: "offlineCustomModelEnabled")
        self.offlineCustomModelPath = defaults.string(forKey: "offlineCustomModelPath") ?? ""
        self.offlineCustomModelBookmark = defaults.data(forKey: "offlineCustomModelBookmark")
        
        // Initial validation
        validateOfflineModel()
        
        // Observe verified models change to update validation warning
        OfflineModelManager.shared.$verifiedModelIDs
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.validateOfflineModel()
            }
            .store(in: &cancellables)
    }
}
