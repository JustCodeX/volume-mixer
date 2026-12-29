import CoreAudio
import Foundation

/// Fängt den Ton einer App (bzw. all ihrer Audio-Prozesse) per Core Audio Process Tap ab,
/// schaltet die Original-Wiedergabe stumm und gibt ihn mit eigener Lautstärke auf dem
/// aktuellen Ausgabegerät wieder aus.
final class AppTap {
    let processObjectIDs: [AudioObjectID]
    let outputDeviceID: AudioObjectID

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var ioProcID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "AudioVolumeManager.tap", qos: .userInteractive)

    /// Ziel-Lautstärke, wird vom Audio-Thread gelesen (einzelner Float, kein Lock nötig).
    private let targetGain = UnsafeMutablePointer<Float>.allocate(capacity: 1)

    var gain: Float {
        get { targetGain.pointee }
        set { targetGain.pointee = newValue }
    }

    init(processObjectIDs: [AudioObjectID], outputDeviceID: AudioObjectID, gain: Float) throws {
        self.processObjectIDs = processObjectIDs
        self.outputDeviceID = outputDeviceID
        targetGain.initialize(to: gain)
        do {
            try start()
        } catch {
            stop()
            throw error
        }
    }

    deinit {
        stop()
        targetGain.deallocate()
    }

    private func start() throws {
        // 1. Process Tap anlegen – Original-Ausgabe der Prozesse wird stummgeschaltet.
        let description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        description.uuid = UUID()
        description.name = "AudioVolumeManager Tap"
        description.muteBehavior = .mutedWhenTapped
        description.isPrivate = true
        try check(AudioHardwareCreateProcessTap(description, &tapID), "AudioHardwareCreateProcessTap")

        let tapFormat: AudioStreamBasicDescription = tapID.read(kAudioTapPropertyFormat, default: AudioStreamBasicDescription())
        let tapChannels = max(Int(tapFormat.mChannelsPerFrame), 1)

        // 2. Private Aggregate-Device: Ausgabegerät + Tap als Eingang.
        guard let outputUID = outputDeviceID.readString(kAudioDevicePropertyDeviceUID) else {
            throw CoreAudioError(status: -1, context: "Ausgabegerät-UID lesen")
        }
        let aggregateDescription: [String: Any] = [
            kAudioAggregateDeviceNameKey: "AudioVolumeManager",
            kAudioAggregateDeviceUIDKey: "de.audiovolumemanager.aggregate.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputUID],
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapDriftCompensationKey: true,
                    kAudioSubTapUIDKey: description.uuid.uuidString,
                ],
            ],
        ]
        try check(AudioHardwareCreateAggregateDevice(aggregateDescription as CFDictionary, &aggregateID),
                  "AudioHardwareCreateAggregateDevice")

        // 3. IOProc: Tap-Samples * Lautstärke -> Ausgabe.
        let gainPointer = targetGain
        var currentGain = gainPointer.pointee
        try check(AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateID, queue) { _, inInputData, _, outOutputData, _ in
            let target = gainPointer.pointee
            let startGain = currentGain
            currentGain = target
            AppTap.render(input: inInputData, output: outOutputData,
                          tapChannels: tapChannels, startGain: startGain, endGain: target)
        }, "AudioDeviceCreateIOProcIDWithBlock")

        try check(AudioDeviceStart(aggregateID, ioProcID), "AudioDeviceStart")
    }

    func stop() {
        if aggregateID != kAudioObjectUnknown {
            if let ioProcID {
                AudioDeviceStop(aggregateID, ioProcID)
                AudioDeviceDestroyIOProcID(aggregateID, ioProcID)
            }
            AudioHardwareDestroyAggregateDevice(aggregateID)
        }
        if tapID != kAudioObjectUnknown {
            AudioHardwareDestroyProcessTap(tapID)
        }
        ioProcID = nil
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        tapID = AudioObjectID(kAudioObjectUnknown)
    }

    /// Echtzeit-Render: keine Allokationen, keine Locks.
    /// Die Tap-Kanäle sind die letzten Eingangskanäle des Aggregate-Devices.
    /// Ausgangskanal i bekommt Tap-Kanal i (Rest bleibt still).
    private static func render(input: UnsafePointer<AudioBufferList>,
                               output: UnsafeMutablePointer<AudioBufferList>,
                               tapChannels: Int,
                               startGain: Float,
                               endGain: Float) {
        let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        let outList = UnsafeMutableAudioBufferListPointer(output)

        var totalIn = 0
        for buffer in inList { totalIn += Int(buffer.mNumberChannels) }
        let tapCh = min(tapChannels, totalIn)
        let firstTapChannel = totalIn - tapCh

        var globalOutChannel = 0
        for outBuffer in outList {
            let outChannels = Int(outBuffer.mNumberChannels)
            guard outChannels > 0, let outData = outBuffer.mData?.assumingMemoryBound(to: Float.self) else {
                globalOutChannel += outChannels
                continue
            }
            let outFrames = Int(outBuffer.mDataByteSize) / (MemoryLayout<Float>.size * outChannels)

            for c in 0..<outChannels {
                let tapChannel = globalOutChannel + c
                guard tapChannel < tapCh,
                      let (src, srcStride, srcFrames) = locateChannel(firstTapChannel + tapChannel, in: inList) else {
                    for f in 0..<outFrames { outData[f * outChannels + c] = 0 }
                    continue
                }
                let frames = min(outFrames, srcFrames)
                let step = frames > 1 ? (endGain - startGain) / Float(frames) : 0
                var g = startGain
                for f in 0..<frames {
                    let sample = src[f * srcStride] * g
                    outData[f * outChannels + c] = min(max(sample, -1), 1)
                    g += step
                }
                for f in frames..<outFrames { outData[f * outChannels + c] = 0 }
            }
            globalOutChannel += outChannels
        }
    }

    private static func locateChannel(_ channel: Int,
                                      in list: UnsafeMutableAudioBufferListPointer)
        -> (UnsafePointer<Float>, Int, Int)? {
        var base = 0
        for buffer in list {
            let n = Int(buffer.mNumberChannels)
            if channel < base + n {
                guard let data = buffer.mData?.assumingMemoryBound(to: Float.self), n > 0 else { return nil }
                let frames = Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * n)
                return (UnsafePointer(data) + (channel - base), n, frames)
            }
            base += n
        }
        return nil
    }
}
