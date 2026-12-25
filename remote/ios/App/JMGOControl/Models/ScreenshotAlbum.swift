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

    /// 把 CIImage（预览帧）编码为 PNG 数据。失败返回 nil（无法编码时调用方回退 ADB）。
    static func png(_ frame: CIImage) throws -> Data? {
        let extent = frame.extent.integral
        guard !extent.isEmpty, extent.size.width >= 1, extent.size.height >= 1 else { return nil }
        // 偶尺寸输出（PNG 编码要求）。
        let w = max(2, Int(extent.size.width) & ~1)
        let h = max(2, Int(extent.size.height) & ~1)
        var renderable = frame
        if w != Int(extent.size.width) || h != Int(extent.size.height) {
            renderable = renderable.transformed(by: CGAffineTransform(scaleX: CGFloat(w) / extent.size.width, y: CGFloat(h) / extent.size.height))
        }
        let context = CIContext()
        guard let data = context.pngRepresentation(of: renderable, format: .RGBA8,
                                                   colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                   options: [:]) else { return nil }
        return data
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
