import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var s: AppSettings
    @Environment(\.dismiss) private var dismiss
    @State private var voices = Narrator.availableVoices()
    @State private var preview = AVSpeechSynthesizer()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("sk-ant-...", text: $s.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Anthropic API key") } footer: {
                    Text("Create one at console.anthropic.com. It's stored in your iPhone's Keychain and only sent to Anthropic.")
                }

                Section {
                    Picker("Model", selection: $s.model) {
                        ForEach(AppSettings.models, id: \.self) { Text($0) }
                    }
                    Picker("Effort", selection: $s.effort) {
                        ForEach(AppSettings.efforts, id: \.self) { Text($0.capitalized) }
                    }
                    Toggle("Fast mode (about 2x the price)", isOn: $s.fastMode)
                } header: { Text("Dungeon Master") } footer: {
                    Text("Low effort answers fastest. Medium is a good default for storytelling.")
                }

                Section {
                    Picker("Voice", selection: $s.voiceID) {
                        ForEach(voices, id: \.identifier) { v in
                            Text("\(v.name) (\(label(v.quality)), \(v.language))").tag(v.identifier)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    VStack(alignment: .leading) {
                        Text("Speed")
                        Slider(value: $s.speechRate, in: Double(AVSpeechUtteranceMinimumSpeechRate)...Double(AVSpeechUtteranceMaximumSpeechRate))
                    }
                    Button("Hear a sample") {
                        let u = AVSpeechUtterance(string: "The hull groans as the ship turns into the wind. What do you do?")
                        u.voice = AVSpeechSynthesisVoice(identifier: s.voiceID)
                        u.rate = Float(s.speechRate)
                        preview.speak(u)
                    }
                    Button("Refresh voice list") { voices = Narrator.availableVoices() }
                } header: { Text("Narration") } footer: {
                    Text("For the best voices, download a Premium one in iPhone Settings > Accessibility > Read & Speak > Voices > English, then tap Refresh. iOS doesn't let other apps use Siri's own voices.")
                }

                Section("Listening") {
                    Toggle("Hands-free (listen after each turn)", isOn: $s.handsFree)
                    VStack(alignment: .leading) {
                        Text("Pause before I stop listening: \(s.silenceSeconds, specifier: "%.1f") s")
                        Slider(value: $s.silenceSeconds, in: 0.8...4, step: 0.1)
                    }
                }

                Section {
                    Picker("Drawn by", selection: $s.imageBackend) {
                        ForEach(ImageBackendKind.allCases) { Text($0.rawValue).tag($0.rawValue) }
                    }
                    Toggle("Illustrate every turn", isOn: $s.autoIllustrate)
                    if s.imageBackend == ImageBackendKind.apple.rawValue {
                        Picker("Apple style", selection: $s.appleStyle) {
                            Text("Illustration").tag("illustration")
                            Text("Animation").tag("animation")
                            Text("Sketch").tag("sketch")
                        }
                    }
                    if s.imageBackend == ImageBackendKind.comfyUI.rawValue {
                        TextField("http://your-pc:8188", text: $s.comfyURL)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                        TextField("Paste the ComfyUI workflow (Export API)", text: $s.comfyWorkflow, axis: .vertical)
                            .lineLimit(3...8).font(.caption.monospaced())
                    }
                } header: { Text("Illustrations") } footer: {
                    Text("Apple's generator runs on your iPhone and needs Apple Intelligence. For tighter character consistency, run ComfyUI on your PC and use a workflow with \"%PROMPT%\", \"%SEED%\" and optionally %REF_IMAGE% placeholders.")
                }
            }
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
        }
    }

    private func label(_ q: AVSpeechSynthesisVoiceQuality) -> String {
        switch q {
        case .premium: return "Premium"
        case .enhanced: return "Enhanced"
        default: return "Default"
        }
    }
}
