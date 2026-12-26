import AVKit
import JmgoRemoteCore
import SwiftUI

final class VideoSurface: UIView {
    override class var layerClass: AnyClass { AVSampleBufferDisplayLayer.self }
    var video: AVSampleBufferDisplayLayer { layer as! AVSampleBufferDisplayLayer }
}

struct LiveSurface: UIViewRepresentable {
    let picture: LivePicture
    func makeUIView(context: Context) -> VideoSurface { picture.surface }
    func updateUIView(_ view: VideoSurface, context: Context) {}
}

/// 内嵌、全屏和系统画中画共用 VideoToolbox 解码结果。
@MainActor
final class LivePicture: NSObject, ObservableObject,
    @preconcurrency AVPictureInPictureControllerDelegate,
    @preconcurrency AVPictureInPictureSampleBufferPlaybackDelegate {
    // 只弱引用当前播放器，避免全局缓存长期持有视频缓冲区。
    private static weak var source: LivePicture?
    static var inPictureInPicture: Bool { source?.floating == true }
    private var frameIP = ""
    private var renderedAt = ContinuousClock.now

    static func freshFrame(for ip: String) -> CIImage? {
        guard let source, source.frameIP == ip,
              source.renderedAt.duration(to: .now) <= .seconds(3) else { return nil }
        return source.latestFrame
    }

    let surface = VideoSurface()
    @Published private(set) var floating = false
    private var dismissMessage: Task<Void, Never>?
    @Published var message = "" {
        didSet {
            dismissMessage?.cancel()
            guard !message.isEmpty else { return }
            dismissMessage = Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                guard !Task.isCancelled else { return }
                self?.message = ""
            }
        }
    }
    private var controller: AVPictureInPictureController?
    private var audioActive = false
    var playback: ((Bool) -> Void)?
    var playing = false { didSet { controller?.invalidatePlaybackState() } }
    /// 最近一帧（截图用）；render() 每次更新，reset() 清空。
    private(set) var latestFrame: CIImage? = nil

    override init() {
        super.init()
        // 系统画中画切换时会调整视频视图，触摸始终交给 SwiftUI 控制层。
        surface.isUserInteractionEnabled = false
        surface.video.videoGravity = .resizeAspect
        guard AVPictureInPictureController.isPictureInPictureSupported() else { return }
        let source = AVPictureInPictureController.ContentSource(sampleBufferDisplayLayer: surface.video, playbackDelegate: self)
        controller = AVPictureInPictureController(contentSource: source)
        controller?.delegate = self
        controller?.requiresLinearPlayback = true
    }

    func render(_ buffer: CVPixelBuffer, ip: String) {
        let ci = CIImage(cvPixelBuffer: buffer)
        latestFrame = ci
        frameIP = ip
        renderedAt = .now
        LivePicture.source = self
        let renderer = surface.video.sampleBufferRenderer
        if renderer.status == .failed { renderer.flush() }
        guard renderer.isReadyForMoreMediaData else { return }
        var format: CMVideoFormatDescription?, sample: CMSampleBuffer?
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        guard CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: buffer, formatDescriptionOut: &format) == noErr,
              let format, CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: buffer, formatDescription: format,
                sampleTiming: &timing, sampleBufferOut: &sample) == noErr, let sample else { return }
        if let array = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
            let flags = unsafeBitCast(CFArrayGetValueAtIndex(array, 0), to: NSMutableDictionary.self)
            flags[kCMSampleAttachmentKey_DisplayImmediately] = true
        }
        renderer.enqueue(sample)
    }

    func start() {
        guard let controller else { message = L("pip_unavailable"); return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: .mixWithOthers)
            try session.setActive(true)
            audioActive = true
        } catch { message = L("pip_audio"); return }
        guard controller.isPictureInPicturePossible else {
            releaseAudio(); message = L("pip_error"); return
        }
        message = ""
        floating = true
        controller.startPictureInPicture()
    }

    private func releaseAudio() {
        if floating && UIApplication.shared.applicationState == .background { ADBLink.shared.setForeground(false) }
        floating = false
        if audioActive {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            audioActive = false
        }
    }

    func discardSnapshot() {
        latestFrame = nil
        if LivePicture.source === self { LivePicture.source = nil }
    }

    func reset(keepFrame: Bool = false) {
        playback = nil
        controller?.stopPictureInPicture()
        releaseAudio()
        if !keepFrame { surface.video.sampleBufferRenderer.flush(removingDisplayedImage: true) }
        if !keepFrame { discardSnapshot() }
        message = ""
    }

    func pictureInPictureController(_ controller: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        // 播放器一直保留在遥控页面，无需重新创建视频视图。
        completionHandler(surface.window != nil)
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) { releaseAudio() }
    func pictureInPictureController(_ controller: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        guard floating else { return }
        releaseAudio(); message = L("pip_error")
    }
    func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) { playback?(playing) }
    func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool { !playing }
    func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }
    func pictureInPictureController(_ controller: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}
    func pictureInPictureController(_ controller: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion: @escaping () -> Void) { completion() }
}
