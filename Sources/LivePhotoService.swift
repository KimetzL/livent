import Foundation
import ImageIO
import Photos
import UIKit

struct LivePhotoItem: Identifiable {
    let id: String
    let asset: PHAsset
    var photoSize: Int64 = 0
    var videoSize: Int64 = 0
    var isInspected = false
    var isLocal = true

    var totalSize: Int64 { photoSize + videoSize }
    var estimatedSavings: Int64 { max(0, videoSize) }
}

struct CleanupReport {
    var replaced = 0
    var skipped = 0
    var savedBytes: Int64 = 0
    var replacedIDs: Set<String> = []
    var error: String?
}

enum LivePhotoService {
    private static let minFreeBytes: Int64 = 50 * 1024 * 1024

    static func requestAuthorization() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        return status
    }

    static func fetchLivePhotoItems(includeHidden: Bool = false) -> [LivePhotoItem] {
        let options = PHFetchOptions()
        options.includeHiddenAssets = includeHidden
        options.predicate = NSPredicate(
            format: "(mediaSubtype & %d) != 0",
            PHAssetMediaSubtype.photoLive.rawValue
        )
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]

        let assets = PHAsset.fetchAssets(with: .image, options: options)
        var items: [LivePhotoItem] = []
        items.reserveCapacity(assets.count)
        assets.enumerateObjects { asset, _, _ in
            items.append(LivePhotoItem(id: asset.localIdentifier, asset: asset))
        }
        return items
    }

    static func inspectResources(
        for assets: [PHAsset],
        batchSize: Int = 25,
        onBatch: @escaping ([String: (photo: Int64, video: Int64)?]) async -> Void
    ) async {
        var batch: [String: (photo: Int64, video: Int64)?] = [:]
        batch.reserveCapacity(batchSize)

        for asset in assets {
            if Task.isCancelled { return }
            if let pair = extractLocalPair(for: asset) {
                batch[asset.localIdentifier] = (
                    photo: resourceFileSize(pair.photo),
                    video: resourceFileSize(pair.video)
                )
            } else {
                batch[asset.localIdentifier] = .some(nil)
            }

            if batch.count >= batchSize {
                await onBatch(batch)
                batch.removeAll(keepingCapacity: true)
            }
        }
        if !batch.isEmpty && !Task.isCancelled {
            await onBatch(batch)
        }
    }

    static func process(
        items: [LivePhotoItem],
        moveOriginalsToRecentlyDeleted: Bool = true,
        targetAlbumName: String? = nil,
        onProgress: @escaping @MainActor (Int, Int) -> Void
    ) async -> CleanupReport {
        var report = CleanupReport()
        guard !items.isEmpty else { return report }

        let largestPhoto = items.map(\.photoSize).max() ?? 0
        let requiredBytes = max(minFreeBytes, largestPhoto * 2)
        if let free = availableFreeBytes(), free < requiredBytes {
            let needed = ByteCountFormatter.string(fromByteCount: requiredBytes, countStyle: .file)
            report.error = "Espacio libre insuficiente (se requieren al menos \(needed))."
            return report
        }

        let destinationAlbum: PHAssetCollection?
        if let trimmed = targetAlbumName?.trimmingCharacters(in: .whitespacesAndNewlines),
           !trimmed.isEmpty {
            destinationAlbum = try? await findOrCreateAlbum(named: trimmed)
            if destinationAlbum == nil {
                report.error = "No se pudo abrir ni crear el álbum \"\(trimmed)\"."
                return report
            }
        } else {
            destinationAlbum = nil
        }

        await MainActor.run { UIApplication.shared.isIdleTimerDisabled = true }
        defer {
            Task { @MainActor in UIApplication.shared.isIdleTimerDisabled = false }
        }

        var originalsToDelete: [PHAsset] = []

        for (index, item) in items.enumerated() {
            if Task.isCancelled { break }
            await onProgress(index + 1, items.count)

            do {
                let saved = try await replaceSingle(item, extraAlbum: destinationAlbum)
                report.replaced += 1
                report.savedBytes += saved
                report.replacedIDs.insert(item.id)
                originalsToDelete.append(item.asset)
            } catch {
                report.skipped += 1
            }
        }

        guard moveOriginalsToRecentlyDeleted, !originalsToDelete.isEmpty else { return report }

        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(originalsToDelete as NSArray)
            }
        } catch {
            report.error = "Se crearon \(report.replaced) copias estáticas, pero no se movieron los originales a Eliminado recientemente."
        }

        return report
    }

    private static func replaceSingle(
        _ item: LivePhotoItem,
        extraAlbum: PHAssetCollection?
    ) async throws -> Int64 {
        guard let pair = extractLocalPair(for: item.asset) else {
            throw LivePhotoError.missingLocalPair
        }

        let ext = (pair.photo.originalFilename as NSString).pathExtension
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext.isEmpty ? "heic" : ext)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        try await writeResource(pair.photo, to: tempURL)

        let extractedSize = try fileSize(at: tempURL)
        guard extractedSize > 0, isValidImage(at: tempURL) else {
            throw LivePhotoError.invalidImage
        }

        let originalTotal = item.totalSize
        if originalTotal > 0, extractedSize >= originalTotal {
            throw LivePhotoError.notSmaller
        }

        var targetAlbums = editableAlbumsContaining(item.asset)
        if let extraAlbum,
           !targetAlbums.contains(where: { $0.localIdentifier == extraAlbum.localIdentifier }) {
            targetAlbums.append(extraAlbum)
        }

        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            if !pair.photo.originalFilename.isEmpty {
                options.originalFilename = pair.photo.originalFilename
            }
            if !pair.photo.uniformTypeIdentifier.isEmpty {
                options.uniformTypeIdentifier = pair.photo.uniformTypeIdentifier
            }

            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: tempURL, options: options)
            request.creationDate = item.asset.creationDate
            request.location = item.asset.location
            request.isFavorite = item.asset.isFavorite
            request.isHidden = item.asset.isHidden

            guard let placeholder = request.placeholderForCreatedAsset else { return }
            let assets = [placeholder] as NSArray
            for album in targetAlbums {
                PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
            }
        }

        return originalTotal > 0 ? max(0, originalTotal - extractedSize) : item.estimatedSavings
    }

    private static func findOrCreateAlbum(named title: String) async throws -> PHAssetCollection {
        let fetchOptions = PHFetchOptions()
        fetchOptions.predicate = NSPredicate(format: "title == %@", title)
        let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: fetchOptions)
        if let album = existing.firstObject {
            return album
        }

        var localID: String?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            localID = request.placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let localID,
              let created = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [localID], options: nil).firstObject else {
            throw LivePhotoError.creationFailed
        }
        return created
    }

    private static func extractLocalPair(
        for asset: PHAsset
    ) -> (photo: PHAssetResource, video: PHAssetResource)? {
        let resources = PHAssetResource.assetResources(for: asset)
        let fullPhoto = resources.first { $0.type == .fullSizePhoto }
        let photo = fullPhoto ?? resources.first { $0.type == .photo }
        let video = (fullPhoto != nil ? resources.first { $0.type == .fullSizePairedVideo } : nil)
            ?? resources.first { $0.type == .pairedVideo }

        guard let photo, let video,
              isLocallyAvailable(photo),
              isLocallyAvailable(video) else {
            return nil
        }
        return (photo, video)
    }

    private static func writeResource(_ resource: PHAssetResource, to url: URL) async throws {
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = false

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHAssetResourceManager.default().writeData(for: resource, toFile: url, options: options) { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private static func isValidImage(at url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(source) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else {
            return false
        }
        return width > 0 && height > 0
    }

    static func editableAlbumsContaining(_ asset: PHAsset) -> [PHAssetCollection] {
        let fetched = PHAssetCollection.fetchAssetCollectionsContaining(asset, with: .album, options: nil)
        var albums: [PHAssetCollection] = []
        fetched.enumerateObjects { collection, _, _ in
            if collection.canPerform(.addContent) {
                albums.append(collection)
            }
        }
        return albums
    }

    private static func isLocallyAvailable(_ resource: PHAssetResource) -> Bool {
        // shortcut: private KVC key (personal sideloaded app); upgrade if Apple removes it or App Store submission happens
        (resource.value(forKey: "locallyAvailable") as? Bool) ?? true
    }

    private static func resourceFileSize(_ resource: PHAssetResource) -> Int64 {
        // shortcut: private KVC key for pre-extraction estimate; real savings are recomputed after writing to tmp
        (resource.value(forKey: "fileSize") as? NSNumber)?.int64Value ?? 0
    }

    private static func fileSize(at url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values.fileSize ?? 0)
    }

    static func availableFreeBytes() -> Int64? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try? url.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey
        ])
        if let important = values?.volumeAvailableCapacityForImportantUsage {
            return important
        }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    private enum LivePhotoError: Error {
        case missingLocalPair
        case invalidImage
        case notSmaller
        case creationFailed
    }
}
