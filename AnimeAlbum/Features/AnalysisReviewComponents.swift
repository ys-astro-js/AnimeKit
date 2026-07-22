import SwiftUI
import UIKit

struct HeadAssignmentRequest: Identifiable {
    let id = UUID()
    let headIDs: Set<UUID>
}

struct UnresolvedClusterDetailRequest: Hashable {
    let clusterID: Int
    let heads: [HeadDetection]
    let assignmentHeadIDs: Set<UUID>
}

struct UnresolvedReviewGroup: Identifiable {
    var id: Int { clusterID }
    let clusterID: Int
    let assignmentHeadIDs: Set<UUID>
    let members: [HeadDetection]
    let representative: HeadDetection
}

struct CharacterReviewGroup: Identifiable {
    var id: UInt64 { character.id }
    let character: CharacterRecord
    let heads: [HeadDetection]
}


