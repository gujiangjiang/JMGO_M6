import Foundation
import VideoToolbox
import CoreImage

/// Android screenrecord 输出 Annex B。ADB 分包可以切在起始码或任意 slice 中间。
final class LiveDecoder {
    private var nal = Data(), zeros = 0, started = false
    private var sps = Data(), pps = Data(), picture = Data()
    private var format: CMVideoFormatDescription?
    private var decoder: VTDecompressionSession?
    private let display: (CVPixelBuffer) -> Void
    private var lastFrame = DispatchTime.now()
    private(set) var count = 0

    init(display: @escaping (CVPixelBuffer) -> Void) { self.display = display }
    deinit { reset() }
    private func reset() {
        if let decoder { VTDecompressionSessionInvalidate(decoder) }
        decoder = nil; format = nil
    }

    func append(_ bytes: Data) throws {
        guard DispatchTime.now() < lastFrame + 8 else { throw ADBError.response }
        for byte in bytes {
            if byte == 0 { zeros += 1; continue }
            guard zeros < 2097152 else { throw ADBError.response }
            if byte == 1 && zeros >= 2 {
                if !nal.isEmpty { try accept(nal); nal = Data() }
                started = true
            } else if started {
                guard nal.count + zeros < 2097152 else { throw ADBError.response }
                if zeros > 0 { nal.append(Data(count: zeros)) }
                nal.append(byte)
                // first_mb_in_slice == 0 标志新画面，可立即提交上一帧。
                if nal.count == 2 {
                    let type = nal[0] & 31
                    if (type == 1 || type == 5) && nal[1] & 128 != 0 { try flush() }
                }
            }
            zeros = 0
        }
    }

    func finish() throws {
        if !nal.isEmpty { try accept(nal); nal = Data() }
        try flush()
        guard count > 0 else { throw ADBError.response }
    }

    private func accept(_ unit: Data) throws {
        switch unit[0] & 31 {
        case 7, 8:
            try flush()
            if unit[0] & 31 == 7 {
                if unit != sps { reset(); sps = unit }
            } else if unit != pps { reset(); pps = unit }
        case 9: try flush()
        case 1, 5:
            guard picture.count + unit.count < 4194304 else { throw ADBError.response }
            var size = UInt32(unit.count).bigEndian
            withUnsafeBytes(of: &size) { picture.append(contentsOf: $0) }
            picture.append(unit)
        default: break
        }
    }

    private func prepare() throws {
        guard !sps.isEmpty, !pps.isEmpty else { throw ADBError.response }
        let status = sps.withUnsafeBytes { (a: UnsafeRawBufferPointer) in
            pps.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
                CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator: nil, parameterSetCount: 2,
                    parameterSetPointers: [a.bindMemory(to: UInt8.self).baseAddress!, b.bindMemory(to: UInt8.self).baseAddress!],
                    parameterSetSizes: [a.count, b.count], nalUnitHeaderLength: 4, formatDescriptionOut: &format)
            }
        }
        guard status == noErr, let format else { throw ADBError.response }
        let size = CMVideoFormatDescriptionGetDimensions(format)
        guard size.width > 0, size.height > 0, max(size.width, size.height) <= 1920, min(size.width, size.height) <= 1080,
              VTDecompressionSessionCreate(allocator: nil, formatDescription: format,
                  decoderSpecification: nil, imageBufferAttributes: nil, outputCallback: nil,
                  decompressionSessionOut: &decoder) == noErr, let decoder else { throw ADBError.response }
        VTSessionSetProperty(decoder, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
    }

    private func flush() throws {
        guard !picture.isEmpty else { return }
        if decoder == nil { try prepare() }
        let length = picture.count
        var block: CMBlockBuffer?, sample: CMSampleBuffer?
        guard let decoder, let format,
              CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: length,
                  blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: length,
                  flags: 0, blockBufferOut: &block) == noErr, let block,
              picture.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                  offsetIntoDestination: 0, dataLength: length) }) == noErr,
              CMSampleBufferCreateReady(allocator: nil, dataBuffer: block, formatDescription: format,
                  sampleCount: 1, sampleTimingEntryCount: 0, sampleTimingArray: nil,
                  sampleSizeEntryCount: 1, sampleSizeArray: [length], sampleBufferOut: &sample) == noErr,
              let sample else { throw ADBError.response }
        picture = Data()
        // 同步解码，不在主线程等待。只交付最新的已解码帧。
        let status = VTDecompressionSessionDecodeFrame(decoder, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
            [weak self] status, _, buffer, _, _ in
            guard status == noErr, let buffer, let self else { return }
            self.count += 1; self.lastFrame = .now(); self.display(buffer)
        }
        guard status == noErr else { throw ADBError.response }
    }
}

extension DirectADB {
    /// 兼容模式复用原有视频显示层和画中画，避免启动 screenrecord。
    public func captureFrame(context: CIContext) async throws -> CVPixelBuffer {
        let bytes = try await screenshot()
        guard let image = CIImage(data: bytes), (1...4096).contains(image.extent.width),
              (1...4096).contains(image.extent.height) else { throw ADBError.response }
        var output: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]]
        guard CVPixelBufferCreate(nil, Int(image.extent.width), Int(image.extent.height),
              kCVPixelFormatType_32BGRA, attributes as CFDictionary, &output) == kCVReturnSuccess,
              let output else { throw ADBError.response }
        context.render(image, to: output)
        return output
    }

    public func frames(hd: Bool, display: ProjectorDisplay? = nil) -> AsyncThrowingStream<CGImage, Error> {
        let context = CIContext(options: [.cacheIntermediates: false])
        return videoFrames(hd: hd, display: display) { buffer in
            let ci = CIImage(cvPixelBuffer: buffer)
            return context.createCGImage(ci, from: ci.extent)
        }
    }

    public func pixelBuffers(hd: Bool, display: ProjectorDisplay?) -> AsyncThrowingStream<CVPixelBuffer, Error> {
        videoFrames(hd: hd, display: display) { $0 }
    }

    private func videoFrames<T>(hd: Bool, display: ProjectorDisplay?, convert: @escaping (CVPixelBuffer) -> T?) -> AsyncThrowingStream<T, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(1)) { output in
            let worker = Task {
                do {
                    while !Task.isCancelled {
                        let decoder = LiveDecoder { if let frame = convert($0) { output.yield(frame) } }
                        try await streamVideo(hd: hd, display: display, consume: decoder.append)
                        try decoder.finish()
                        guard decoder.count >= 2 else { throw ADBError.response }
                    }
                    output.finish()
                } catch { output.finish(throwing: error) }
            }
            output.onTermination = { _ in worker.cancel(); self.cancel() }
        }
    }
}
