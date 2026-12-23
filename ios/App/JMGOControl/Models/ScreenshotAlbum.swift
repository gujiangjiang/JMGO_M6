import Photos

enum ScreenshotAlbum {
    private static let title = "坚果遥控器"
    private static let queue = DispatchQueue(label: "JMGO.ScreenshotAlbum")

    static func save(_ png: Data) async -> String {
        let access = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        let useAlbum = access == .authorized
        guard useAlbum || access == .limited || PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized else {
            return "截图未保存，请在设置中允许添加照片"
        }
        // 串行查找和创建，避免首次连续截图时创建多个同名相册。
        return await withCheckedContinuation { continuation in
            queue.async {
                do {
                    try write(png, useAlbum: useAlbum)
                    continuation.resume(returning: useAlbum ? "截图已保存到「\(title)」相册" : "截图已保存到照片图库，允许完全访问后可使用「\(title)」相册")
                } catch {
                    continuation.resume(returning: "截图保存失败，请检查照片权限和可用空间")
                }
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
