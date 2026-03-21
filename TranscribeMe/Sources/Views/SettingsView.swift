import SwiftUI
import os.log
import AVFoundation

struct SettingsView: View {
    @ObservedObject var settings = SettingsManager.shared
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
                Picker("Provider", selection: $settings.providerKind) {
                    Text("OpenAI Compatible").tag("openAICompatible")
                }
                .pickerStyle(MenuPickerStyle())
                
                TextField("Base URL", text: $settings.baseURL)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                SecureField("API Key", text: $apiKey)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .onAppear {
                        apiKey = KeychainManager.shared.getApiKey() ?? ""
                    }
            }
            
            Section(header: Text("Model")) {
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
                
                TextField("Language", text: $settings.language)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                
                Text("Effective Model: \(settings.effectiveModel)")
                    .font(.caption)
                    .foregroundColor(.secondary)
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
            .padding(.top)
        }
        .padding()
        .frame(width: 400)
    }
}
