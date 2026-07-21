import Photos
import UIKit

final class PhotosLibraryService: NSObject, PhotoLibraryService, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private let imageManager = PHCachingImageManager()
    private let analysisImageManager = PHCachingImageManager()
    private let lock = NSLock()
    private var changeHandler: (@Sendable () -> Void)?

    func authorizationStatus() async -> PhotoLibraryAccess {
        Self.mapAuthorization(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    }

    func requestFullAccess() async -> PhotoLibraryAccess {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return Self.mapAuthorization(status)
    }

    func newestAssets(limit: Int, createdAfter: Date?) async throws -> [PhotoAssetRecord] {
        guard await authorizationStatus() == .full else { throw AnalysisError.fullPhotoAccessRequired }
        let options = PHFetchOptions()
        options.fetchLimit = limit
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        if let createdAfter {
            options.predicate = NSPredicate(format: "creationDate > %@", createdAfter as NSDate)
        }
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PhotoAssetRecord] = []
        result.enumerateObjects { asset, _, _ in
            assets.append(PhotoAssetRecord(id: asset.localIdentifier, modificationDate: asset.modificationDate, state: .pending))
        }
        return assets
    }

    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord] {
        guard await authorizationStatus() == .full else { throw AnalysisError.fullPhotoAccessRequired }
        let limitedIdentifiers = Array(identifiers.prefix(AppConstants.maximumInitialAssets))
        let result = PHAsset.fetchAssets(withLocalIdentifiers: limitedIdentifiers, options: nil)
        var recordsByIdentifier: [String: PhotoAssetRecord] = [:]
        result.enumerateObjects { asset, _, _ in
            recordsByIdentifier[asset.localIdentifier] = PhotoAssetRecord(
                id: asset.localIdentifier,
                modificationDate: asset.modificationDate,
                state: .pending
            )
        }
        return limitedIdentifiers.compactMap { recordsByIdentifier[$0] }
    }

    func assetIdentifiers(_ identifiers: Set<String>, createdAfter: Date) async -> Set<String> {
        guard !identifiers.isEmpty, await authorizationStatus() == .full else { return [] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(identifiers), options: nil)
        var recentIdentifiers = Set<String>()
        result.enumerateObjects { asset, _, _ in
            if let creationDate = asset.creationDate, creationDate > createdAfter {
                recentIdentifiers.insert(asset.localIdentifier)
            }
        }
        return recentIdentifiers
    }

    func image(for assetIdentifier: String) async throws -> UIImage {
        guard let asset = fetchAsset(identifier: assetIdentifier) else { throw AnalysisError.imageUnavailable }
        let options = Self.analysisRequestOptions()
        let targetSize = Self.analysisTargetSize(for: asset)
        return try await withCheckedThrowingContinuation { continuation in
            let gate = ContinuationGate()
            analysisImageManager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let degraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                let cancelled = info?[PHImageCancelledKey] as? Bool == true
                let cloudOnly = info?[PHImageResultIsInCloudKey] as? Bool == true
                if let error = info?[PHImageErrorKey] as? Error, gate.claim() {
                    continuation.resume(throwing: error)
                } else if (cancelled || cloudOnly), gate.claim() {
                    continuation.resume(throwing: AnalysisError.imageUnavailable)
                } else if !degraded, let image, gate.claim() {
                    continuation.resume(returning: image.normalizedForPixelCoordinates())
                } else if !degraded, image == nil, gate.claim() {
                    continuation.resume(throwing: AnalysisError.imageUnavailable)
                }
            }
        }
    }

    func startCachingImages(for assetIdentifiers: [String]) async {
        let assets = PHAsset.fetchAssets(
            withLocalIdentifiers: assetIdentifiers,
            options: nil
        )
        assets.enumerateObjects { [analysisImageManager] asset, _, _ in
            analysisImageManager.startCachingImages(
                for: [asset],
                targetSize: Self.analysisTargetSize(for: asset),
                contentMode: .aspectFit,
                options: Self.analysisRequestOptions()
            )
        }
    }

    func stopCachingImages(for assetIdentifiers: [String]) async {
        let assets = PHAsset.fetchAssets(
            withLocalIdentifiers: assetIdentifiers,
            options: nil
        )
        assets.enumerateObjects { [analysisImageManager] asset, _, _ in
            analysisImageManager.stopCachingImages(
                for: [asset],
                targetSize: Self.analysisTargetSize(for: asset),
                contentMode: .aspectFit,
                options: Self.analysisRequestOptions()
            )
        }
    }

    func thumbnail(for assetIdentifier: String, size: CGSize) async -> UIImage? {
        guard let asset = fetchAsset(identifier: assetIdentifier) else { return nil }
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return await withCheckedContinuation { continuation in
            let gate = ContinuationGate()
            imageManager.requestImage(
                for: asset,
                targetSize: size,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let degraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                let failed = info?[PHImageCancelledKey] as? Bool == true
                    || info?[PHImageErrorKey] != nil
                    || info?[PHImageResultIsInCloudKey] as? Bool == true
                if (!degraded || failed), gate.claim() {
                    continuation.resume(returning: failed ? nil : image?.normalizedForPixelCoordinates())
                }
            }
        }
    }

    func createOrFetchAlbum(label: String, knownIdentifier: String?) async throws -> String {
        guard await authorizationStatus() == .full else { throw AnalysisError.fullPhotoAccessRequired }
        if let knownIdentifier,
           PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [knownIdentifier], options: nil).firstObject != nil {
            return knownIdentifier
        }
        let title = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "title == %@", title)
        if let existing = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: options).firstObject {
            return existing.localIdentifier
        }
        var placeholder: PHObjectPlaceholder?
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
            placeholder = request.placeholderForCreatedAssetCollection
        }
        guard let identifier = placeholder?.localIdentifier else {
            throw AnalysisError.invalidModelOutput("앨범 생성 결과")
        }
        return identifier
    }

    func addAssets(_ assetIdentifiers: Set<String>, toAlbum identifier: String) async throws {
        guard !assetIdentifiers.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(assetIdentifiers), options: nil)
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            throw AnalysisError.invalidModelOutput("시스템 앨범 식별자")
        }
        let existing = PHAsset.fetchAssets(in: album, options: nil)
        var existingIDs = Set<String>()
        existing.enumerateObjects { asset, _, _ in existingIDs.insert(asset.localIdentifier) }
        var additions: [PHAsset] = []
        assets.enumerateObjects { asset, _, _ in
            if !existingIDs.contains(asset.localIdentifier) { additions.append(asset) }
        }
        guard !additions.isEmpty else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: album)?.addAssets(additions as NSArray)
        }
    }

    func removeAssets(_ assetIdentifiers: Set<String>, fromAlbum identifier: String) async throws {
        guard !assetIdentifiers.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(assetIdentifiers), options: nil)
        guard assets.count > 0,
              let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject else { return }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: album)?.removeAssets(assets)
        }
    }

    func existingAssetIdentifiers(_ identifiers: Set<String>) async -> Set<String> {
        guard !identifiers.isEmpty else { return [] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(identifiers), options: nil)
        var existing = Set<String>()
        result.enumerateObjects { asset, _, _ in existing.insert(asset.localIdentifier) }
        return existing
    }

    func startObservingChanges(_ handler: @escaping @Sendable () -> Void) async {
        lock.withLock { changeHandler = handler }
        PHPhotoLibrary.shared().register(self)
    }

    func stopObservingChanges() async {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        lock.withLock { changeHandler = nil }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        let handler = lock.withLock { changeHandler }
        handler?()
    }

    private func fetchAsset(identifier: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    private static func analysisRequestOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = false
        options.version = .current
        return options
    }

    private static func analysisTargetSize(for asset: PHAsset) -> CGSize {
        let maxDimension = AppConstants.analysisMaxPixelDimension
        let sourceWidth = CGFloat(asset.pixelWidth)
        let sourceHeight = CGFloat(asset.pixelHeight)
        let scale = min(1, maxDimension / max(sourceWidth, sourceHeight))
        return CGSize(
            width: max(1, sourceWidth * scale),
            height: max(1, sourceHeight * scale)
        )
    }

    private static func mapAuthorization(_ status: PHAuthorizationStatus) -> PhotoLibraryAccess {
        switch status {
        case .authorized: .full
        case .limited: .limited
        case .denied, .restricted: .denied
        case .notDetermined: .notDetermined
        @unknown default: .denied
        }
    }
}

private final class ContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    func claim() -> Bool {
        lock.withLock {
            guard !claimed else { return false }
            claimed = true
            return true
        }
    }
}
