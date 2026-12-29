import SwiftUI

struct MixerView: View {
    @ObservedObject var model: MixerModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Lautstärke-Mixer")
                .font(.headline)

            if let system = model.systemVolume {
                VolumeRow(
                    icon: Image(systemName: "speaker.wave.3.fill"),
                    name: "System (gesamt)",
                    isPlaying: false,
                    value: system,
                    range: 0...1,
                    isMuted: false,
                    onChange: { model.setSystemVolume($0) },
                    onToggleMute: nil
                )
                Divider()
            }

            if model.apps.isEmpty {
                Text("Gerade spielt keine App Ton ab.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 12)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(model.apps) { app in
                            VolumeRow(
                                icon: app.icon.map { Image(nsImage: $0) } ?? Image(systemName: "app"),
                                name: app.name,
                                isPlaying: app.isPlaying,
                                value: model.volume(for: app),
                                range: 0...MixerModel.maxVolume,
                                isMuted: model.isMuted(app),
                                onChange: { model.setVolume($0, for: app) },
                                onToggleMute: { model.toggleMute(app) }
                            )
                        }
                    }
                }
                .frame(maxHeight: 420)
            }

            if let error = model.errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Button("Alle auf 100 %") { model.resetAll() }
                Spacer()
                Button("Beenden") { NSApp.terminate(nil) }
                    .keyboardShortcut("q")
            }
            .buttonStyle(.borderless)
            .font(.callout)
        }
        .padding(14)
        .frame(width: 340)
    }
}

private struct VolumeRow: View {
    let icon: Image
    let name: String
    let isPlaying: Bool
    let value: Float
    let range: ClosedRange<Float>
    let isMuted: Bool
    let onChange: (Float) -> Void
    let onToggleMute: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                icon
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 18)
                Text(name)
                    .lineLimit(1)
                if isPlaying {
                    Image(systemName: "waveform")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(Int((value * 100).rounded())) %")
                    .monospacedDigit()
                    .font(.caption)
                    .foregroundStyle(value > 1 ? .orange : .secondary)
                    .onTapGesture(count: 2) { onChange(1) }
                    .help("Doppelklick: zurück auf 100 %")
            }
            HStack(spacing: 6) {
                if let onToggleMute {
                    Button(action: onToggleMute) {
                        Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .frame(width: 18)
                            .foregroundStyle(isMuted ? .red : .primary)
                    }
                    .buttonStyle(.borderless)
                    .help(isMuted ? "Ton an" : "Stumm")
                }
                Slider(
                    value: Binding(get: { Double(value) }, set: { onChange(Float($0)) }),
                    in: Double(range.lowerBound)...Double(range.upperBound)
                )
                .controlSize(.small)
                .disabled(isMuted)
            }
        }
        .opacity(isMuted ? 0.6 : 1)
    }
}
