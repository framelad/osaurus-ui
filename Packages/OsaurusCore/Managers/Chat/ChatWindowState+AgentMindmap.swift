//
//  ChatWindowState+AgentMindmap.swift
//  osaurus
//
//  The Agent Mindmap's hold on a chat window: opening and closing it, the
//  agents and chats it gathers, and what a click on it does. Every click
//  goes through the same calls the sidebar and the palette use.
//

import Foundation

extension ChatWindowState {

    // MARK: Presentation

    var showsAgentMindmap: Bool { mainSurface == .agentMindmap }

    /// ⇧⌘K. Opens the map as a jump, so Back returns to the page it was
    /// opened from; pressed again, it goes back there.
    func toggleAgentMindmap() {
        guard ThemedAlertCenter.shared.active(for: .chat(windowId)) == nil else { return }
        dismissCommandPalette()
        guard showsAgentMindmap else {
            showMainSurface(.agentMindmap)
            return
        }
        if !returnToPreviousSurface() { showMainSurfaceFromRail(.chat) }
        focusComposer()
    }

    /// Records the agent the chat surface is on, and the chat when its
    /// conversation is showing, so the map blinks them when it opens. From
    /// any other surface nothing blinks. Every way onto the map calls this
    /// first: the shortcut, the rail, the menu, the palette and Back.
    func noteAgentMindmapArrival() {
        guard mainSurface != .agentMindmap else { return }
        guard mainSurface == .chat else {
            agentMindmapArrival = nil
            return
        }
        var scope = activeScope
        var chatId: UUID?
        if case .allChats(let request) = chatPage, let id = request.agentId {
            scope = .local(id)
        } else if chatPage == .conversation, let tab = activeTab, Self.isStripTab(tab) {
            let live = tab.session
            let isChat =
                live.sessionId.map { ChatSessionsManager.shared.session(for: $0) != nil } ?? false
                || !live.turns.isEmpty || live.isStreaming
            if isChat { chatId = live.sessionId ?? tab.id }
        }
        agentMindmapArrival = AgentMindmapArrival(
            agentKey: AgentMindmapModel.key(for: scope), chatId: chatId,
            count: (agentMindmapArrival?.count ?? 0) + 1)
    }

    /// ⌘+ / ⌘− / ⌘0 while the map is open. The View menu's Zoom In, Zoom Out
    /// and Actual Size change the app's text size everywhere else.
    func zoomAgentMindmap(_ command: AgentMindmapZoomRequest.Command) {
        guard showsAgentMindmap, !isCommandPalettePresented,
            ThemedAlertCenter.shared.active(for: .chat(windowId)) == nil
        else { return }
        agentMindmapZoom = AgentMindmapZoomRequest(command: command, count: (agentMindmapZoom?.count ?? 0) + 1)
    }

    // MARK: Content

    /// Every agent the sidebar lists, with its chats and quick actions.
    func agentMindmapNodes(
        agents: [Agent]? = nil,
        saved: [ChatSessionData]? = nil,
        statuses: [UUID: SessionActivityMonitor.Status]? = nil
    ) -> [AgentMindmapModel.Node] {
        let agents = agents ?? AgentManager.shared.agents
        var nodes = AgentMindmapModel.listedAgents(agents).map { agent in
            AgentMindmapModel.Node(
                scope: .local(agent.id),
                badge: ChatAgentBadge(
                    name: agent.displayName, colorSeed: agent.name, mascotId: agent.avatar,
                    customImageURL: agent.customAvatarURL),
                actions: AgentMindmapModel.actions(for: agent))
        }
        nodes += Self.agentMindmapRemoteNodes(localAgents: agents)

        let chats = agentMindmapChats(
            saved: saved ?? ChatSessionsManager.shared.sessions,
            statuses: statuses ?? SessionActivityMonitor.shared.statuses)
        for index in nodes.indices {
            nodes[index].chats = AgentMindmapModel.ordered(chats[nodes[index].scope] ?? [])
        }
        return nodes
    }

    /// Agents on the person's other Macs and agents shared with them. Their
    /// quick actions are only known once a chat connects, so the map
    /// offers none.
    private static func agentMindmapRemoteNodes(localAgents: [Agent]) -> [AgentMindmapModel.Node] {
        var found: [(scope: ChatTabScope, origin: String?)] = []

        for host in SyncAgentDirectory.shared.hosts {
            for entry in host.agents {
                guard let id = UUID(uuidString: entry.id) else { continue }
                found.append((.hosted(device: host.device, agentId: id), String(format: L("On %@"), host.name)))
            }
        }

        func addShared(_ rawAddress: String, workspaceId: String, origin: String?) {
            let address = rawAddress.lowercased()
            guard !WorkspaceRosterStore.isHostedHere(address: address, localAgents: localAgents) else { return }
            found.append((.workspace(address, workspaceId: workspaceId), origin))
        }

        let rosters = WorkspaceRosterStore.shared.rosters
        for roster in rosters {
            for member in roster.agents {
                addShared(member.agentAddress, workspaceId: roster.id, origin: roster.workspace.name)
            }
        }
        let remotes = RemoteAgentManager.shared.remoteAgents
        let orphaned = ChatSessionSidebar.orphanedWorkspacePairings(remotes, loadedRosterIds: Set(rosters.map(\.id)))
        for workspaceId in orphaned.keys.sorted() {
            for remote in orphaned[workspaceId] ?? [] {
                addShared(remote.agentAddress, workspaceId: workspaceId, origin: nil)
            }
        }
        let onRoster = Set(rosters.flatMap { $0.agents.map { $0.agentAddress.lowercased() } })
        for remote in remotes.sorted(by: { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending })
        where ChatSessionSidebar.isDirectlyShared(
            remote, onRoster: onRoster.contains(remote.agentAddress.lowercased()), isOwn: false)
        {
            addShared(remote.agentAddress, workspaceId: "", origin: LCached("Shared with you"))
        }
        var seen: Set<ChatTabScope> = []
        return found.filter { seen.insert($0.scope).inserted }.map {
            AgentMindmapModel.Node(scope: $0.scope, badge: ChatAgentBadge.of($0.scope), origin: $0.origin)
        }
    }

    /// Saved chats, this window's unsaved ones and live runs elsewhere, by
    /// agent. An archived chat shows only while a run is live on it.
    private func agentMindmapChats(
        saved: [ChatSessionData],
        statuses: [UUID: SessionActivityMonitor.Status]
    ) -> [ChatTabScope: [AgentMindmapModel.Chat]] {
        var result: [ChatTabScope: [AgentMindmapModel.Chat]] = [:]
        var seen: Set<UUID> = []
        let me = SyncService.shared.core?.deviceKey()

        for row in saved {
            let status = statuses[row.id]
            guard AllChatsModel.isListed(row), !row.archived || status != nil,
                seen.insert(row.id).inserted
            else { continue }
            result[ChatAgentBadge.scope(of: row, me: me), default: []].append(
                .init(
                    id: row.id, title: AgentMindmapModel.title(row.title), updatedAt: row.updatedAt,
                    isPinned: row.pinned, status: status))
        }

        func addLive(_ live: ChatSession, id: UUID) {
            let status = live.sessionId.flatMap { statuses[$0] }
            guard !live.archived || status != nil, seen.insert(id).inserted else { return }
            result[ChatTabScope.of(live), default: []].append(
                .init(
                    id: id, title: AgentMindmapModel.title(live.title), updatedAt: live.updatedAt,
                    isPinned: live.pinned, status: status))
        }

        for tab in tabs where Self.isStripTab(tab) {
            let live = tab.session
            let isLive = live.sessionId.map { statuses[$0] != nil } ?? false
            let hasContent =
                tab.isHibernated || !live.turns.isEmpty || live.isStreaming || live.awaitingClarify != nil
                || live.isHydratingTranscript
            guard isLive || hasContent else { continue }
            addLive(live, id: live.sessionId ?? tab.id)
        }
        for id in statuses.keys where !seen.contains(id) {
            if let live = Self.agentMindmapLiveSession(id) { addLive(live, id: id) }
        }
        return result
    }

    private static func agentMindmapLiveSession(_ id: UUID) -> ChatSession? {
        ChatWindowManager.shared.session(forSessionId: id)
            ?? BackgroundTaskManager.shared.liveTask(forSessionId: id)?.chatSession
            ?? LiveChatSessionRegistry.shared.liveSession(for: id)
    }

    // MARK: Actions

    /// A chat's cloud: its tab when it has one, else a new tab.
    func openChatFromAgentMindmap(id: UUID) {
        if tabs.contains(where: { $0.session.sessionId == id || $0.id == id })
            || ChatSessionsManager.shared.session(for: id) != nil
        {
            openChatFromCommandPalette(id: id)
            return
        }
        if ChatWindowManager.shared.revealOpenSession(id, excludingWindowId: windowId) != nil { return }
        if let task = BackgroundTaskManager.shared.liveTask(forSessionId: id) {
            attachBackgroundTab(for: task)
            focusTab(forSessionId: id)
        } else if let live = LiveChatSessionRegistry.shared.liveSession(for: id) {
            if let activeTab, !Self.isStripTab(activeTab) { showChatBeforeAgentCreation() }
            openSessionInNewTab(live.toSessionData())
        }
    }

    /// The cloud for the chats that don't fit.
    func showAllChatsFromAgentMindmap(_ scope: ChatTabScope) {
        if let activeTab, !Self.isStripTab(activeTab) { showChatBeforeAgentCreation() }
        switch scope {
        case .local(let id): showAllChats(AllChatsRequest(agentId: id))
        case .workspace, .hosted: showAllChats()
        }
    }

    /// An agent's avatar: the agent, as picking it in the sidebar does.
    func openAgentFromAgentMindmap(_ scope: ChatTabScope) {
        showMainSurface(.chat)
        if let activeTab, !Self.isStripTab(activeTab) { showChatBeforeAgentCreation() }
        showConversation()
        switch scope {
        case .local(let id): switchAgent(to: id)
        case .workspace(let address, let workspaceId): switchToWorkspaceAgent(address: address, workspaceId: workspaceId)
        case .hosted(let device, let id): switchToHostedAgent(device: device, agentId: id)
        }
        focusComposer()
    }

    /// Whether the clock button shows: an agent configured on this Mac.
    /// Automations never run the built-in Osaurus agent, and agents that
    /// run elsewhere are configured where they run.
    static func agentMindmapShowsAutomations(_ scope: ChatTabScope) -> Bool {
        guard case .local(let id) = scope, id != Agent.defaultId, let agent = AgentManager.shared.agent(for: id)
        else { return false }
        return !agent.isBuiltIn
    }

    /// The clock button: the agent's Automations list in Settings.
    func showAgentAutomationsFromAgentMindmap(_ scope: ChatTabScope) {
        guard case .local(let id) = scope, Self.agentMindmapShowsAutomations(scope) else { return }
        AppDelegate.shared?.showAgentDetail(agentId: id, tab: "automation")
    }

    /// A quick action does what it does in a new chat: its prompt waits in
    /// the message field, to finish or send.
    func runAgentMindmapAction(_ action: AgentQuickAction, for scope: ChatTabScope) {
        guard case .local(let id) = scope, AgentManager.shared.agent(for: id) != nil else { return }
        openDraft(agentId: id, input: action.prompt)
    }
}
