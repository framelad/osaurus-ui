//
//  AgentChatsPopupModel.swift
//  osaurus
//
//  The chat sidebar lists agents. An agent's chats open in a popup beside
//  that agent: hover previews it, a click pins it, and leaving or clicking
//  away follows the rules below.
//

import CoreGraphics
import Foundation

/// Which agent the chats popup belongs to.
enum AgentChatsPopupTarget: Hashable, Sendable {
    case local(UUID)
    /// `ChatSessionSidebar.workspaceRowKey`.
    case workspace(String)
}

/// Open, hover and pin state for the agent chats popup.
struct AgentChatsPopupModel: Equatable, Sendable {
    enum Mode: Equatable, Sendable {
        case closed
        /// Open because the pointer is on the agent or the popup.
        case hover
        /// Open because the agent was clicked. Pointer leave does not close it.
        case pinned
    }

    var target: AgentChatsPopupTarget?
    var mode: Mode = .closed
    var pointerOnAgent = false
    var pointerOnPopup = false

    var isOpen: Bool { mode != .closed && target != nil }
    var isPinned: Bool { mode == .pinned && target != nil }

    /// Pointer entered an agent name. A pinned popup stays on its agent.
    mutating func hoverBegan(_ target: AgentChatsPopupTarget) {
        pointerOnAgent = true
        guard mode != .pinned else { return }
        self.target = target
        mode = .hover
    }

    /// Pointer left the agent name. A hover popup stays while the pointer
    /// is on the popup.
    mutating func hoverEndedAgent() {
        pointerOnAgent = false
        closeHoverIfAway()
    }

    mutating func popupPointer(inside: Bool) {
        pointerOnPopup = inside
        if !inside { closeHoverIfAway() }
    }

    /// Click pins the popup open. A second click on the same pinned agent
    /// closes it. Returns whether the click closed the popup.
    @discardableResult
    mutating func clickAgent(_ target: AgentChatsPopupTarget) -> Bool {
        pointerOnAgent = true
        if mode == .pinned, self.target == target {
            close()
            return true
        }
        self.target = target
        mode = .pinned
        pointerOnPopup = false
        return false
    }

    mutating func dismiss() {
        close()
    }

    private mutating func closeHoverIfAway() {
        guard mode == .hover, !pointerOnAgent, !pointerOnPopup else { return }
        close()
    }

    private mutating func close() {
        target = nil
        mode = .closed
        pointerOnAgent = false
        pointerOnPopup = false
    }
}

/// Where the popup sits relative to the agent row.
enum AgentChatsPopupPlacement {
    static let width: CGFloat = 260
    static let gap: CGFloat = 4
    static let maxHeight: CGFloat = 360
    /// Extra hit slop so the pointer can cross from the name into the popup.
    static let hoverSlop: CGFloat = 8
    /// Pause before a hover opens the popup, so sweeping the list does not
    /// flash a popup on every agent the pointer crosses.
    static let hoverOpenDelay: TimeInterval = 0.28

    /// Places the popup beside the agent on the side with room, fully
    /// inside `bounds`. The chat sidebar sits on the window's leading edge,
    /// so the left side usually cannot hold it and the popup opens on the
    /// right of the agent.
    static func frame(
        anchor: CGRect, size: CGSize, bounds: CGRect
    ) -> (frame: CGRect, opensOnLeft: Bool) {
        let width = min(max(size.width, 1), max(bounds.width, 1))
        let height = min(max(size.height, 1), max(bounds.height, 1))
        let leftX = anchor.minX - gap - width
        let opensOnLeft = leftX >= bounds.minX
        let proposedX = opensOnLeft ? leftX : anchor.maxX + gap
        let maxX = max(bounds.minX, bounds.maxX - width)
        let x = min(max(proposedX, bounds.minX), maxX)
        let maxY = max(bounds.minY, bounds.maxY - height)
        let y = min(max(anchor.minY, bounds.minY), maxY)
        return (CGRect(x: x, y: y, width: width, height: height), opensOnLeft)
    }

    /// True when `point` is on the agent row, the popup, or the gap between them.
    static func pointerKeepsHover(
        _ point: CGPoint, agent: CGRect, popup: CGRect
    ) -> Bool {
        agent.insetBy(dx: -hoverSlop, dy: -hoverSlop).contains(point)
            || popup.insetBy(dx: -hoverSlop, dy: -hoverSlop).contains(point)
    }
}
