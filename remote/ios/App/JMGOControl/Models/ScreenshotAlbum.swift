import CoreImage
import Photos

enum ScreenshotAlbum {
    private static let title = "坚果遥控器"
    private static let queue = DispatchQueue(label: "JMGO.ScreenshotAlbum")

    static func save(_ png: Data) async -> String {
        let access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        let useAlbum = access == .authorized
        guard useAlbum || access == .limited || PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized else {
            return L("photo_permission")
        }
        // 串行查找和创建，避免首次连续截图时创建多个同名相册。
        return await withCheckedContinuation { continuation in
            queue.async {
                do {
                    try write(png, useAlbum: useAlbum)
                    continuation.resume(returning: useAlbum ? L("live_saved") : L("photo_limited", title))
                } catch {
                    continuation.resume(returning: L("photo_error"))
                }
            }
        }
    }

    private static let context = CIContext()

    /// 在相册队列编码原尺寸 PNG，避免阻塞界面和画中画渲染。
    static func png(_ frame: CIImage) async -> Data? {
        await withCheckedContinuation { continuation in
            queue.async {
                let data = context.pngRepresentation(of: frame, format: .RGBA8,
                    colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, options: [:])
                continuation.resume(returning: data)
            }
        }
    }

    private static func write(_ png: Data, useAlbum: Bool) throws {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", title)
        let album = useAlbum ? PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject : nil
        var added = false
        try PHPhotoLibrary.shared().performChangesAndWait {
            var collection: PHAssetCollectionChangeRequest?
            if let album {
                guard let request = PHAssetCollectionChangeRequest(for: album) else { return }
                collection = request
            } else if useAlbum {
                collection = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            }
            let asset = PHAssetCreationRequest.forAsset()
            asset.addResource(with: .photo, data: png, options: nil)
            guard let placeholder = asset.placeholderForCreatedAsset else { return }
            collection?.addAssets([placeholder] as NSArray)
            added = true
        }
        if !added { throw CocoaError(.fileWriteUnknown) }
    }
}
