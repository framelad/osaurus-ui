//
//  AgentMindmapModel.swift
//  osaurus
//
//  What the Agent Mindmap shows and where: each agent with its chats and
//  the first of its Action Bar's quick actions, the circle the agents sit
//  on, the clouds around each one, and the camera over the map. Pure, so
//  the rules are unit-testable. `ChatWindowState+AgentMindmap` gathers the
//  inputs and `AgentMindmapPage` draws the result.
//

import CoreGraphics
import Foundation

extension Agent {
    /// What the Action Bar shows in a new chat with this agent.
    var chatActionBar: [AgentQuickAction] {
        actionBarQuickActions(
            defaults: id == Agent.defaultId
                ? AgentQuickAction.defaultConfigurationQuickActions
                : AgentQuickAction.defaultChatQuickActions)
    }
}

enum AgentMindmapModel {
    /// Quick actions offered under each agent.
    static let actionLimit = 4
    /// Clouds around each agent. Past this, the last one opens the rest.
    static let cloudLimit = 5

    struct Chat: Identifiable, Equatable {
        /// The session id, or the tab id of a chat not saved yet.
        let id: UUID
        let title: String
        let updatedAt: Date
        var isPinned = false
        var status: SessionActivityMonitor.Status? = nil
    }

    struct Node: Identifiable, Equatable {
        let scope: ChatTabScope
        let badge: ChatAgentBadge
        /// Where an agent that runs elsewhere lives.
        var origin: String? = nil
        /// Every chat with the agent, in the order the clouds take them.
        var chats: [Chat] = []
        var actions: [AgentQuickAction] = []

        var id: String { AgentMindmapModel.key(for: scope) }

        /// The same roll-up the agent's sidebar row shows.
        var status: SessionActivityMonitor.Status? {
            SessionActivityMonitor.rollUp(chats.compactMap(\.status))
        }

        var shownChats: [Chat] {
            chats.count > cloudLimit ? Array(chats.prefix(cloudLimit - 1)) : chats
        }

        var hiddenChatCount: Int { chats.count - shownChats.count }

        var cloudCount: Int { min(chats.count, cloudLimit) }
    }

    /// Stable across launches, for remembered positions.
    static func key(for scope: ChatTabScope) -> String {
        switch scope {
        case .local(let id): "local:\(id.uuidString)"
        case .workspace(let address, let workspaceId): "workspace:\(address.lowercased()):\(workspaceId)"
        case .hosted(let device, let agentId): "hosted:\(device):\(agentId.uuidString)"
        }
    }

    /// The agents the sidebar lists: Osaurus first, then the person's own
    /// in their order. The Architect lives in Workflows.
    static func listedAgents(_ agents: [Agent]) -> [Agent] {
        let listed = agents.filter { $0.id != Agent.architectId && !Agent.isHiddenBuiltIn($0.id) }
        return listed.filter { $0.id == Agent.defaultId } + listed.filter { $0.id != Agent.defaultId }
    }

    /// The first quick actions of the agent's Action Bar, never padded.
    static func actions(for agent: Agent) -> [AgentQuickAction] {
        Array(agent.chatActionBar.prefix(actionLimit))
    }

    /// Live chats first, then pinned, then the newest.
    static func ordered(_ chats: [Chat]) -> [Chat] {
        func rank(_ chat: Chat) -> Int { chat.status != nil ? 0 : chat.isPinned ? 1 : 2 }
        return chats.sorted { lhs, rhs in
            if rank(lhs) != rank(rhs) { return rank(lhs) < rank(rhs) }
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    static func title(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? LCached("New Chat") : trimmed
    }
}

// MARK: - Layout

/// Map coordinates are points from the hub at the map's center, y down.
/// An agent's position is the center of its avatar.
enum AgentMindmapLayout {
    static let avatarDiameter: CGFloat = 52
    static let ringDiameter: CGFloat = 66
    static let hubDiameter: CGFloat = 44

    static let nameY: CGFloat = 50
    static let statusY: CGFloat = 67
    static let labelWidth: CGFloat = 220

    static let actionSize = CGSize(width: 150, height: 26)
    static let actionGap: CGFloat = 6
    static let actionsTop: CGFloat = 82

    static let cloudSize = CGSize(width: 132, height: 60)

    /// Everything one agent can draw around its avatar.
    static let clusterBounds = CGRect(x: -206, y: -134, width: 412, height: 276)
    /// Clear space between two agents on the circle.
    static let clusterGap: CGFloat = 16
    static let minimumRadius: CGFloat = 190
    /// How far from the hub an agent can be dragged.
    static let reach: CGFloat = 6000

    // MARK: Inside a cluster

    /// Centers of `count` clouds, spread over the top and both sides, the
    /// first nearest the top.
    static func cloudOffsets(count: Int) -> [CGPoint] {
        let top = CGPoint(x: 0, y: -102)
        let upperLeft = CGPoint(x: -124, y: -66)
        let upperRight = CGPoint(x: 124, y: -66)
        let left = CGPoint(x: -138, y: 2)
        let right = CGPoint(x: 138, y: 2)
        switch count {
        case ...0: return []
        case 1: return [top]
        case 2: return [CGPoint(x: -116, y: -72), CGPoint(x: 116, y: -72)]
        case 3: return [top, left, right]
        case 4: return [upperLeft, upperRight, left, right]
        default:
            return [
                top, CGPoint(x: -136, y: -60), CGPoint(x: 136, y: -60), CGPoint(x: -138, y: 6),
                CGPoint(x: 138, y: 6),
            ]
        }
    }

    /// Where the line from the hub meets an agent at `point`: its avatar,
    /// or the foot of its labels and actions when the hub is below them,
    /// so the line never runs through text.
    static func linkAnchor(at point: CGPoint, actionCount: Int) -> CGPoint {
        let foot = actionOffsets(count: actionCount).last.map { $0.y + actionSize.height / 2 } ?? actionsTop - 4
        let below = -point.y
        guard below > foot, abs(point.x) < below * 2.5 else { return point }
        return CGPoint(x: point.x, y: point.y + foot + actionGap)
    }

    /// Centers of `count` quick actions, two to a row under the name.
    static func actionOffsets(count: Int) -> [CGPoint] {
        let stepX = (actionSize.width + actionGap) / 2
        return (0 ..< max(count, 0)).map { index in
            let row = index / 2
            let alone = index == count - 1 && count % 2 == 1
            let x: CGFloat = alone ? 0 : (index % 2 == 0 ? -stepX : stepX)
            let y = actionsTop + actionSize.height / 2 + CGFloat(row) * (actionSize.height + actionGap)
            return CGPoint(x: x, y: y)
        }
    }

    // MARK: The circle

    /// Evenly spaced places on a circle around the hub, clockwise. One
    /// agent sits at the center.
    static func circle(count: Int) -> [CGPoint] {
        guard count > 0 else { return [] }
        guard count > 1 else { return [.zero] }
        let start = startAngle(count: count)
        let radius = radius(count: count)
        return points(count: count, radius: radius, start: start)
    }

    /// The turn of the circle that keeps the map widest for its height,
    /// the shape of a window: two agents side by side, four on the
    /// diagonals, an odd count with one on top.
    private static func startAngle(count: Int) -> CGFloat {
        let top = -CGFloat.pi / 2
        return count % 2 == 0 ? top + .pi / CGFloat(count) : top
    }

    private static func points(count: Int, radius: CGFloat, start: CGFloat) -> [CGPoint] {
        (0 ..< count).map { index in
            let angle = start + 2 * .pi * CGFloat(index) / CGFloat(count)
            return CGPoint(x: radius * cos(angle), y: radius * sin(angle))
        }
    }

    /// The smallest radius at which no two agents overlap and none covers
    /// the hub.
    static func radius(count: Int) -> CGFloat {
        guard count > 1 else { return 0 }
        let start = startAngle(count: count)
        let hub = CGRect(x: -hubDiameter / 2, y: -hubDiameter / 2, width: hubDiameter, height: hubDiameter)
        func fits(_ radius: CGFloat) -> Bool {
            let placed = points(count: count, radius: radius, start: start)
            for (index, point) in placed.enumerated() {
                if overlaps(point, placed[(index + 1) % count]) { return false }
                if cluster(at: point).intersects(hub) { return false }
            }
            return true
        }
        if fits(minimumRadius) { return minimumRadius }
        var low = minimumRadius
        var high = max(minimumRadius, clusterBounds.width * CGFloat(count))
        for _ in 0 ..< 24 {
            let middle = (low + high) / 2
            if fits(middle) { high = middle } else { low = middle }
        }
        return high.rounded(.up)
    }

    static func cluster(at point: CGPoint) -> CGRect {
        clusterBounds.offsetBy(dx: point.x, dy: point.y)
    }

    static func overlaps(_ a: CGPoint, _ b: CGPoint) -> Bool {
        abs(a.x - b.x) < clusterBounds.width + clusterGap - 0.5
            && abs(a.y - b.y) < clusterBounds.height + clusterGap - 0.5
    }

    /// Where each agent goes. Remembered places hold; an agent without one
    /// takes its place on the circle, or the nearest free one around it.
    static func positions(for keys: [String], saved: [String: CGPoint]) -> [String: CGPoint] {
        let defaults = circle(count: keys.count)
        var result: [String: CGPoint] = [:]
        var taken: [CGPoint] = []
        for key in keys {
            guard let point = saved[key] else { continue }
            let clamped = clamp(point)
            result[key] = clamped
            taken.append(clamped)
        }
        let nothingSaved = taken.isEmpty
        let base = max(radius(count: keys.count), minimumRadius)
        for (index, key) in keys.enumerated() where result[key] == nil {
            var point = defaults[index]
            if !nothingSaved, taken.contains(where: { overlaps($0, point) }) {
                point = freePlace(near: point, radius: base, taken: taken)
            }
            result[key] = point
            taken.append(point)
        }
        return result
    }

    private static func freePlace(near point: CGPoint, radius: CGFloat, taken: [CGPoint]) -> CGPoint {
        let start = point == .zero ? 0 : atan2(point.y, point.x)
        let steps = 24
        var distance = radius
        for _ in 0 ..< 40 {
            for step in 0 ..< steps {
                let turn = CGFloat((step + 1) / 2) * (step % 2 == 0 ? 1 : -1) * 2 * .pi / CGFloat(steps)
                let candidate = CGPoint(x: distance * cos(start + turn), y: distance * sin(start + turn))
                if !taken.contains(where: { overlaps($0, candidate) }) { return candidate }
            }
            distance += clusterBounds.height / 2
        }
        return point
    }

    static func clamp(_ point: CGPoint) -> CGPoint {
        guard point.x.isFinite, point.y.isFinite else { return .zero }
        return CGPoint(x: min(max(point.x, -reach), reach), y: min(max(point.y, -reach), reach))
    }

    /// The area every agent covers, with the hub when there are several.
    static func bounds(of points: some Collection<CGPoint>) -> CGRect {
        guard let first = points.first else { return clusterBounds }
        var area = cluster(at: first)
        for point in points { area = area.union(cluster(at: point)) }
        if points.count > 1 {
            area = area.union(CGRect(x: -hubDiameter / 2, y: -hubDiameter / 2, width: hubDiameter, height: hubDiameter))
        }
        return area
    }
}

// MARK: - Camera

/// Where the chat surface was when the Agent Mindmap opened, counted so
/// each opening blinks again: the agent, and the chat if one was showing.
struct AgentMindmapArrival: Equatable {
    let agentKey: String
    let chatId: UUID?
    let count: Int

    /// How many times the agent and chat blink.
    static let blinks = 3
}

/// One press of a zoom key on the Agent Mindmap, counted so the page can
/// tell each press apart.
struct AgentMindmapZoomRequest: Equatable {
    enum Command: Equatable { case zoomIn, zoomOut, resetView }
    let command: Command
    let count: Int
}

/// Which part of the map is on screen: the map point at the viewport's
/// center, and the zoom.
struct AgentMindmapCamera: Equatable {
    /// How the map answers scrolling. Rolling the wheel or moving fingers
    /// up, away from the person, zooms in; down zooms out. A mouse wheel
    /// moves in lines, one zoom step a notch. A trackpad's precise scroll
    /// zooms continuously, and pans sideways when the swipe is mostly
    /// horizontal.
    enum Scroll: Equatable {
        case zoom(factor: CGFloat)
        case pan(CGSize)
    }

    /// Points of precise scrolling that double the zoom.
    static let preciseScrollDoubling: CGFloat = 100

    /// `inverted` is `NSEvent.isDirectionInvertedFromDevice`: with natural
    /// scrolling on, the delta is flipped, and zooming undoes that so the
    /// same movement always zooms the same way. Panning keeps the delta.
    static func scroll(_ delta: CGSize, precise: Bool, command: Bool = false, inverted: Bool = false) -> Scroll {
        let up = inverted ? -delta.height : delta.height
        if !precise {
            guard up != 0 else { return .zoom(factor: 1) }
            return .zoom(factor: up > 0 ? zoomStep : 1 / zoomStep)
        }
        guard command || abs(delta.height) >= abs(delta.width) else { return .pan(delta) }
        return .zoom(factor: exp(up / preciseScrollDoubling * log(2)))
    }

    var center: CGPoint = .zero
    var zoom: CGFloat = 1

    static let zoomRange: ClosedRange<CGFloat> = 0.2 ... 2
    static let zoomStep: CGFloat = 1.25
    static let fitMargin: CGFloat = 16

    static func clampZoom(_ zoom: CGFloat) -> CGFloat {
        min(max(zoom, zoomRange.lowerBound), zoomRange.upperBound)
    }

    /// Shows all of `bounds`, never larger than life.
    static func fitting(_ bounds: CGRect, in viewport: CGSize) -> AgentMindmapCamera {
        let width = max(viewport.width - 2 * fitMargin, 1)
        let height = max(viewport.height - 2 * fitMargin, 1)
        let zoom = min(1, width / max(bounds.width, 1), height / max(bounds.height, 1))
        return AgentMindmapCamera(center: CGPoint(x: bounds.midX, y: bounds.midY), zoom: clampZoom(zoom))
    }

    func toScreen(_ point: CGPoint, in viewport: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - center.x) * zoom + viewport.width / 2,
            y: (point.y - center.y) * zoom + viewport.height / 2)
    }

    func toMap(_ point: CGPoint, in viewport: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - viewport.width / 2) / zoom + center.x,
            y: (point.y - viewport.height / 2) / zoom + center.y)
    }

    /// The map follows a drag of `translation` screen points.
    func panned(by translation: CGSize) -> AgentMindmapCamera {
        AgentMindmapCamera(
            center: AgentMindmapLayout.clamp(
                CGPoint(x: center.x - translation.width / zoom, y: center.y - translation.height / zoom)),
            zoom: zoom)
    }

    /// Zooms keeping the map point under `anchor` (a screen point) still.
    func zoomed(to newZoom: CGFloat, around anchor: CGPoint? = nil, in viewport: CGSize) -> AgentMindmapCamera {
        let anchor = anchor ?? CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let held = toMap(anchor, in: viewport)
        let zoom = Self.clampZoom(newZoom)
        return AgentMindmapCamera(
            center: AgentMindmapLayout.clamp(
                CGPoint(
                    x: held.x - (anchor.x - viewport.width / 2) / zoom,
                    y: held.y - (anchor.y - viewport.height / 2) / zoom)),
            zoom: zoom)
    }
}
