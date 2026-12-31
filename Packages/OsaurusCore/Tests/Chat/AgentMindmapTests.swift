//
//  AgentMindmapTests.swift
//  OsaurusCoreTests
//
//  The Agent Mindmap: which agents, chats and quick actions it shows, the
//  circle they sit on, remembered positions, and what its clicks and
//  shortcut do to a chat window.
//

import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing

@testable import OsaurusCore

private func actions(_ count: Int) -> [AgentQuickAction] {
    (0 ..< count).map { AgentQuickAction(icon: "star", text: "Action \($0)", prompt: "Prompt \($0) ") }
}

private func chat(_ title: String, age: TimeInterval = 0, pinned: Bool = false, status: SessionActivityMonitor.Status? = nil)
    -> AgentMindmapModel.Chat
{
    .init(id: UUID(), title: title, updatedAt: Date(timeIntervalSince1970: 10_000 - age), isPinned: pinned, status: status)
}

private func node(_ chats: [AgentMindmapModel.Chat]) -> AgentMindmapModel.Node {
    .init(
        scope: .local(UUID()),
        badge: ChatAgentBadge(name: "A", colorSeed: "A", mascotId: nil, customImageURL: nil),
        chats: chats)
}

private func rect(_ center: CGPoint, _ size: CGSize) -> CGRect {
    CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
}

struct AgentMindmapModelTests {
    typealias Layout = AgentMindmapLayout

    // MARK: Content

    @Test func actionsAreTheFirstFourOfTheActionBar() {
        let own = actions(6)
        #expect(AgentMindmapModel.actions(for: Agent(name: "A", chatQuickActions: own)) == Array(own.prefix(4)))
    }

    @Test func fewerActionsAreNeverPadded() {
        let own = actions(2)
        #expect(AgentMindmapModel.actions(for: Agent(name: "A", chatQuickActions: own)) == own)
        var hidden = Agent(name: "B", chatQuickActions: own)
        hidden.chatQuickActionsHidden = true
        #expect(AgentMindmapModel.actions(for: hidden).isEmpty)
    }

    @Test func anAgentWithoutItsOwnShowsTheDefaultsItsChatShows() {
        #expect(
            AgentMindmapModel.actions(for: Agent(name: "A"))
                == Array(AgentQuickAction.defaultChatQuickActions.prefix(4)))
        var osaurus = Agent.default
        osaurus.chatQuickActions = nil
        osaurus.chatQuickActionsHidden = nil
        #expect(osaurus.chatActionBar == AgentQuickAction.defaultConfigurationQuickActions)
    }

    @Test func osaurusLeadsAndHiddenBuiltInsStayOut() {
        let a = Agent(name: "A")
        let b = Agent(name: "B")
        let listed = AgentMindmapModel.listedAgents([a, .architect, .default, .configurator, b])
        #expect(listed.map(\.id) == [Agent.defaultId, a.id, b.id])
    }

    @Test func liveChatsLeadThenPinnedThenNewest() {
        let old = chat("old", age: 50)
        let new = chat("new", age: 1)
        let pinned = chat("pinned", age: 90, pinned: true)
        let live = chat("live", age: 99, status: .working)
        #expect(AgentMindmapModel.ordered([old, pinned, new, live]) == [live, pinned, new, old])
    }

    @Test func overflowBecomesOneMoreCloud() {
        let five = node((0 ..< 5).map { chat("\($0)") })
        #expect(five.shownChats.count == 5 && five.hiddenChatCount == 0)
        let eight = node((0 ..< 8).map { chat("\($0)") })
        #expect(eight.shownChats.count == 4 && eight.hiddenChatCount == 4 && eight.cloudCount == 5)
    }

    @Test func anAgentIsLiveWhileAnyChatIs() {
        #expect(node([chat("a")]).status == nil)
        #expect(node([chat("a"), chat("b", status: .working)]).status == .working)
        #expect(node([chat("a", status: .working), chat("b", status: .waitingForInput)]).status == .waitingForInput)
    }

    @Test func keysAreStablePerAgent() {
        let id = UUID()
        #expect(AgentMindmapModel.key(for: .local(id)) == "local:\(id.uuidString)")
        #expect(
            AgentMindmapModel.key(for: .workspace("0xAB", workspaceId: "w"))
                == AgentMindmapModel.key(for: .workspace("0xab", workspaceId: "w")))
        #expect(AgentMindmapModel.key(for: .hosted(device: "d", agentId: id)) != AgentMindmapModel.key(for: .local(id)))
    }

    // MARK: Layout

    @Test(arguments: 2 ... 14)
    func agentsSitOnACircleWithoutOverlapping(count: Int) {
        let points = Layout.circle(count: count)
        #expect(points.count == count)
        let radius = Layout.radius(count: count)
        for (index, point) in points.enumerated() {
            #expect(abs(hypot(point.x, point.y) - radius) < 0.01)
            #expect(!Layout.cluster(at: point).contains(CGPoint.zero))
            for other in points.dropFirst(index + 1) {
                #expect(!Layout.cluster(at: point).intersects(Layout.cluster(at: other)))
            }
        }
    }

    @Test func oneAgentSitsInTheMiddle() {
        #expect(Layout.circle(count: 0).isEmpty)
        #expect(Layout.circle(count: 1) == [.zero])
    }

    @Test(arguments: 0 ... 5)
    func cloudsAndActionsFitTheirCluster(count: Int) {
        let clouds = Layout.cloudOffsets(count: count).map { rect($0, Layout.cloudSize) }
        let buttons = Layout.actionOffsets(count: 4).map { rect($0, Layout.actionSize) }
        #expect(clouds.count == count)
        let all = clouds + buttons
        let ring = rect(.zero, CGSize(width: Layout.ringDiameter, height: Layout.ringDiameter))
        for (index, frame) in all.enumerated() {
            #expect(Layout.clusterBounds.contains(frame))
            #expect(!frame.intersects(ring))
            for other in all.dropFirst(index + 1) { #expect(!frame.intersects(other)) }
        }
    }

    @Test func aLoneActionIsCentered() {
        let offsets = Layout.actionOffsets(count: 3)
        #expect(offsets[0].x == -offsets[1].x)
        #expect(offsets[2].x == 0 && offsets[2].y > offsets[0].y)
        #expect(Layout.actionOffsets(count: 0).isEmpty)
    }

    @Test func linksFromBelowStopUnderTheActions() {
        let above = CGPoint(x: 100, y: -300)
        let anchor = Layout.linkAnchor(at: above, actionCount: 4)
        #expect(anchor.x == above.x && anchor.y > above.y + Layout.actionsTop)
        let below = CGPoint(x: 100, y: 300)
        #expect(Layout.linkAnchor(at: below, actionCount: 4) == below)
        let beside = CGPoint(x: 300, y: 0)
        #expect(Layout.linkAnchor(at: beside, actionCount: 4) == beside)
    }

    @Test func savedPlacesHoldAndNewcomersAvoidThem() throws {
        let circle = Layout.circle(count: 3)
        let saved = ["a": circle[1]]
        let placed = Layout.positions(for: ["a", "b", "c"], saved: saved)
        #expect(placed["a"] == circle[1])
        let b = try #require(placed["b"])
        let c = try #require(placed["c"])
        #expect(!Layout.overlaps(b, circle[1]))
        #expect(!Layout.overlaps(b, c))
        #expect(c == circle[2])
    }

    @Test func placesStayWithinReach() {
        #expect(Layout.clamp(CGPoint(x: 1e9, y: -1e9)) == CGPoint(x: Layout.reach, y: -Layout.reach))
        #expect(Layout.clamp(CGPoint(x: CGFloat.nan, y: 0)) == .zero)
    }

    // MARK: Camera

    @Test func fittingShowsEveryAgent() {
        let viewport = CGSize(width: 900, height: 600)
        let bounds = Layout.bounds(of: Layout.circle(count: 8))
        let camera = AgentMindmapCamera.fitting(bounds, in: viewport)
        let topLeft = camera.toScreen(bounds.origin, in: viewport)
        let bottomRight = camera.toScreen(CGPoint(x: bounds.maxX, y: bounds.maxY), in: viewport)
        #expect(topLeft.x >= 0 && topLeft.y >= 0)
        #expect(bottomRight.x <= viewport.width && bottomRight.y <= viewport.height)
        #expect(AgentMindmapCamera.fitting(Layout.clusterBounds, in: CGSize(width: 2000, height: 2000)).zoom == 1)
    }

    @Test func zoomHoldsThePointUnderThePointer() {
        let viewport = CGSize(width: 800, height: 600)
        let camera = AgentMindmapCamera(center: CGPoint(x: 40, y: -20), zoom: 0.8)
        let anchor = CGPoint(x: 100, y: 450)
        let before = camera.toMap(anchor, in: viewport)
        let after = camera.zoomed(to: 1.5, around: anchor, in: viewport).toMap(anchor, in: viewport)
        #expect(abs(before.x - after.x) < 0.01 && abs(before.y - after.y) < 0.01)
        #expect(camera.zoomed(to: 100, in: viewport).zoom == AgentMindmapCamera.zoomRange.upperBound)

        let moved = camera.panned(by: CGSize(width: 30, height: 10)).toScreen(.zero, in: viewport)
        let origin = camera.toScreen(.zero, in: viewport)
        #expect(abs(moved.x - origin.x - 30) < 0.01 && abs(moved.y - origin.y - 10) < 0.01)
    }

    @Test func scrollingInZoomsInAndScrollingOutZoomsOut() {
        typealias Camera = AgentMindmapCamera
        // A mouse wheel: one notch in is a step in, one notch out a step out.
        #expect(Camera.scroll(CGSize(width: 0, height: 12), precise: false) == .zoom(factor: Camera.zoomStep))
        #expect(Camera.scroll(CGSize(width: 0, height: -12), precise: false) == .zoom(factor: 1 / Camera.zoomStep))
        #expect(Camera.scroll(CGSize(width: 12, height: 0), precise: false) == .zoom(factor: 1))
        // Natural scrolling flips the delta; the same movement still zooms in.
        #expect(
            Camera.scroll(CGSize(width: 0, height: -12), precise: false, inverted: true)
                == .zoom(factor: Camera.zoomStep))
        // A trackpad: 100 points of scrolling in doubles the zoom, and back halves it.
        guard case .zoom(let inward) = Camera.scroll(CGSize(width: 3, height: 100), precise: true),
            case .zoom(let outward) = Camera.scroll(CGSize(width: 0, height: -50), precise: true)
        else {
            Issue.record("a vertical scroll zooms")
            return
        }
        #expect(abs(inward - 2) < 0.0001)
        #expect(abs(outward - 0.7071) < 0.0001)
        #expect(
            Camera.scroll(CGSize(width: 0, height: -100), precise: true, inverted: true)
                == Camera.scroll(CGSize(width: 0, height: 100), precise: true))
        // A sideways swipe moves the map, unless ⌘ is held.
        let sideways = CGSize(width: 40, height: 5)
        #expect(Camera.scroll(sideways, precise: true) == .pan(sideways))
        guard case .zoom = Camera.scroll(sideways, precise: true, command: true) else {
            Issue.record("⌘-scroll zooms")
            return
        }
    }

    @Test func santaStandsClearOfTheAgents() {
        let size = CGSize(width: 1200, height: 650)
        let home = AgentMindmapScene.santaFrame(in: size, avoiding: [])
        #expect(home.midX < size.width / 2 && home.height > size.height * 0.35)
        let moved = AgentMindmapScene.santaFrame(in: size, avoiding: [home])
        #expect(!moved.intersects(home))
        #expect(CGRect(origin: .zero, size: size).contains(moved))
    }

    @Test func matrixGlyphsAreResolvedOnce() {
        #expect(AgentMindmapMatrixGlyphs.outlines.count == AgentMindmapMatrixGlyphs.characters.count)
        #expect(AgentMindmapMatrixGlyphs.outlines.allSatisfy { !$0.isEmpty })
    }

    @Test func platesOverASceneAreOpaque() {
        let plate = NSColor(AgentMindmapBackground.plate(Color.gray.opacity(0.3)))
        #expect(plate.alphaComponent == 1)
    }

    @Test func zoomingNeverLosesTheMap() {
        let viewport = CGSize(width: 800, height: 600)
        let camera = AgentMindmapCamera(center: .zero, zoom: 1)
        let corner = CGPoint(x: 799, y: 599)
        let zoomed = camera.zoomed(to: 2, around: corner, in: viewport)
        let limit = AgentMindmapLayout.clamp(CGPoint(x: 1e6, y: 1e6))
        #expect(abs(zoomed.center.x) <= limit.x && abs(zoomed.center.y) <= limit.y)
    }
}

@Suite(.serialized)
@MainActor
struct AgentMindmapWindowTests {

    private func makeAgent(_ own: [AgentQuickAction]? = nil) -> Agent {
        let agent = Agent(name: "Map-\(UUID().uuidString.prefix(6))", chatQuickActions: own)
        AgentManager.shared.add(agent)
        return agent
    }

    private func stored(_ title: String, agent: UUID) -> ChatSessionData {
        let data = ChatSessionData(
            id: UUID(), title: title, turns: [ChatTurnData(role: .user, content: "\(title) question")],
            agentId: agent)
        ChatSessionsManager.shared.save(data)
        return data
    }

    @Test func positionsSurviveARelaunchUntilReset() throws {
        let suite = "AgentMindmapTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = AgentMindmapLayoutStore(defaults: defaults)
        #expect(!store.isCustomized)
        store.move("a", to: CGPoint(x: 120, y: -80), keeping: ["a": .zero, "b": CGPoint(x: 400, y: 0)])
        store.move("b", to: CGPoint(x: 500, y: 10), keeping: ["a": .zero])

        let relaunched = AgentMindmapLayoutStore(defaults: defaults)
        #expect(relaunched.positions == ["a": CGPoint(x: 120, y: -80), "b": CGPoint(x: 500, y: 10)])
        relaunched.reset()
        #expect(!AgentMindmapLayoutStore(defaults: defaults).isCustomized)
    }

    @Test func shortcutTogglesTheMap() async throws {
        #expect(AppShortcut.agentMindmap.displayString(cmdNStartsNewChat: true) == "⇧⌘K")
        #expect(AppShortcut.agentMindmap.category == .view)
        let mindmapKeys = AppShortcut.agentMindmap.keys
        for command in AppShortcut.allCases where command != .agentMindmap {
            #expect(
                !command.boundKeys(cmdNStartsNewChat: true).contains(mindmapKeys)
                    && !command.boundKeys(cmdNStartsNewChat: false).contains(mindmapKeys),
                "⇧⌘K is also bound to \(command)")
        }
        try await ChatHistoryTestStorage.run {
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            #expect(window.availableWindowShortcuts.contains(.agentMindmap))

            window.toggleCommandPalette()
            window.toggleAgentMindmap()
            #expect(window.showsAgentMindmap)
            #expect(!window.isCommandPalettePresented)
            #expect(window.isChatContentCovered)
            #expect(window.availableWindowShortcuts.contains(.back))
            #expect(!window.availableWindowShortcuts.contains(.toggleSidebar))
            #expect(!window.availableWindowShortcuts.contains(.find))

            window.toggleAgentMindmap()
            #expect(window.mainSurface == .chat)

            let command = try #require(window.commandPaletteActions().first { $0.command.id == "go.agentMindmap" })
            #expect(command.shortcut == "⇧⌘K")
            window.runCommandPaletteAction(command)
            #expect(window.showsAgentMindmap)
            window.toggleAgentMindmap()
            #expect(window.mainSurface == .chat, "opened from the rail, the shortcut still closes it")
        }
    }

    @Test func nodesCarryEachAgentsChatsActionsAndActivity() async throws {
        try await ChatHistoryTestStorage.run {
            let own = actions(3)
            let agent = makeAgent(own)
            defer { Task { _ = await AgentManager.shared.delete(id: agent.id) } }
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }

            let mine = ChatSessionData(title: "Mine", agentId: agent.id)
            let archived = ChatSessionData(title: "Old", agentId: agent.id, archived: true)
            let other = ChatSessionData(title: "Other", agentId: Agent.defaultId)
            let saved = [mine, archived, other]

            let idle = window.agentMindmapNodes(agents: [.default, agent], saved: saved, statuses: [:])
            let idleNode = try #require(idle.first { $0.scope == .local(agent.id) })
            #expect(idleNode.chats.map(\.id) == [mine.id])
            #expect(idleNode.actions == own)
            #expect(idleNode.status == nil)
            let osaurus = try #require(idle.first { $0.scope == .local(Agent.defaultId) })
            #expect(osaurus.chats.map(\.id) == [other.id], "a blank tab is not a chat")

            let live = window.agentMindmapNodes(
                agents: [.default, agent], saved: saved, statuses: [mine.id: .working])
            #expect(live.first { $0.scope == .local(agent.id) }?.status == .working)
            #expect(live.first { $0.scope == .local(Agent.defaultId) }?.status == nil)
        }
    }

    @Test func anUnsavedRunningChatStillLightsItsAgent() async throws {
        try await ChatHistoryTestStorage.run {
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            let id = UUID()
            window.session.sessionId = id
            let nodes = window.agentMindmapNodes(agents: [.default], saved: [], statuses: [id: .working])
            let osaurus = try #require(nodes.first { $0.scope == .local(Agent.defaultId) })
            #expect(osaurus.status == .working)
        }
    }

    @Test func clicksOpenChatsAndAgentsAndOfferTheWayBack() async throws {
        try await ChatHistoryTestStorage.run {
            let agent = makeAgent()
            defer { Task { _ = await AgentManager.shared.delete(id: agent.id) } }
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            let saved = stored("Map target", agent: agent.id)
            defer { ChatSessionsManager.shared.delete(id: saved.id) }

            window.showMainSurfaceFromRail(.agentMindmap)
            window.openChatFromAgentMindmap(id: saved.id)
            #expect(window.mainSurface == .chat)
            #expect(window.session.sessionId == saved.id)
            #expect(window.surfaceBack?.surface == .agentMindmap)
            #expect(window.returnToPreviousSurface())
            #expect(window.showsAgentMindmap)

            window.openAgentFromAgentMindmap(.local(Agent.defaultId))
            #expect(window.mainSurface == .chat)
            #expect(window.activeScope == .local(Agent.defaultId))

            window.showMainSurfaceFromRail(.agentMindmap)
            window.showAllChatsFromAgentMindmap(.local(agent.id))
            guard case .allChats(let request) = window.chatPage else {
                Issue.record("expected All chats")
                return
            }
            #expect(request.agentId == agent.id)
        }
    }

    @Test func aQuickActionFillsANewChatWithThatAgent() async throws {
        try await ChatHistoryTestStorage.run {
            let own = actions(2)
            let agent = makeAgent(own)
            defer { Task { _ = await AgentManager.shared.delete(id: agent.id) } }
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            window.session.turns.append(ChatTurn(role: .user, content: "busy"))
            let before = window.activeTabId

            window.showMainSurfaceFromRail(.agentMindmap)
            window.runAgentMindmapAction(own[1], for: .local(agent.id))
            #expect(window.mainSurface == .chat)
            #expect(window.activeScope == .local(agent.id))
            #expect(window.session.input == own[1].prompt)
            #expect(window.session.turns.isEmpty)
            #expect(window.tabs.contains { $0.id == before })
            #expect(window.surfaceBack?.surface == .agentMindmap)
        }
    }

    @Test func zoomKeysReachTheMapOnlyWhileItIsOpen() async throws {
        try await ChatHistoryTestStorage.run {
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            window.zoomAgentMindmap(.zoomIn)
            #expect(window.agentMindmapZoom == nil, "off the map, ⌘+ keeps changing the text size")

            window.showMainSurfaceFromRail(.agentMindmap)
            window.zoomAgentMindmap(.zoomIn)
            window.zoomAgentMindmap(.zoomIn)
            #expect(window.agentMindmapZoom == AgentMindmapZoomRequest(command: .zoomIn, count: 2))
            window.zoomAgentMindmap(.resetView)
            #expect(window.agentMindmapZoom == AgentMindmapZoomRequest(command: .resetView, count: 3))

            window.toggleCommandPalette()
            window.zoomAgentMindmap(.zoomOut)
            #expect(window.agentMindmapZoom?.count == 3, "the palette takes the keys while it is open")
        }
    }

    @Test func openingTheMapRemembersTheAgentAndChatItCameFrom() async throws {
        try await ChatHistoryTestStorage.run {
            let agent = makeAgent()
            defer { Task { _ = await AgentManager.shared.delete(id: agent.id) } }
            let window = ChatWindowState(windowId: UUID(), agentId: agent.id)
            defer { window.cleanup() }
            let key = AgentMindmapModel.key(for: .local(agent.id))

            // A blank new chat: the agent, no chat.
            window.showMainSurfaceFromRail(.agentMindmap)
            #expect(window.agentMindmapArrival == AgentMindmapArrival(agentKey: key, chatId: nil, count: 1))

            // A chat with something in it: the agent and that chat.
            window.showMainSurfaceFromRail(.chat)
            window.session.turns.append(ChatTurn(role: .user, content: "hello"))
            let chatId = window.session.sessionId ?? window.activeTabId
            window.toggleAgentMindmap()
            #expect(window.agentMindmapArrival == AgentMindmapArrival(agentKey: key, chatId: chatId, count: 2))

            // All chats is not a selected chat.
            window.showMainSurfaceFromRail(.chat)
            window.showAllChats()
            window.showMainSurfaceFromRail(.agentMindmap)
            #expect(window.agentMindmapArrival == AgentMindmapArrival(agentKey: key, chatId: nil, count: 3))

            // Already on the map: nothing new to blink.
            window.showMainSurface(.agentMindmap)
            #expect(window.agentMindmapArrival?.count == 3)

            // All chats filtered to one agent blinks that agent.
            window.showAllChatsFromAgentMindmap(.local(Agent.defaultId))
            window.toggleAgentMindmap()
            #expect(window.agentMindmapArrival?.agentKey == AgentMindmapModel.key(for: .local(Agent.defaultId)))
            #expect(window.agentMindmapArrival?.chatId == nil)
        }
    }

    @Test func onlyTheChatSurfaceBlinks() async throws {
        try await ChatHistoryTestStorage.run {
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            window.session.turns.append(ChatTurn(role: .user, content: "hello"))
            for surface in [ChatWindowState.MainSurface.home, .insights, .help] {
                window.showMainSurfaceFromRail(.chat)
                window.toggleAgentMindmap()
                #expect(window.agentMindmapArrival != nil)

                window.showMainSurfaceFromRail(surface)
                window.toggleAgentMindmap()
                #expect(window.showsAgentMindmap)
                #expect(window.agentMindmapArrival == nil, "nothing blinks coming from \(surface)")

                // Back from another surface is not coming from chat either.
                window.showMainSurface(surface)
                #expect(window.returnToPreviousSurface())
                #expect(window.showsAgentMindmap && window.agentMindmapArrival == nil)
            }
        }
    }

    @Test func onlyAgentsConfiguredHereShowTheClock() async throws {
        try await ChatHistoryTestStorage.run {
            let agent = makeAgent()
            defer { Task { _ = await AgentManager.shared.delete(id: agent.id) } }
            #expect(ChatWindowState.agentMindmapShowsAutomations(.local(agent.id)))
            #expect(!ChatWindowState.agentMindmapShowsAutomations(.local(Agent.defaultId)))
            #expect(!ChatWindowState.agentMindmapShowsAutomations(.workspace("abc", workspaceId: "w")))
            #expect(!ChatWindowState.agentMindmapShowsAutomations(.hosted(device: "mac", agentId: agent.id)))
        }
    }

    @Test func theBackgroundChoiceIsRememberedAndCanBeTurnedOff() throws {
        let suite = "mindmap-background-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = AgentMindmapBackgroundStore(defaults: defaults)
        #expect(store.background == .none)
        #expect(
            AgentMindmapBackground.allCases.map(\.rawValue)
                == ["none", "extinction", "flowers", "matrix", "snow", "reef", "stars"])
        store.choose(.stars)
        #expect(AgentMindmapBackgroundStore(defaults: defaults).background == .stars)
        store.choose(.none)
        #expect(AgentMindmapBackgroundStore(defaults: defaults).background == .none)

        // A scene's button turns it on, another switches, the active one turns it off.
        store.toggle(.matrix)
        #expect(AgentMindmapBackgroundStore(defaults: defaults).background == .matrix)
        store.toggle(.snow)
        #expect(store.background == .snow)
        store.toggle(.snow)
        #expect(store.background == .none)
        #expect(AgentMindmapBackgroundStore(defaults: defaults).background == .none)
        #expect(AgentMindmapBackground.scenes.count == 6)
        #expect(Set(AgentMindmapBackground.scenes.map(\.symbol)).count == 6)
        for scene in AgentMindmapBackground.scenes {
            #expect(NSImage(systemSymbolName: scene.symbol, accessibilityDescription: nil) != nil)
        }
        defaults.set("sunset", forKey: AgentMindmapBackgroundStore.defaultsKey)
        #expect(AgentMindmapBackgroundStore(defaults: defaults).background == .none, "an unknown name falls back")
    }

    @Test func theMapAnswersTheViewMenusZoomKeys() {
        func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        }
        guard let plus = key("=", 24, .command), let shiftedPlus = key("+", 24, [.command, .shift]),
            let minus = key("-", 27, .command), let zero = key("0", 29, .command),
            let bare = key("=", 24, []), let option = key("-", 27, [.command, .option])
        else {
            Issue.record("could not make key events")
            return
        }
        #expect(ChatWindowManager.agentMindmapZoomCommand(for: plus) == .zoomIn)
        #expect(ChatWindowManager.agentMindmapZoomCommand(for: shiftedPlus) == .zoomIn)
        #expect(ChatWindowManager.agentMindmapZoomCommand(for: minus) == .zoomOut)
        #expect(ChatWindowManager.agentMindmapZoomCommand(for: zero) == .resetView)
        #expect(ChatWindowManager.agentMindmapZoomCommand(for: bare) == nil)
        #expect(ChatWindowManager.agentMindmapZoomCommand(for: option) == nil)
    }
}
