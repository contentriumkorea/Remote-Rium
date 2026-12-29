import CoreAudio
import CoreMedia
import Foundation

// Only ScreenCaptureKit's output-audio stream is consumed. No microphone input.
enum SystemAudio {
    static func pcm(_ sample: Float) -> Int16 {
        guard sample.isFinite else { return 0 }
        return Int16((min(1, max(-1, sample)) * 32767).rounded()).littleEndian
    }
    static func stereo(_ buffer: CMSampleBuffer) -> Data? {
        guard buffer.isValid, let fmt = buffer.formatDescription,
            let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(fmt)?.pointee,
            asbd.mSampleRate == 48000, asbd.mChannelsPerFrame == 2, asbd.mFormatID == kAudioFormatLinearPCM,
            asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0, asbd.mBitsPerChannel == 32,
            (1...12288).contains(buffer.numSamples)
        else { return nil }
        let n = buffer.numSamples
        return try? buffer.withAudioBufferList { list, _ -> Data? in
            guard list.count == 1 || list.count == 2, let first = list.first?.mData else { return nil }
            let stride = list.count == 1 ? 2 : 1
            guard list.allSatisfy({ $0.mData != nil && $0.mDataByteSize >= n * stride * 4 }) else { return nil }
            let l = first.assumingMemoryBound(to: Float.self)
            let r = stride == 2 ? l.advanced(by: 1) : list[1].mData!.assumingMemoryBound(to: Float.self)
            var data = Data(count: n * 4)
            data.withUnsafeMutableBytes { bytes in
                let out = bytes.bindMemory(to: Int16.self)
                for i in 0..<n {
                    out[2 * i] = pcm(l[i * stride])
                    out[2 * i + 1] = pcm(r[i * stride])
                }
            }
            return data
        }
    }
}
