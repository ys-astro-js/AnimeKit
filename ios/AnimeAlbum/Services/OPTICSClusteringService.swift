import Foundation

actor OPTICSClusteringService: ClusteringService {
    let maxEpsilon: Float
    let minimumSamples: Int
    let xi: Float
    nonisolated let persistenceVersion: String

    init(
        maxEpsilon: Float = AppConstants.opticsMaxEpsilon,
        minimumSamples: Int = AppConstants.opticsMinimumSamples,
        xi: Float = AppConstants.opticsXi
    ) {
        self.maxEpsilon = maxEpsilon
        self.minimumSamples = minimumSamples
        self.xi = xi
        persistenceVersion = UnresolvedClustering.persistenceVersion(
            clusteringConfiguration: [
                "optics-xi",
                String(maxEpsilon),
                String(minimumSamples),
                String(xi),
            ].joined(separator: ":")
        )
    }

    func cluster(
        heads: [HeadDetection],
        distances: DistanceMatrix
    ) throws -> [ClusterResult] {
        guard heads.count == distances.dimension else {
            throw AnalysisError.invalidModelOutput("거리 행렬 크기")
        }
        guard !heads.isEmpty else { return [] }
        let labels = opticsLabels(distances: distances)
        var grouped: [Int: [Int]] = [:]
        var nextNoiseLabel = (labels.max() ?? -1) + 1
        for index in heads.indices {
            let label: Int
            if labels[index] < 0 { label = nextNoiseLabel; nextNoiseLabel += 1 } else { label = labels[index] }
            grouped[label, default: []].append(index)
        }
        return grouped.keys.sorted().enumerated().map { resultIndex, label in
            let indices = grouped[label]!
            let medoid = VectorMath.medoidIndex(in: indices, distances: distances)
            return ClusterResult(
                id: resultIndex,
                label: "",
                headIDs: indices.map { heads[$0].id },
                representativeHeadID: heads[medoid].id,
                mergedEmbedding: VectorMath.mergeCCIP(indices.map { heads[$0].embedding })
            )
        }
    }

    func cluster(
        heads: [HeadDetection],
        distances: [[Float]]
    ) throws -> [ClusterResult] {
        try cluster(heads: heads, distances: DistanceMatrix(distances))
    }

    func opticsLabels(distances: [[Float]]) -> [Int] {
        opticsLabels(distances: DistanceMatrix(distances))
    }

    func opticsLabels(distances: DistanceMatrix) -> [Int] {
        let count = distances.dimension
        guard count >= minimumSamples else { return [Int](repeating: -1, count: count) }
        var processed = [Bool](repeating: false, count: count)
        var reachability = [Float](repeating: .infinity, count: count)
        var predecessor = [Int](repeating: -1, count: count)
        var ordering: [Int] = []

        func neighbors(of point: Int) -> [Int] {
            (0..<count).filter {
                $0 != point && distances[point, $0] <= maxEpsilon
            }
        }
        func coreDistance(of point: Int, neighbors: [Int]) -> Float? {
            let requiredNeighbors = minimumSamples - 1
            guard requiredNeighbors >= 0, neighbors.count >= requiredNeighbors else { return nil }
            if requiredNeighbors == 0 { return 0 }
            return neighbors.map {
                distances[point, $0]
            }.sorted()[requiredNeighbors - 1]
        }
        func update(
            point: Int,
            neighbors: [Int],
            coreDistance: Float,
            seeds: inout ReachabilityHeap
        ) {
            for neighbor in neighbors where !processed[neighbor] {
                let candidate = max(coreDistance, distances[point, neighbor])
                if candidate < reachability[neighbor] {
                    reachability[neighbor] = candidate
                    predecessor[neighbor] = point
                    seeds.insert(point: neighbor, reachability: candidate)
                }
            }
        }

        for start in 0..<count where !processed[start] {
            let firstNeighbors = neighbors(of: start)
            processed[start] = true
            ordering.append(start)
            guard let firstCore = coreDistance(of: start, neighbors: firstNeighbors) else { continue }
            var seeds = ReachabilityHeap()
            update(point: start, neighbors: firstNeighbors, coreDistance: firstCore, seeds: &seeds)
            while let candidate = seeds.removeMinimum() {
                let next = candidate.point
                guard !processed[next],
                      candidate.reachability == reachability[next] else { continue }
                let nextNeighbors = neighbors(of: next)
                processed[next] = true
                ordering.append(next)
                if let nextCore = coreDistance(of: next, neighbors: nextNeighbors) {
                    update(point: next, neighbors: nextNeighbors, coreDistance: nextCore, seeds: &seeds)
                }
            }
        }

        let orderedReachability = ordering.map { reachability[$0] }
        let orderedPredecessor = ordering.map { predecessor[$0] }
        let clusters = xiClusters(
            reachability: orderedReachability,
            predecessor: orderedPredecessor,
            ordering: ordering
        )
        return xiLabels(ordering: ordering, clusters: clusters)
    }

    // Port of scikit-learn's default OPTICS Xi extraction. Keeping this logic local
    // makes iOS labels comparable with dghs-imgutils, which calls sklearn OPTICS
    // with cluster_method="xi", xi=0.05 and predecessor correction enabled.
    private func xiClusters(
        reachability: [Float],
        predecessor: [Int],
        ordering: [Int]
    ) -> [(start: Int, end: Int)] {
        let plot = reachability + [.infinity]
        let xiComplement = 1 - xi
        let pointCount = reachability.count
        var steepUp = [Bool](repeating: false, count: pointCount)
        var steepDown = [Bool](repeating: false, count: pointCount)
        var upward = [Bool](repeating: false, count: pointCount)
        var downward = [Bool](repeating: false, count: pointCount)
        for index in 0..<pointCount {
            let ratio = plot[index] / plot[index + 1]
            guard !ratio.isNaN else { continue }
            steepUp[index] = ratio <= xiComplement
            steepDown[index] = ratio >= 1 / xiComplement
            upward[index] = ratio < 1
            downward[index] = ratio > 1
        }

        struct SteepDownArea {
            var start: Int
            var end: Int
            var maximumInBetween: Float
        }
        var areas: [SteepDownArea] = []
        var clusters: [(start: Int, end: Int)] = []
        var cursor = 0
        var maximumInBetween: Float = 0

        func extendedEnd(steep: [Bool], opposite: [Bool], start: Int) -> Int {
            var nonSteepCount = 0
            var index = start
            var end = start
            while index < steep.count {
                if steep[index] {
                    nonSteepCount = 0
                    end = index
                } else if !opposite[index] {
                    nonSteepCount += 1
                    if nonSteepCount > minimumSamples { break }
                } else {
                    return end
                }
                index += 1
            }
            return end
        }

        func filteredAreas(_ input: [SteepDownArea], maximum: Float) -> [SteepDownArea] {
            guard !maximum.isInfinite else { return [] }
            return input.compactMap { area in
                guard maximum <= plot[area.start] * xiComplement else { return nil }
                var updated = area
                updated.maximumInBetween = max(updated.maximumInBetween, maximum)
                return updated
            }
        }

        func corrected(start: Int, end: Int) -> (Int, Int)? {
            let start = start
            var end = end
            while start < end {
                if plot[start] > plot[end] { return (start, end) }
                let endPredecessor = predecessor[end]
                if (start..<end).contains(where: { ordering[$0] == endPredecessor }) {
                    return (start, end)
                }
                end -= 1
            }
            return nil
        }

        for steepIndex in (0..<pointCount).filter({ steepUp[$0] || steepDown[$0] }) {
            if steepIndex < cursor { continue }
            maximumInBetween = max(maximumInBetween, plot[cursor...steepIndex].max() ?? 0)
            if steepDown[steepIndex] {
                areas = filteredAreas(areas, maximum: maximumInBetween)
                let end = extendedEnd(steep: steepDown, opposite: upward, start: steepIndex)
                areas.append(SteepDownArea(start: steepIndex, end: end, maximumInBetween: 0))
                cursor = end + 1
                maximumInBetween = plot[cursor]
                continue
            }

            areas = filteredAreas(areas, maximum: maximumInBetween)
            let upwardStart = steepIndex
            let upwardEnd = extendedEnd(steep: steepUp, opposite: downward, start: steepIndex)
            cursor = upwardEnd + 1
            maximumInBetween = plot[cursor]
            var upwardClusters: [(start: Int, end: Int)] = []
            for area in areas {
                var clusterStart = area.start
                var clusterEnd = upwardEnd
                let endLevel = plot[clusterEnd + 1]
                if endLevel * xiComplement < area.maximumInBetween { continue }
                let downMaximum = plot[area.start]
                if downMaximum * xiComplement >= endLevel {
                    while clusterStart < area.end && plot[clusterStart + 1] > endLevel {
                        clusterStart += 1
                    }
                } else if endLevel * xiComplement >= downMaximum {
                    while clusterEnd > upwardStart && plot[clusterEnd - 1] > downMaximum {
                        clusterEnd -= 1
                    }
                }
                guard let corrected = corrected(start: clusterStart, end: clusterEnd) else { continue }
                clusterStart = corrected.0
                clusterEnd = corrected.1
                guard clusterEnd - clusterStart + 1 >= minimumSamples,
                      clusterStart <= area.end,
                      clusterEnd >= upwardStart else { continue }
                upwardClusters.append((clusterStart, clusterEnd))
            }
            clusters.append(contentsOf: upwardClusters.reversed())
        }
        return clusters
    }

    private func xiLabels(ordering: [Int], clusters: [(start: Int, end: Int)]) -> [Int] {
        var orderedLabels = [Int](repeating: -1, count: ordering.count)
        var label = 0
        for cluster in clusters {
            guard !orderedLabels[cluster.start...cluster.end].contains(where: { $0 != -1 }) else { continue }
            for index in cluster.start...cluster.end { orderedLabels[index] = label }
            label += 1
        }
        var labels = [Int](repeating: -1, count: ordering.count)
        for orderedIndex in ordering.indices { labels[ordering[orderedIndex]] = orderedLabels[orderedIndex] }
        return labels
    }
}

private struct ReachabilityHeap {
    private struct Entry {
        let point: Int
        let reachability: Float
    }

    private var entries: [Entry] = []

    mutating func insert(point: Int, reachability: Float) {
        entries.append(Entry(point: point, reachability: reachability))
        var child = entries.count - 1
        while child > 0 {
            let parent = (child - 1) / 2
            guard isOrderedBefore(entries[child], entries[parent]) else { break }
            entries.swapAt(child, parent)
            child = parent
        }
    }

    mutating func removeMinimum() -> (point: Int, reachability: Float)? {
        guard !entries.isEmpty else { return nil }
        if entries.count == 1 {
            let entry = entries.removeLast()
            return (entry.point, entry.reachability)
        }

        let minimum = entries[0]
        entries[0] = entries.removeLast()
        var parent = 0
        while true {
            let left = parent * 2 + 1
            guard left < entries.count else { break }
            let right = left + 1
            let child = right < entries.count
                && isOrderedBefore(entries[right], entries[left])
                ? right
                : left
            guard isOrderedBefore(entries[child], entries[parent]) else { break }
            entries.swapAt(parent, child)
            parent = child
        }
        return (minimum.point, minimum.reachability)
    }

    private func isOrderedBefore(_ lhs: Entry, _ rhs: Entry) -> Bool {
        lhs.reachability == rhs.reachability
            ? lhs.point < rhs.point
            : lhs.reachability < rhs.reachability
    }
}
