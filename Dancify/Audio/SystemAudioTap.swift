import AudioToolbox
import CoreAudio
import Foundation
import QuartzCore
import os

/// Listens to everything the Mac is playing through a Core Audio process tap and feeds it
/// to a `BeatTracker`. Samples are analysed in memory and dropped.
final class SystemAudioTap: @unchecked Sendable {
    struct Reading: Sendable {
        var bpm: Double?
        /// `CACurrentMediaTime()` of the latest beat.
        var beatTime = 0.0
        var confidence = 0.0
        var feel = MusicFeel()
        var isAudible = false
        /// Every sample so far has been exactly zero, which is what a denied permission looks like.
        var onlyZeros = true
    }

    enum Failure: Error { case tap(OSStatus), format(OSStatus), device(OSStatus), start(OSStatus) }

    private let queue = DispatchQueue(label: "dancify.audio", qos: .userInteractive)
    private let shared = OSAllocatedUnfairLock(initialState: Reading())
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    // Touched only on `queue`.
    private var tracker: BeatTracker?

    var reading: Reading { shared.withLock { $0 } }

    func start() throws {
        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        description.name = "Dancify"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        var status = AudioHardwareCreateProcessTap(description, &tap)
        guard status == noErr else { throw Failure.tap(status) }

        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        status = AudioObjectGetPropertyData(tap, &address, 0, nil, &size, &format)
        guard status == noErr, format.mSampleRate > 0 else { stop(); throw Failure.format(status) }

        // A tap is read through a private aggregate device. It deliberately contains no real
        // hardware, so a Bluetooth headset is never switched into microphone mode.
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Dancify Listener",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]
            ],
        ]
        status = AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &device)
        guard status == noErr else { stop(); throw Failure.device(status) }

        let rate = format.mSampleRate
        queue.sync { tracker = BeatTracker(sampleRate: rate) }
        status = AudioDeviceCreateIOProcIDWithBlock(&proc, device, queue) { [weak self] _, input, _, _, _ in
            self?.receive(input)
        }
        guard status == noErr, let proc else { stop(); throw Failure.start(status) }
        status = AudioDeviceStart(device, proc)
        guard status == noErr else { stop(); throw Failure.start(status) }
    }

    func stop() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        proc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        device = AudioObjectID(kAudioObjectUnknown)
        tap = AudioObjectID(kAudioObjectUnknown)
        shared.withLock { $0 = Reading() }
    }

    private func receive(_ input: UnsafePointer<AudioBufferList>) {
        let now = CACurrentMediaTime()
        let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        var mono: [Float] = []
        for buffer in buffers {
            guard let data = buffer.mData, buffer.mNumberChannels > 0 else { continue }
            let channels = Int(buffer.mNumberChannels)
            let count = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count)
            let frames = count / channels
            if mono.isEmpty { mono = [Float](repeating: 0, count: frames) }
            for f in 0..<min(frames, mono.count) {
                var sum: Float = 0
                for c in 0..<channels { sum += samples[f * channels + c] }
                mono[f] += sum / Float(channels)
            }
        }
        guard !mono.isEmpty, tracker != nil else { return }
        let heard = mono.contains { $0 != 0 }
        tracker!.process(mono)
        let beat = tracker!.beat, feel = tracker!.feel, audible = tracker!.silence < 1.2
        shared.withLock {
            $0.bpm = beat?.bpm
            if let beat { $0.beatTime = now - beat.age; $0.confidence = beat.confidence }
            $0.feel = feel
            $0.isAudible = audible
            if heard { $0.onlyZeros = false }
        }
    }
}

enum OutputDevice {
    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static var current: AudioObjectID {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice), id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id)
        return id
    }

    /// Whether any app currently has the speakers running.
    static var isRunning: Bool {
        var a = address(kAudioDevicePropertyDeviceIsRunningSomewhere), on: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(current, &a, 0, nil, &size, &on) == noErr && on != 0
    }
}
