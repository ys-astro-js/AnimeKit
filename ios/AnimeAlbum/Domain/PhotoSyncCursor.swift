import Foundation

struct PhotoSyncCursor: Equatable, Sendable {
    var creationDate: Date
    var processedIdentifiersAtDate: Set<String>

    func advanced(through assets: [PhotoAssetRecord]) -> PhotoSyncCursor? {
        guard let lastDate = assets.compactMap(\.creationDate).max() else {
            return nil
        }
        let identifiersAtLastDate = Set(
            assets.compactMap { asset in
                asset.creationDate == lastDate ? asset.id : nil
            }
        )
        return PhotoSyncCursor(
            creationDate: lastDate,
            processedIdentifiersAtDate: lastDate == creationDate
                ? processedIdentifiersAtDate.union(identifiersAtLastDate)
                : identifiersAtLastDate
        )
    }
}
