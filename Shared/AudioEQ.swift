import AVFoundation
import Foundation
import MediaToolbox

/// 5 段峰值 EQ，通过 MTAudioProcessingTap 挂到 AVPlayerItem 上，
/// 实现本地音效滤镜预设。增益可在播放中实时修改。
final class AudioEQProcessor {
    private let lock = NSLock()
    private var gains: [Float] = [0, 0, 0, 0, 0]
    private var gainsVersion = 0

    // 以下状态只在音频渲染线程访问
    private var sampleRate: Double = 44100
    private var coefficients: [(b0: Float, b1: Float, b2: Float, a1: Float, a2: Float)] = []
    private var appliedVersion = -1
    private var appliedSampleRate: Double = 0
    // [声道][频段] 的 biquad 状态
    private var state: [[(x1: Float, x2: Float, y1: Float, y2: Float)]] =
        Array(repeating: Array(repeating: (0, 0, 0, 0), count: 5), count: 2)

    private static let frequencies: [Double] = [60, 230, 910, 3600, 14000]

    func setGains(_ newGains: [Float]) {
        lock.lock()
        gains = Array(newGains.prefix(5)) + Array(repeating: 0, count: max(0, 5 - newGains.count))
        gainsVersion += 1
        lock.unlock()
    }

    func makeTap() -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passRetained(self).toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                Unmanaged<AudioEQProcessor>.fromOpaque(storage).release()
            },
            prepare: { tap, _, processingFormat in
                let processor = Unmanaged<AudioEQProcessor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                processor.sampleRate = processingFormat.pointee.mSampleRate
            },
            unprepare: { _ in },
            process: { tap, numberFrames, flags, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, numberFrames, bufferListInOut, flagsOut, nil, numberFramesOut)
                guard status == noErr else { return }
                let processor = Unmanaged<AudioEQProcessor>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
                processor.process(bufferList: bufferListInOut, frames: Int(numberFramesOut.pointee))
                _ = flags
            }
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        return status == noErr ? tap : nil
    }

    private func refreshCoefficientsIfNeeded() {
        lock.lock()
        let currentGains = gains
        let version = gainsVersion
        lock.unlock()
        guard version != appliedVersion || sampleRate != appliedSampleRate else { return }
        appliedVersion = version
        appliedSampleRate = sampleRate
        coefficients = zip(Self.frequencies, currentGains).map { frequency, gainDB in
            Self.peakingCoefficients(frequency: frequency, gainDB: Double(gainDB), sampleRate: sampleRate)
        }
    }

    private static func peakingCoefficients(frequency: Double, gainDB: Double, sampleRate: Double)
        -> (b0: Float, b1: Float, b2: Float, a1: Float, a2: Float) {
        guard gainDB != 0, sampleRate > 0, frequency < sampleRate / 2 else { return (1, 0, 0, 0, 0) }
        let a = pow(10.0, gainDB / 40.0)
        let omega = 2.0 * Double.pi * frequency / sampleRate
        let alpha = sin(omega) / (2.0 * 1.0) // Q = 1
        let cosOmega = cos(omega)
        let b0 = 1.0 + alpha * a
        let b1 = -2.0 * cosOmega
        let b2 = 1.0 - alpha * a
        let a0 = 1.0 + alpha / a
        let a1 = -2.0 * cosOmega
        let a2 = 1.0 - alpha / a
        return (Float(b0 / a0), Float(b1 / a0), Float(b2 / a0), Float(a1 / a0), Float(a2 / a0))
    }

    private func process(bufferList: UnsafeMutablePointer<AudioBufferList>, frames: Int) {
        refreshCoefficientsIfNeeded()
        guard coefficients.count == 5, frames > 0 else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        for (bufferIndex, buffer) in buffers.enumerated() {
            guard let data = buffer.mData else { continue }
            let channels = max(1, Int(buffer.mNumberChannels))
            let samples = data.assumingMemoryBound(to: Float.self)
            let totalSamples = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
            for channel in 0..<channels {
                let stateChannel = min(buffers.count > 1 ? bufferIndex : channel, 1)
                var frame = 0
                while frame < frames {
                    let sampleIndex = frame * channels + channel
                    guard sampleIndex < totalSamples else { break }
                    var value = samples[sampleIndex]
                    for band in 0..<5 {
                        let c = coefficients[band]
                        var s = state[stateChannel][band]
                        let output = c.b0 * value + c.b1 * s.x1 + c.b2 * s.x2 - c.a1 * s.y1 - c.a2 * s.y2
                        s.x2 = s.x1
                        s.x1 = value
                        s.y2 = s.y1
                        s.y1 = output
                        state[stateChannel][band] = s
                        value = output
                    }
                    // 软限幅，避免增益叠加后爆音
                    samples[sampleIndex] = max(-1, min(1, value))
                    frame += 1
                }
            }
        }
    }
}
