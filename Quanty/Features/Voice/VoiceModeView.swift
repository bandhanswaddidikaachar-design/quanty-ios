import SwiftUI
import UIKit

struct VoiceModeView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @StateObject private var speech = SpeechRecognizerService()
    @State private var copied = false

    var body: some View {
        NavigationStack {
            ZStack {
                QuantyBackground()
                ScrollView {
                    VStack(spacing: 18) {
                        QuantyMarkView(size: 64)
                            .padding(.top, 8)
                        Text("Voice mode")
                            .font(.system(size: 24, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Speak a message for Quanty. Speech is transcribed with Apple Speech and stays on device when supported.")
                            .font(.system(size: 13, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            speech.toggle()
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(speech.isRecording ? Theme.danger.opacity(0.22) : Theme.accent.opacity(0.22))
                                    .frame(width: 118, height: 118)
                                Circle()
                                    .stroke(speech.isRecording ? Theme.danger : Theme.accent, lineWidth: 2)
                                    .frame(width: 118, height: 118)
                                Image(systemName: speech.isRecording ? "stop.fill" : "mic.fill")
                                    .font(.system(size: 38, weight: .bold))
                                    .foregroundStyle(speech.isRecording ? Theme.danger : Theme.accent)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(speech.isRecording ? "Stop dictation" : "Start dictation")

                        Text(speech.isRecording ? "Listening… tap to stop" : "Tap the mic to dictate")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textSecondary)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("TRANSCRIPT")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.textMuted)
                                .kerning(0.6)
                            if speech.transcript.isEmpty {
                                Text("Your words will appear here.")
                                    .font(.system(size: 14, design: .rounded))
                                    .foregroundStyle(Theme.textMuted)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 18)
                            } else {
                                Text(speech.transcript)
                                    .font(.system(size: 16, weight: .medium, design: .rounded))
                                    .foregroundStyle(Theme.textPrimary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                        .quantyCard()

                        if let errorMessage = speech.errorMessage {
                            QuantyBanner(text: errorMessage, color: Theme.danger)
                        }

                        HStack(spacing: 8) {
                            Button {
                                UIPasteboard.general.string = speech.transcript
                                copied = true
                            } label: {
                                Label(copied ? "Copied" : "Copy transcript", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(QuantySecondaryButtonStyle())
                            .disabled(speech.transcript.isEmpty)
                            .opacity(speech.transcript.isEmpty ? 0.55 : 1)

                            Button {
                                speech.reset()
                                appState.selectedTab = .chat
                                dismiss()
                            } label: {
                                Label("Open Chat", systemImage: "bubble.left.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(QuantyPrimaryButtonStyle())
                        }
                    }
                    .padding(20)
                }
            }
            .navigationTitle("Voice")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        speech.reset()
                        dismiss()
                    }
                    .foregroundStyle(Theme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .onDisappear {
            speech.reset()
        }
    }
}
