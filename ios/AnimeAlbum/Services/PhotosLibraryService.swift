import Photos
import UIKit
import UniformTypeIdentifiers

/// PhotoKit invokes callbacks on framework-managed queues. Mutable observer
/// state is protected by `lock`; image managers are only used through PhotoKit's
/// thread-safe request and caching APIs.
final class PhotosLibraryService: NSObject, PhotoLibraryService, PHPhotoLibraryChangeObserver, @unchecked Sendable {
    private enum CachingAction {
        case start
        case stop
    }

    private let imageManager = PHCachingImageManager()
    private let analysisImageManager = PHCachingImageManager()
    private let pdqImageManager = PHCachingImageManager()
    private let pdqImageRequestOptions = PhotosLibraryService
        .makePDQRequestOptions()
    private let lock = NSLock()
    private var changeHandler: (@Sendable () -> Void)?
    private var observedAssets: PHFetchResult<PHAsset>?
}

// MARK: - Authorization and asset queries

extension PhotosLibraryService {

    static func currentAuthorizationStatus() -> PhotoLibraryAccess {
        mapAuthorization(
            PHPhotoLibrary.authorizationStatus(for: .readWrite)
        )
    }

    func authorizationStatus() async -> PhotoLibraryAccess {
        Self.currentAuthorizationStatus()
    }

    func requestFullAccess() async -> PhotoLibraryAccess {
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        return Self.mapAuthorization(status)
    }

    func assetsCreated(after cursor: PhotoSyncCursor) async throws -> [PhotoAssetRecord] {
        guard await authorizationStatus() == .full else { throw AnalysisError.fullPhotoAccessRequired }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: true)]
        options.predicate = NSPredicate(
            format: "creationDate >= %@",
            cursor.creationDate as NSDate
        )
        let result = PHAsset.fetchAssets(with: .image, options: options)
        var assets: [PhotoAssetRecord] = []
        result.enumerateObjects { asset, _, _ in
            guard let creationDate = asset.creationDate else { return }
            if creationDate == cursor.creationDate,
               cursor.processedIdentifiersAtDate.contains(asset.localIdentifier) {
                return
            }
            assets.append(PhotoAssetRecord(
                id: asset.localIdentifier,
                creationDate: creationDate,
                modificationDate: asset.modificationDate,
                state: .pending
            ))
        }
        return assets
    }

    func assets(identifiers: [String]) async throws -> [PhotoAssetRecord] {
        guard await authorizationStatus() == .full else { throw AnalysisError.fullPhotoAccessRequired }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: identifiers, options: nil)
        var recordsByIdentifier: [String: PhotoAssetRecord] = [:]
        result.enumerateObjects { asset, _, _ in
            recordsByIdentifier[asset.localIdentifier] = PhotoAssetRecord(
                id: asset.localIdentifier,
                creationDate: asset.creationDate,
                modificationDate: asset.modificationDate,
                state: .pending
            )
        }
        return identifiers.compactMap { recordsByIdentifier[$0] }
    }

    func assetDetails(identifiers: [String]) async throws -> [PhotoAssetDetails] {
        guard await authorizationStatus() == .full else {
            throw AnalysisError.fullPhotoAccessRequired
        }
        var detailsByIdentifier: [String: PhotoAssetDetails] = [:]
        let result = PHAsset.fetchAssets(
            withLocalIdentifiers: identifiers,
            options: nil
        )
        result.enumerateObjects { asset, _, _ in
            let resource = PHAssetResource.assetResources(for: asset)
                .first {
                    $0.type == .photo
                        || $0.type == .fullSizePhoto
                        || $0.type == .adjustmentBasePhoto
                }
            let filenameExtension = resource.map {
                URL(fileURLWithPath: $0.originalFilename)
                    .pathExtension
                    .uppercased()
            }
            let preferredExtension = resource
                .flatMap { UTType($0.uniformTypeIdentifier) }
                .flatMap(\.preferredFilenameExtension)?
                .uppercased()
            detailsByIdentifier[asset.localIdentifier] = PhotoAssetDetails(
                assetIdentifier: asset.localIdentifier,
                pixelWidth: asset.pixelWidth,
                pixelHeight: asset.pixelHeight,
                format: filenameExtension.flatMap {
                    $0.isEmpty ? nil : $0
                } ?? preferredExtension ?? "이미지",
                creationDate: asset.creationDate
            )
        }
        return identifiers.compactMap { detailsByIdentifier[$0] }
    }

}

// MARK: - Image requests and caching

extension PhotosLibraryService {
    func image(for assetIdentifier: String) async throws -> UIImage {
        try await requestedImage(
            for: assetIdentifier,
            manager: analysisImageManager,
            targetSize: Self.analysisTargetSize,
            options: Self.analysisRequestOptions()
        )
    }

    func pdqImage(for assetIdentifier: String) async throws -> UIImage {
        try await requestedImage(
            for: assetIdentifier,
            manager: pdqImageManager,
            targetSize: Self.pdqTargetSize,
            options: pdqImageRequestOptions
        )
    }

    func pdqImages(for assetIdentifiers: [String]) async throws
        -> [PDQImageSource] {
        let assetsByIdentifier = Dictionary(
            uniqueKeysWithValues: fetchedAssets(
                identifiers: assetIdentifiers
            ).map { ($0.localIdentifier, $0) }
        )
        guard assetIdentifiers.allSatisfy({
            assetsByIdentifier[$0] != nil
        }) else {
            throw AnalysisError.imageUnavailable
        }

        return try await withThrowingTaskGroup(
            of: PDQImageSource.self
        ) { group in
            for assetIdentifier in assetIdentifiers {
                guard let asset = assetsByIdentifier[assetIdentifier] else {
                    continue
                }
                group.addTask(priority: .userInitiated) {
                    [pdqImageManager, pdqImageRequestOptions] in
                    PDQImageSource(
                        assetIdentifier: assetIdentifier,
                        image: try await Self.requestedImage(
                            for: asset,
                            manager: pdqImageManager,
                            targetSize: Self.pdqTargetSize,
                            options: pdqImageRequestOptions
                        )
                    )
                }
            }
            var imagesByIdentifier: [String: PDQImageSource] = [:]
            for try await image in group {
                imagesByIdentifier[image.assetIdentifier] = image
            }
            return assetIdentifiers.compactMap {
                imagesByIdentifier[$0]
            }
        }
    }

    private func requestedImage(
        for assetIdentifier: String,
        manager: PHCachingImageManager,
        targetSize: CGSize,
        options: PHImageRequestOptions
    ) async throws -> UIImage {
        guard let asset = fetchAsset(identifier: assetIdentifier) else { throw AnalysisError.imageUnavailable }
        return try await Self.requestedImage(
            for: asset,
            manager: manager,
            targetSize: targetSize,
            options: options
        )
    }

    private static func requestedImage(
        for asset: PHAsset,
        manager: PHCachingImageManager,
        targetSize: CGSize,
        options: PHImageRequestOptions
    ) async throws -> UIImage {
        let requestState = PhotoImageRequestState<Result<UIImage, Error>>(
            cancellationOutput: .failure(CancellationError())
        )
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let shouldStart = requestState.attach { result in
                    continuation.resume(with: result)
                }
                guard shouldStart else { return }
                let requestID = manager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFit,
                    options: options
                ) { image, info in
                    if let error = info?[PHImageErrorKey] as? Error {
                        requestState.complete(.failure(error))
                        return
                    }
                    let degraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                    let cancelled = info?[PHImageCancelledKey] as? Bool == true
                    let cloudOnly = info?[PHImageResultIsInCloudKey] as? Bool == true
                    if cancelled {
                        requestState.complete(.failure(CancellationError()))
                    } else if cloudOnly {
                        requestState.complete(
                            .failure(AnalysisError.imageUnavailable)
                        )
                    } else if !degraded, let image {
                        requestState.complete(
                            .success(image.normalizedForPixelCoordinates())
                        )
                    } else if !degraded {
                        requestState.complete(
                            .failure(AnalysisError.imageUnavailable)
                        )
                    }
                }
                requestState.setRequestID(requestID, manager: manager)
            }
        } onCancel: {
            requestState.cancel(manager: manager)
        }
    }

    func startCachingImages(for assetIdentifiers: [String]) async {
        updateAnalysisImageCaching(
            for: assetIdentifiers,
            action: .start
        )
    }

    func stopCachingImages(for assetIdentifiers: [String]) async {
        updateAnalysisImageCaching(
            for: assetIdentifiers,
            action: .stop
        )
    }

    func startCachingPDQImages(for assetIdentifiers: [String]) async {
        updatePDQImageCaching(for: assetIdentifiers, action: .start)
    }

    func stopCachingPDQImages(for assetIdentifiers: [String]) async {
        updatePDQImageCaching(for: assetIdentifiers, action: .stop)
    }

    func startCachingThumbnails(
        _ requests: [PhotoThumbnailCacheRequest]
    ) async {
        updateThumbnailCaching(for: requests, action: .start)
    }

    func stopCachingThumbnails(
        _ requests: [PhotoThumbnailCacheRequest]
    ) async {
        updateThumbnailCaching(for: requests, action: .stop)
    }

    func thumbnail(for assetIdentifier: String, size: CGSize) async -> UIImage? {
        guard let asset = fetchAsset(identifier: assetIdentifier) else { return nil }
        let targetSize = CGSize(
            width: min(size.width, CGFloat(asset.pixelWidth)),
            height: min(size.height, CGFloat(asset.pixelHeight))
        )
        guard targetSize.width > 0, targetSize.height > 0 else { return nil }
        let options = Self.thumbnailRequestOptions()
        let requestState = PhotoImageRequestState<UIImage?>(
            cancellationOutput: nil
        )
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let shouldStart = requestState.attach { image in
                    continuation.resume(returning: image)
                }
                guard shouldStart else { return }
                let requestID = imageManager.requestImage(
                    for: asset,
                    targetSize: targetSize,
                    contentMode: .aspectFit,
                    options: options
                ) { image, info in
                    let degraded = info?[PHImageResultIsDegradedKey] as? Bool ?? false
                    let failed = info?[PHImageCancelledKey] as? Bool == true
                        || info?[PHImageErrorKey] != nil
                        || info?[PHImageResultIsInCloudKey] as? Bool == true
                    if failed {
                        requestState.complete(nil)
                    } else if !degraded {
                        requestState.complete(
                            image?.normalizedForPixelCoordinates()
                        )
                    }
                }
                requestState.setRequestID(requestID, manager: imageManager)
            }
        } onCancel: {
            requestState.cancel(manager: imageManager)
        }
    }

    func thumbnailUpdates(
        for assetIdentifier: String,
        size: CGSize
    ) -> AsyncStream<PhotoThumbnailUpdate> {
        guard let asset = fetchAsset(identifier: assetIdentifier) else {
            return AsyncStream { $0.finish() }
        }
        let targetSize = CGSize(
            width: min(size.width, CGFloat(asset.pixelWidth)),
            height: min(size.height, CGFloat(asset.pixelHeight))
        )
        guard targetSize.width > 0, targetSize.height > 0 else {
            return AsyncStream { $0.finish() }
        }
        // PhotoKit may deliver a degraded preview before its final image in
        // opportunistic mode. Surface both results and finish only on final.
        let options = Self.thumbnailRequestOptions()
        options.isNetworkAccessAllowed = true
        let manager = imageManager

        return AsyncStream(bufferingPolicy: .bufferingNewest(1)) {
            continuation in
            let requestState = PhotoImageRequestState<Void>(
                cancellationOutput: ()
            )
            continuation.onTermination = { _ in
                requestState.cancel(manager: manager)
            }
            let shouldStart = requestState.attach {
                continuation.finish()
            }
            guard shouldStart else { return }
            let requestID = manager.requestImage(
                for: asset,
                targetSize: targetSize,
                contentMode: .aspectFit,
                options: options
            ) { image, info in
                let degraded = info?[PHImageResultIsDegradedKey] as? Bool
                    ?? false
                let failed = info?[PHImageCancelledKey] as? Bool == true
                    || info?[PHImageErrorKey] != nil
                    || info?[PHImageResultIsInCloudKey] as? Bool == true
                if failed {
                    requestState.complete(())
                    return
                }
                if let image {
                    continuation.yield(
                        PhotoThumbnailUpdate(
                            image: image.normalizedForPixelCoordinates(),
                            isFinal: !degraded
                        )
                    )
                }
                if !degraded {
                    requestState.complete(())
                }
            }
            requestState.setRequestID(requestID, manager: manager)
        }
    }

}

// MARK: - Album mutations

extension PhotosLibraryService {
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

    func renameAlbum(_ identifier: String, to label: String) async throws {
        guard await authorizationStatus() == .full else {
            throw AnalysisError.fullPhotoAccessRequired
        }
        guard let album = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: [identifier],
            options: nil
        ).firstObject else {
            throw AnalysisError.invalidModelOutput("시스템 앨범 식별자")
        }
        let title = label.trimmingCharacters(in: .whitespacesAndNewlines)
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: album)?.title = title
        }
    }

    func deleteAlbum(_ identifier: String) async throws {
        try await deleteAlbums([identifier])
    }

    func deleteAlbums(_ identifiers: Set<String>) async throws {
        guard !identifiers.isEmpty else { return }
        guard await authorizationStatus() == .full else {
            throw AnalysisError.fullPhotoAccessRequired
        }
        let fetchedAlbums = PHAssetCollection.fetchAssetCollections(
            withLocalIdentifiers: Array(identifiers),
            options: nil
        )
        guard fetchedAlbums.count > 0 else { return }
        var albums: [PHAssetCollection] = []
        albums.reserveCapacity(fetchedAlbums.count)
        fetchedAlbums.enumerateObjects { album, _, _ in
            albums.append(album)
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCollectionChangeRequest.deleteAssetCollections(
                    albums as NSArray
                )
            }
        } catch {
            throw Self.operationError(for: error)
        }
    }

    func addAssets(_ assetIdentifiers: Set<String>, toAlbum identifier: String) async throws {
        guard !assetIdentifiers.isEmpty else { return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: Array(assetIdentifiers), options: nil)
        guard assets.count > 0 else { return }
        guard let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            throw AnalysisError.invalidModelOutput("시스템 앨범 식별자")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCollectionChangeRequest(for: album)?.addAssets(assets)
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

    func deleteAssets(_ assetIdentifiers: Set<String>) async throws {
        guard !assetIdentifiers.isEmpty else { return }
        guard await authorizationStatus() == .full else {
            throw AnalysisError.fullPhotoAccessRequired
        }
        let assets = PHAsset.fetchAssets(
            withLocalIdentifiers: Array(assetIdentifiers),
            options: nil
        )
        guard assets.count > 0 else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(assets)
            }
        } catch {
            throw Self.operationError(for: error)
        }
    }

    private static func operationError(for error: Error) -> Error {
        let nsError = error as NSError
        guard nsError.domain == PHPhotosError.errorDomain,
              nsError.code == PHPhotosError.Code.userCancelled.rawValue else {
            return error
        }
        return CancellationError()
    }

}

// MARK: - Asset reconciliation and observation

extension PhotosLibraryService {
    func existingAssetIdentifiers(_ identifiers: Set<String>) async throws -> Set<String> {
        guard !identifiers.isEmpty else { return [] }
        guard await authorizationStatus() == .full else {
            throw AnalysisError.fullPhotoAccessRequired
        }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(identifiers), options: nil)
        var existing = Set<String>()
        result.enumerateObjects { asset, _, _ in existing.insert(asset.localIdentifier) }
        return existing
    }

    func startObservingChanges(_ handler: @escaping @Sendable () -> Void) async {
        let options = PHFetchOptions()
        options.wantsIncrementalChangeDetails = true
        let assets = PHAsset.fetchAssets(with: .image, options: options)
        lock.withLock {
            changeHandler = handler
            observedAssets = assets
        }
        PHPhotoLibrary.shared().register(self)
    }

    func stopObservingChanges() async {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        lock.withLock {
            changeHandler = nil
            observedAssets = nil
        }
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        guard let observedAssets = lock.withLock({ observedAssets }),
              let details = changeInstance.changeDetails(
                for: observedAssets
              ) else {
            return
        }
        let handler = lock.withLock {
            guard self.observedAssets === observedAssets else {
                return nil as (@Sendable () -> Void)?
            }
            self.observedAssets = details.fetchResultAfterChanges
            let hasRelevantChanges = !details.hasIncrementalChanges
                || !details.insertedObjects.isEmpty
                || !details.removedObjects.isEmpty
            return hasRelevantChanges ? changeHandler : nil
        }
        guard let handler else { return }
        imageManager.stopCachingImagesForAllAssets()
        analysisImageManager.stopCachingImagesForAllAssets()
        pdqImageManager.stopCachingImagesForAllAssets()
        handler()
    }

}

// MARK: - PhotoKit request helpers

extension PhotosLibraryService {
    private func fetchAsset(identifier: String) -> PHAsset? {
        PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject
    }

    private func updateAnalysisImageCaching(
        for assetIdentifiers: [String],
        action: CachingAction
    ) {
        let assets = fetchedAssets(identifiers: assetIdentifiers)
        guard !assets.isEmpty else { return }
        switch action {
        case .start:
            analysisImageManager.startCachingImages(
                for: assets,
                targetSize: Self.analysisTargetSize,
                contentMode: .aspectFit,
                options: Self.analysisRequestOptions()
            )
        case .stop:
            analysisImageManager.stopCachingImages(
                for: assets,
                targetSize: Self.analysisTargetSize,
                contentMode: .aspectFit,
                options: Self.analysisRequestOptions()
            )
        }
    }

    private func updatePDQImageCaching(
        for assetIdentifiers: [String],
        action: CachingAction
    ) {
        let assets = fetchedAssets(identifiers: assetIdentifiers)
        guard !assets.isEmpty else { return }
        switch action {
        case .start:
            pdqImageManager.startCachingImages(
                for: assets,
                targetSize: Self.pdqTargetSize,
                contentMode: .aspectFit,
                options: pdqImageRequestOptions
            )
        case .stop:
            pdqImageManager.stopCachingImages(
                for: assets,
                targetSize: Self.pdqTargetSize,
                contentMode: .aspectFit,
                options: pdqImageRequestOptions
            )
        }
    }

    private func updateThumbnailCaching(
        for requests: [PhotoThumbnailCacheRequest],
        action: CachingAction
    ) {
        for group in thumbnailCacheGroups(for: requests) {
            switch action {
            case .start:
                imageManager.startCachingImages(
                    for: group.assets,
                    targetSize: group.size,
                    contentMode: .aspectFit,
                    options: Self.thumbnailRequestOptions()
                )
            case .stop:
                imageManager.stopCachingImages(
                    for: group.assets,
                    targetSize: group.size,
                    contentMode: .aspectFit,
                    options: Self.thumbnailRequestOptions()
                )
            }
        }
    }

    private func fetchedAssets(identifiers: [String]) -> [PHAsset] {
        let result = PHAsset.fetchAssets(
            withLocalIdentifiers: identifiers,
            options: nil
        )
        var assets: [PHAsset] = []
        result.enumerateObjects { asset, _, _ in assets.append(asset) }
        return assets
    }

    private func thumbnailCacheGroups(
        for requests: [PhotoThumbnailCacheRequest]
    ) -> [ThumbnailCacheGroup] {
        guard !requests.isEmpty else { return [] }
        let identifiers = Array(Set(requests.map(\.assetIdentifier)))
        let fetched = PHAsset.fetchAssets(
            withLocalIdentifiers: identifiers,
            options: nil
        )
        var assetsByIdentifier: [String: PHAsset] = [:]
        fetched.enumerateObjects { asset, _, _ in
            assetsByIdentifier[asset.localIdentifier] = asset
        }

        var assetsBySize: [ThumbnailCacheSize: [PHAsset]] = [:]
        for request in Set(requests) {
            guard let asset = assetsByIdentifier[request.assetIdentifier] else {
                continue
            }
            let size = ThumbnailCacheSize(
                width: min(request.pixelWidth, asset.pixelWidth),
                height: min(request.pixelHeight, asset.pixelHeight)
            )
            guard size.width > 0, size.height > 0 else { continue }
            assetsBySize[size, default: []].append(asset)
        }
        return assetsBySize.map {
            ThumbnailCacheGroup(size: $0.key.cgSize, assets: $0.value)
        }
    }

    private static func thumbnailRequestOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        return options
    }

    private static func analysisRequestOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        options.isNetworkAccessAllowed = false
        options.version = .current
        return options
    }

    private static func makePDQRequestOptions() -> PHImageRequestOptions {
        let options = PHImageRequestOptions()
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        options.version = .current
        return options
    }

    private static let analysisTargetSize = CGSize(
        width: AppConstants.analysisMaxPixelDimension,
        height: AppConstants.analysisMaxPixelDimension
    )

    /// PDQ downsamples to 64x64 internally. PhotoKit may efficiently return an
    /// image slightly larger than this target, avoiding an exact resize while
    /// retaining ample input resolution for PDQ.
    private static let pdqTargetSize = CGSize(width: 512, height: 512)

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

private struct ThumbnailCacheSize: Hashable {
    let width: Int
    let height: Int

    var cgSize: CGSize {
        CGSize(width: width, height: height)
    }
}

private struct ThumbnailCacheGroup {
    let size: CGSize
    let assets: [PHAsset]
}

/// Serializes PhotoKit request ID registration, cancellation, and
/// continuation completion so the first terminal result wins.
private final class PhotoImageRequestState<Output>: @unchecked Sendable {
    private let lock = NSLock()
    private var requestID = PHInvalidImageRequestID
    private var resume: (@Sendable (Output) -> Void)?
    private var isFinished = false
    private let cancellationOutput: Output

    init(cancellationOutput: Output) {
        self.cancellationOutput = cancellationOutput
    }

    func attach(_ resume: @escaping @Sendable (Output) -> Void) -> Bool {
        lock.lock()
        if isFinished {
            lock.unlock()
            resume(cancellationOutput)
            return false
        }
        self.resume = resume
        lock.unlock()
        return true
    }

    func setRequestID(_ requestID: PHImageRequestID, manager: PHImageManager) {
        let shouldCancel = lock.withLock {
            self.requestID = requestID
            return isFinished
        }
        if shouldCancel, requestID != PHInvalidImageRequestID {
            manager.cancelImageRequest(requestID)
        }
    }

    func complete(_ output: Output) {
        deliver(output)
    }

    func cancel(manager: PHImageManager) {
        let requestID = lock.withLock { self.requestID }
        if requestID != PHInvalidImageRequestID {
            manager.cancelImageRequest(requestID)
        }
        deliver(cancellationOutput)
    }

    private func deliver(_ output: Output) {
        let resume = lock.withLock { () -> (@Sendable (Output) -> Void)? in
            guard !isFinished else { return nil }
            isFinished = true
            let resume = self.resume
            self.resume = nil
            return resume
        }
        resume?(output)
    }
}
