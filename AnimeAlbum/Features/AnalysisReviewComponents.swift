import SwiftUI
import UIKit

struct CharacterAssignmentRequest: Identifiable {
    enum Purpose {
        case addToExistingAlbum(clusterID: Int)
        case changeCharacter

        var title: String {
            switch self {
            case .addToExistingAlbum:
                "앨범에 추가"
            case .changeCharacter:
                "캐릭터 변경"
            }
        }

        var canMarkAsUnregistered: Bool {
            if case .changeCharacter = self {
                return true
            }
            return false
        }
    }

    let id = UUID()
    let headIDs: Set<UUID>
    let purpose: Purpose
}

struct UnresolvedClusterDetailRequest: Hashable {
    let clusterID: Int
    let heads: [HeadDetection]
    let assignmentHeadIDs: Set<UUID>
}

struct UnresolvedReviewGroup: Identifiable, Sendable {
    var id: Int { clusterID }
    let clusterID: Int
    let assignmentHeadIDs: Set<UUID>
    let members: [HeadDetection]
    let representative: HeadDetection
}

struct CharacterReviewGroup: Identifiable, Sendable {
    var id: UInt64 { character.id }
    let character: CharacterRecord
    let heads: [HeadDetection]
}
