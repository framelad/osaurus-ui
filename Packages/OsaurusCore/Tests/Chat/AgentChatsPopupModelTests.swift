//
//  AgentChatsPopupModelTests.swift
//  osaurusTests
//
//  Hover opens the agent chats popup until the pointer leaves both the
//  name and the popup. A click pins it until a click closes it. The popup
//  prefers the left of the agent and otherwise opens on the side with room.
//

import CoreGraphics
import Foundation
import Testing

@testable import OsaurusCore

@Suite
struct AgentChatsPopupModelTests {
    private let agent = AgentChatsPopupTarget.local(UUID())
    private let other = AgentChatsPopupTarget.local(UUID())

    @Test("hover opens the popup and leaving the name keeps it while the pointer is on the popup")
    func hoverStaysWhilePointerOnNameOrPopup() {
        var model = AgentChatsPopupModel()
        model.hoverBegan(agent)
        #expect(model.isOpen)
        #expect(model.mode == .hover)
        #expect(model.target == agent)

        model.popupPointer(inside: true)
        model.hoverEndedAgent()
        #expect(model.isOpen)
        #expect(model.mode == .hover)

        model.popupPointer(inside: false)
        #expect(!model.isOpen)
    }

    @Test("leaving the name closes a hover popup when the pointer is not on the popup")
    func hoverClosesWhenPointerLeavesBoth() {
        var model = AgentChatsPopupModel()
        model.hoverBegan(agent)
        model.hoverEndedAgent()
        #expect(!model.isOpen)
    }

    @Test("a click pins the popup so leaving the name does not close it")
    func clickPinsUntilDismissed() {
        var model = AgentChatsPopupModel()
        model.hoverBegan(agent)
        model.clickAgent(agent)
        #expect(model.isPinned)
        model.hoverEndedAgent()
        model.popupPointer(inside: false)
        #expect(model.isOpen)
        #expect(model.isPinned)

        model.dismiss()
        #expect(!model.isOpen)
    }

    @Test("a second click on the pinned agent closes the popup")
    func secondClickClosesPinnedPopup() {
        var model = AgentChatsPopupModel()
        let firstClickClosed = model.clickAgent(agent)
        #expect(!firstClickClosed)
        #expect(model.isPinned)
        let secondClickClosed = model.clickAgent(agent)
        #expect(secondClickClosed)
        #expect(!model.isOpen)
    }

    @Test("hovering another agent does not replace a pinned popup")
    func pinnedPopupIgnoresOtherHover() {
        var model = AgentChatsPopupModel()
        model.clickAgent(agent)
        model.hoverBegan(other)
        #expect(model.target == agent)
        #expect(model.isPinned)
        model.clickAgent(other)
        #expect(model.target == other)
        #expect(model.isPinned)
    }

    @Test("the popup stays inside the window and opens beside the agent on the side with room")
    func placementPrefersLeftThenTheOpenSide() {
        let bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        let size = CGSize(width: 260, height: 180)
        let roomy = CGRect(x: 320, y: 80, width: 200, height: 32)
        let left = AgentChatsPopupPlacement.frame(anchor: roomy, size: size, bounds: bounds)
        #expect(left.opensOnLeft)
        #expect(left.frame.maxX == roomy.minX - AgentChatsPopupPlacement.gap)
        #expect(left.frame.minY == roomy.minY)

        let sidebarAgent = CGRect(x: 60, y: 120, width: 200, height: 32)
        let beside = AgentChatsPopupPlacement.frame(anchor: sidebarAgent, size: size, bounds: bounds)
        #expect(!beside.opensOnLeft)
        #expect(beside.frame.minX == sidebarAgent.maxX + AgentChatsPopupPlacement.gap)
        #expect(beside.frame.minX >= bounds.minX)
        #expect(beside.frame.maxX <= bounds.maxX)
        #expect(beside.frame.minY >= bounds.minY)
        #expect(beside.frame.maxY <= bounds.maxY)

        let narrow = CGRect(x: 0, y: 0, width: 520, height: 480)
        let clamped = AgentChatsPopupPlacement.frame(anchor: sidebarAgent, size: size, bounds: narrow)
        #expect(clamped.frame.minX >= narrow.minX)
        #expect(clamped.frame.maxX <= narrow.maxX)
        #expect(clamped.frame.minY >= narrow.minY)
        #expect(clamped.frame.maxY <= narrow.maxY)
    }

    @Test("a hover waits before opening, and leaving first cancels it")
    @MainActor
    func hoverDelayIgnoresASweep() async {
        let popup = AgentChatsPopupController()
        popup.hoverOpenDelay = 0.05
        popup.hoverBegan(agent)
        #expect(!popup.isPresented)
        popup.hoverEndedAgent()
        try? await Task.sleep(for: .milliseconds(120))
        #expect(!popup.isPresented)

        popup.hoverBegan(agent)
        try? await Task.sleep(for: .milliseconds(120))
        #expect(popup.isPresented)
        #expect(popup.model.target == agent)
        #expect(popup.model.mode == .hover)
    }

    @Test("hovering another agent does not replace a pinned popup after the hover delay")
    @MainActor
    func pinnedPopupIgnoresDelayedHover() async {
        let popup = AgentChatsPopupController()
        popup.hoverOpenDelay = 0.05
        popup.clickAgent(agent)
        popup.hoverBegan(other)
        try? await Task.sleep(for: .milliseconds(120))
        #expect(popup.model.target == agent)
        #expect(popup.model.isPinned)
    }

    @Test("the pointer keeps a hover popup while it is on the name, the popup, or the gap")
    func hoverBridgeCoversTheGap() {
        let agent = CGRect(x: 50, y: 40, width: 180, height: 32)
        let popup = CGRect(x: 234, y: 40, width: 260, height: 160)
        #expect(AgentChatsPopupPlacement.pointerKeepsHover(CGPoint(x: 80, y: 50), agent: agent, popup: popup))
        #expect(AgentChatsPopupPlacement.pointerKeepsHover(CGPoint(x: 232, y: 50), agent: agent, popup: popup))
        #expect(AgentChatsPopupPlacement.pointerKeepsHover(CGPoint(x: 300, y: 80), agent: agent, popup: popup))
        #expect(!AgentChatsPopupPlacement.pointerKeepsHover(CGPoint(x: 700, y: 400), agent: agent, popup: popup))
    }
}
