import SwiftUI
import os.log
import AVFoundation
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var settings = SettingsManager.shared
    @ObservedObject var modelManager = OfflineModelManager.shared
    @State private var apiKey: String = ""
    @State private var showSaveSuccess: Bool = false
    @State private var accessibilityTrusted: Bool = AXIsProcessTrusted()
    @State private var microphoneStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .audio)
    
    private let logger = Logger(subsystem: "com.transcribe-me.app", category: "Settings")
    
    var body: some View {
        Form {
            Section(header: Text("Permissions")) {
                HStack {
                    Text("Accessibility:")
                    Spacer()
                    if accessibilityTrusted {
                        Text("Trusted").foregroundColor(.green)
                    } else {
                        Button("Request Access") {
                            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
                            AXIsProcessTrustedWithOptions(options as CFDictionary)
                        }
                    }
                }
                
                HStack {
                    Text("Microphone:")
                    Spacer()
                    switch microphoneStatus {
                    case .authorized:
                        Text("Authorized").foregroundColor(.green)
                    case .denied, .restricted:
                        Text("Denied").foregroundColor(.red)
                    case .notDetermined:
                        Button("Request Access") {
                            AVCaptureDevice.requestAccess(for: .audio) { granted in
                                DispatchQueue.main.async {
                                    microphoneStatus = granted ? .authorized : .denied
                                }
                            }
                        }
                    @unknown default:
                        Text("Unknown").foregroundColor(.secondary)
                    }
                }
                
                Button("Refresh Status") {
                    accessibilityTrusted = AXIsProcessTrusted()
                    microphoneStatus = AVCaptureDevice.authorizationStatus(for: .audio)
                }
                .buttonStyle(BorderlessButtonStyle())
                .font(.caption)
            }

            Section(header: Text("Provider")) {
                Picker("Type", selection: $settings.providerKind) {
                    ForEach(ProviderKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }
                .pickerStyle(MenuPickerStyle())
            }
            
            if settings.providerKind == .openAICompatible {
                Section(header: Text("Remote Settings")) {
                    TextField("Base URL", text: $settings.baseURL)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                    
                    SecureField("API Key", text: $apiKey)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                        .onAppear {
                            apiKey = KeychainManager.shared.getApiKey() ?? ""
                        }
                    
                    Toggle("Use Custom Model", isOn: $settings.customModelEnabled)
                    
                    if settings.customModelEnabled {
                        TextField("Custom Model Name", text: $settings.customModelName)
                            .textFieldStyle(RoundedBorderTextFieldStyle())
                    } else {
                        Picker("Preset Model", selection: $settings.selectedPresetModel) {
                            Text("GPT-4o Mini").tag("gpt-4o-mini-transcribe")
                            Text("Whisper 1").tag("whisper-1")
                        }
                        .pickerStyle(MenuPickerStyle())
                    }
                    
                    HStack {
                        Button("Save API Key") {
                            do {
                                try KeychainManager.shared.saveApiKey(apiKey)
                                showSaveSuccess = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                    showSaveSuccess = false
                                }
                                
                                // Check if we can transition from UNCONFIGURED to IDLE
                                if SettingsManager.shared.isConfigured && AppState.shared.status == .unconfigured {
                                    AppState.shared.transition(to: .idle)
                                }
                            } catch {
                                logger.error("Failed to save API key: \(error.localizedDescription)")
                            }
                        }
                        
                        if showSaveSuccess {
                            Text("Saved!")
                                .foregroundColor(.green)
                        }
                    }
                }
            } else {
                Section(header: Text("Offline Model Selection")) {
                    if let warning = settings.offlineFallbackWarning {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.orange)
                            Text(warning)
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                    
                    Toggle("Use Custom Local Model", isOn: $settings.offlineCustomModelEnabled)
                    
                    if settings.offlineCustomModelEnabled {
                        HStack {
                            VStack(alignment: .leading) {
                                Text("Custom Model Path:")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Text(settings.offlineCustomModelPath.isEmpty ? "None selected" : settings.offlineCustomModelPath)
                                    .font(.system(.caption, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Button("Pick...") {
                                let panel = NSOpenPanel()
                                panel.allowsMultipleSelection = false
                                panel.canChooseDirectories = false
                                panel.canChooseFiles = true
                                panel.allowedContentTypes = [UTType.data]
                                if panel.runModal() == .OK, let url = panel.url {
                                    settings.setOfflineCustomModel(url: url)
                                }
                            }
                        }
                    } else {
                        Picker("Model", selection: $settings.offlineSelectedModelID) {
                            ForEach(modelManager.catalog) { model in
                                let isDownloaded = modelManager.downloadedModelIDs.contains(model.id)
                                Text("\(model.name) (\(model.size))\(isDownloaded ? "" : " (Not Downloaded)")")
                                    .tag(model.id)
                                    .disabled(!isDownloaded)
                            }
                        }
                        .pickerStyle(MenuPickerStyle())
                        .onChange(of: settings.offlineSelectedModelID) {
                            settings.validateOfflineModel()
                        }
                    }
                }
                
                Section(header: Text("Offline Model Catalog")) {
                    if let error = modelManager.lastError {
                        HStack {
                            Image(systemName: "exclamationmark.circle.fill")
                                .foregroundColor(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    
                    ForEach(modelManager.catalog) { model in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(model.name).font(.headline)
                                Text("\(model.size) • \(model.notes ?? "")")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            
                            Spacer()
                            
                            if modelManager.downloadedModelIDs.contains(model.id) {
                                if !model.isBundled {
                                    Button(role: .destructive) {
                                        modelManager.deleteModel(id: model.id)
                                    } label: {
                                        Image(systemName: "trash")
                                    }
                                    .buttonStyle(BorderlessButtonStyle())
                                } else {
                                    Text("Installed").font(.caption).foregroundColor(.secondary)
                                }
                            } else if modelManager.downloadingModelID == model.id {
                                ProgressView()
                                    .scaleEffect(0.5)
                            } else {
                                Button("Download") {
                                    Task {
                                        await modelManager.downloadModel(id: model.id)
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            
            Section(header: Text("General")) {
                TextField("Language", text: $settings.language)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                if settings.providerKind == .openAICompatible {
                    Text("Effective Model: \(settings.effectiveModel)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .padding()
        .frame(width: 440, height: 560)
    }
}
