import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

// One encoder for a single authorized desktop. ScreenCaptureKit supplies the
// BGRA surface directly. Nothing is read from the display or microphone here.
final class MotionEncoder {
    private let session: VTCompressionSession
    let width: Int
    let height: Int
    let codec: UInt8
    private var counter: Int64 = 0
    private var rate = 0

    init?(width: Int, height: Int, codec: UInt8) {
        guard (codec == 3 || codec == 4),width >= 64,height >= 64,
              width.isMultiple(of: 2),height.isMultiple(of: 2) else { return nil }
        var encoder: VTCompressionSession?
        var spec = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true]
        if codec == 3 {spec[kVTVideoEncoderSpecification_EnableLowLatencyRateControl]=true}
        let type = codec == 4 ? kCMVideoCodecType_HEVC : kCMVideoCodecType_H264
        guard VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
            codecType: type, encoderSpecification: spec as CFDictionary, imageBufferAttributes: nil,
            compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
            compressionSessionOut: &encoder) == noErr, let encoder else { return nil }
        self.session = encoder
        self.width = width
        self.height = height
        self.codec = codec
        let profile = codec == 4 ? kVTProfileLevel_HEVC_Main_AutoLevel : kVTProfileLevel_H264_ConstrainedHigh_AutoLevel
        let settings: [CFString:Any] = [
            kVTCompressionPropertyKey_RealTime: true,
            kVTCompressionPropertyKey_AllowFrameReordering: false,
            kVTCompressionPropertyKey_ProfileLevel: profile,
            kVTCompressionPropertyKey_ExpectedFrameRate: 60,
            kVTCompressionPropertyKey_MaxKeyFrameInterval: 120,
            kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration: 2
        ]
        guard VTSessionSetProperties(encoder,propertyDictionary:settings as CFDictionary)==noErr else { return nil }
        setRate(reduced:false)
        guard VTCompressionSessionPrepareToEncodeFrames(encoder)==noErr else { return nil }
    }

    deinit { VTCompressionSessionInvalidate(session) }

    private func setRate(reduced: Bool) {
        let ideal = max(4_000_000, min(50_000_000, width * height * (codec == 4 ? 4 : 6)))
        let bits = reduced ? max(2_500_000,ideal/3) : ideal
        if bits != rate && VTSessionSetProperty(session,key:kVTCompressionPropertyKey_AverageBitRate,
            value:NSNumber(value:bits)) == noErr { rate = bits }
    }
    // The completion owns its result even if a busy encoder misses the deadline.
    private final class Outcome: @unchecked Sendable {
        let ready = DispatchSemaphore(value:0)
        var sample: CMSampleBuffer?
    }
    func frame(_ surface: CVPixelBuffer, reduced: Bool, refresh: Bool) -> (bytes:Data,key:Bool)? {
        guard CVPixelBufferGetWidth(surface)==width, CVPixelBufferGetHeight(surface)==height else { return nil }
        setRate(reduced:reduced)
        let outcome = Outcome()
        let properties = refresh ? [kVTEncodeFrameOptionKey_ForceKeyFrame:true] as CFDictionary : nil
        let pts = CMTime(value:counter,timescale:60)
        counter += 1
        let status = VTCompressionSessionEncodeFrame(session,imageBuffer:surface,presentationTimeStamp:pts,
            duration:CMTime(value:1,timescale:60),frameProperties:properties,infoFlagsOut:nil) {
                status, flags, sample in
                if status == noErr && !flags.contains(.frameDropped) { outcome.sample = sample }
                outcome.ready.signal()
            }
        guard status==noErr, outcome.ready.wait(timeout:.now() + (refresh ? 0.75 : 0.32)) == .success,
            let sample=outcome.sample, sample.isValid, CMSampleBufferDataIsReady(sample),
            let format=sample.formatDescription, let block=sample.dataBuffer else { return nil }
        let attachments=CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[CFString:Any]]
        let key=attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true
        guard !refresh || key else { return nil }
        let count=CMBlockBufferGetDataLength(block)
        let maxSize=4_194_286
        guard (5...maxSize).contains(count) else { return nil }
        var result=Data()
        result.reserveCapacity(count+256)
        if key {
            // WebCodecs Annex B requires parameter sets on each random access point.
            for i in 0..<(codec==4 ? 3 : 2) {
                var p:UnsafePointer<UInt8>?
                var n=0, length:Int32=0
                let code = codec==4
                    ? CMVideoFormatDescriptionGetHEVCParameterSetAtIndex(format,parameterSetIndex:i,
                        parameterSetPointerOut:&p,parameterSetSizeOut:&n,parameterSetCountOut:nil,nalUnitHeaderLengthOut:&length)
                    : CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format,parameterSetIndex:i,
                        parameterSetPointerOut:&p,parameterSetSizeOut:&n,parameterSetCountOut:nil,nalUnitHeaderLengthOut:&length)
                guard code==noErr, length==4, let p, (1...65536).contains(n) else { return nil }
                result.append(contentsOf:[0,0,0,1])
                result.append(p,count:n)
            }
        }
        let from=result.count
        guard from+count<=maxSize else { return nil }
        result.count += count
        let copied=result.withUnsafeMutableBytes { (bytes:UnsafeMutableRawBufferPointer)->Bool in
            guard let base=bytes.baseAddress, CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:count,
                    destination:base.advanced(by:from))==noErr else { return false }
            var i=from
            while i+4<bytes.count {
                let n=Int(UInt32(bigEndian:bytes.loadUnaligned(fromByteOffset:i,as:UInt32.self)))
                guard n>0, n<=bytes.count-i-4 else { return false }
                bytes.storeBytes(of:UInt32(1).bigEndian,toByteOffset:i,as:UInt32.self)
                i+=n+4
            }
            return i==bytes.count
        }
        return copied ? (result,key) : nil
    }
}
