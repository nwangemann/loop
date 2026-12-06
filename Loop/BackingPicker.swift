import LoopCore
import SwiftData
import SwiftUI

/// The saved loops, to choose one to play under the pattern. A tap puts a loop under the
/// pattern, which takes its length, tempo and key; the loop that is there has a volume, a mute
/// and a button to take it away.
struct BackingPicker: View {
    let model: PlayModel
    @Query(sort: \SavedLoop.created, order: .reverse) private var loops: [SavedLoop]
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if loops.isEmpty, !model.isBacked {
                    ContentUnavailableView(
                        "No saved loops", systemImage: "waveform",
                        description: Text("Record a loop in Analyze and save it to play over it here."))
                } else {
                    List {
                        if let backing = model.pattern.backing { current(backing) }
                        Section {
                            ForEach(Array(loops.enumerated()), id: \.element.id) { index, loop in
                                Button {
                                    model.setBacking(loop)
                                    dismiss()
                                } label: {
                                    row(loop, isOn: loop.id == model.pattern.backing?.loop)
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("backing-row-\(index)")
                            }
                        } footer: {
                            Text("The pattern takes the loop's length and tempo, and the pads its key.")
                        }
                    }
                }
            }
            .navigationTitle("Backing loop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("backing-done")
                }
            }
        }
        .accessibilityIdentifier("backing-picker")
    }

    private func current(_ backing: PlayPattern.Backing) -> some View {
        Section("Under the pattern") {
            Text(model.backingTitle ?? "Loop")
                .font(.headline)
                .accessibilityIdentifier("backing-title")
            Slider(
                value: Binding(get: { backing.volume }, set: { model.setBackingVolume($0) }), in: 0...1
            ) {
                Text("Volume")
            } minimumValueLabel: {
                Image(systemName: "speaker.fill")
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3.fill")
            }
            .accessibilityIdentifier("backing-volume")
            let semitones = backing.transpose ?? 0
            Stepper(
                value: Binding(get: { semitones }, set: { model.setBackingTranspose($0) }),
                in: PlayPattern.transposeRange
            ) {
                LabeledContent("Transpose") {
                    Text(semitones == 0 ? "0" : semitones > 0 ? "+\(semitones)" : "\(semitones)")
                        .monospacedDigit()
                }
            }
            .accessibilityValue(
                semitones == 0
                    ? "None" : "\(abs(semitones)) \(abs(semitones) == 1 ? "semitone" : "semitones") \(semitones > 0 ? "up" : "down")")
            .accessibilityIdentifier("backing-transpose")
            Toggle("Mute", isOn: Binding(get: { backing.muted }, set: { _ in model.toggleBackingMute() }))
                .accessibilityIdentifier("backing-mute")
            Button("Remove", systemImage: "minus.circle", role: .destructive) { model.removeBacking() }
                .accessibilityIdentifier("backing-remove")
        }
    }

    private func row(_ loop: SavedLoop, isOn: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(loop.title)
                    .font(.headline)
                Text(loop.tempo.map { "\(Int($0.rounded())) BPM" } ?? "—")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if isOn {
                Image(systemName: "checkmark")
                    .foregroundStyle(.tint)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOn ? "Under the pattern" : "")
    }
}
