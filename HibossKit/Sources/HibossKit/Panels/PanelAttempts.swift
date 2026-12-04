// Links the attempts of one task across the known panels, in one pass over the tiles.
// An ended attempt is superseded when a later attempt names it (supersedesPanelId) or when the
// same agent published the same task key later; a successor knows whether its predecessor failed.
// Exports nothing public: PanelsModel stamps PanelTile.isSuperseded and followsFailedAttempt.
// Dependencies: PanelTile metadata (panel id, agent, task key, creation time, link).

import Foundation

@MainActor
enum PanelAttempts {
    /// The tiles with each one's place among its task's attempts set from the other tiles.
    static func stamp(_ tiles: [PanelTile]) -> [PanelTile] {
        let links = Links(tiles)
        return tiles.map { tile in
            var tile = tile
            tile.isSuperseded = tile.lifecycle.taskState.isEnded && links.isReplaced(tile)
            tile.followsFailedAttempt = links.predecessor(of: tile)?.lifecycle.taskState == .failed
            return tile
        }
    }

    private struct TaskID: Hashable {
        let agent: String
        let task: String

        init?(_ tile: PanelTile) {
            guard let metadata = tile.metadata else { return nil }
            agent = metadata.agentId
            task = metadata.taskKey
        }
    }

    /// The newest creation time of a task and the newest attempt created strictly before it.
    private struct Group {
        var latest: Date
        var latestTile: PanelTile
        var previous: (date: Date, tile: PanelTile)?

        mutating func add(_ tile: PanelTile, created: Date) {
            if created > latest {
                previous = (latest, latestTile)
                latest = created
                latestTile = tile
            } else if created < latest, created > previous?.date ?? .distantPast {
                previous = (created, tile)
            }
        }
    }

    private struct Links {
        var byID: [String: PanelTile] = [:]
        var named: Set<String> = []
        var groups: [TaskID: Group] = [:]

        init(_ tiles: [PanelTile]) {
            for tile in tiles {
                byID[tile.id] = tile
                if let link = tile.metadata?.supersedesPanelId, link != tile.id { named.insert(link) }
                guard let key = TaskID(tile), let created = Self.created(tile) else { continue }
                if groups[key] == nil {
                    groups[key] = Group(latest: created, latestTile: tile)
                } else {
                    groups[key]?.add(tile, created: created)
                }
            }
        }

        static func created(_ tile: PanelTile) -> Date? { panelDate(tile.metadata?.createdAt) }

        func isReplaced(_ tile: PanelTile) -> Bool {
            if named.contains(tile.id) { return true }
            guard let key = TaskID(tile), let created = Self.created(tile), let group = groups[key] else {
                return false
            }
            return created < group.latest
        }

        /// The attempt this tile replaced: its explicit link, else for the task's newest attempt
        /// the newest one created before it.
        func predecessor(of tile: PanelTile) -> PanelTile? {
            if let link = tile.metadata?.supersedesPanelId, link != tile.id { return byID[link] }
            guard let key = TaskID(tile), let created = Self.created(tile), let group = groups[key],
                  created == group.latest else { return nil }
            return group.previous?.tile
        }
    }
}
