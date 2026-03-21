import Foundation
import SwiftUI
import Combine

class SettingsManager: ObservableObject {
    static let shared = SettingsManager()
    
    private let defaults: UserDefaults
    private let keychain: KeychainProtocol
    
    @Published var providerKind: String {
        didSet { defaults.set(providerKind, forKey: "providerKind") }
    }
    
    @Published var baseURL: String {
        didSet { defaults.set(baseURL, forKey: "baseURL") }
    }
    
    @Published var selectedPresetModel: String {
        didSet { defaults.set(selectedPresetModel, forKey: "selectedPresetModel") }
    }
    
    @Published var customModelEnabled: Bool {
        didSet { defaults.set(customModelEnabled, forKey: "customModelEnabled") }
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
    
    var effectiveModel: String {
        if customModelEnabled && !customModelName.isEmpty {
            return customModelName
        } else {
            return selectedPresetModel
        }
    }
    
    var isConfigured: Bool {
        guard let url = URL(string: baseURL), url.scheme == "https" else { return false }
        guard !effectiveModel.isEmpty else { return false }
        guard keychain.getApiKey() != nil else { return false }
        return true
    }
    
    init(defaults: UserDefaults = .standard, keychain: KeychainProtocol = KeychainManager.shared) {
        self.defaults = defaults
        self.keychain = keychain
        self.providerKind = defaults.string(forKey: "providerKind") ?? "openAICompatible"
        self.baseURL = defaults.string(forKey: "baseURL") ?? "https://nano-gpt.com/api"
        self.selectedPresetModel = defaults.string(forKey: "selectedPresetModel") ?? "whisper-1"
        self.customModelEnabled = defaults.bool(forKey: "customModelEnabled")
        self.customModelName = defaults.string(forKey: "customModelName") ?? ""
        self.language = defaults.string(forKey: "language") ?? "auto"
        self.launchAtLoginEnabled = defaults.bool(forKey: "launchAtLoginEnabled")
    }
}
