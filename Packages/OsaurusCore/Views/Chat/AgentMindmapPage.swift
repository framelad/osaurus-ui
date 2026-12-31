//
//  AgentMindmapPage.swift
//  osaurus
//
//  The Agent Mindmap: every agent on a circle around a hub, its chats as
//  clouds around it and its first quick actions under it. Agents drag to
//  new places, which `AgentMindmapLayoutStore` remembers. Geometry is
//  `AgentMindmapLayout`; content and clicks are
//  `ChatWindowState+AgentMindmap`.
//

import AppKit
import Combine
import SwiftUI

/// Keeps the map's agents current while the page is on screen.
@MainActor
final class AgentMindmapController: ObservableObject {
    @Published private(set) var nodes: [AgentMindmapModel.Node]
    private let windowState: ChatWindowState
    private var observer: AnyCancellable?

    init(windowState: ChatWindowState) {
        self.windowState = windowState
        nodes = windowState.agentMindmapNodes()
        let changes: [AnyPublisher<Void, Never>] = [
            AgentManager.shared.$agents.map { _ in () }.eraseToAnyPublisher(),
            ChatSessionsManager.shared.$sessions.map { _ in () }.eraseToAnyPublisher(),
            SessionActivityMonitor.shared.$statuses.map { _ in () }.eraseToAnyPublisher(),
            SyncAgentDirectory.shared.$hosts.map { _ in () }.eraseToAnyPublisher(),
            WorkspaceRosterStore.shared.$rosters.map { _ in () }.eraseToAnyPublisher(),
            RemoteAgentManager.shared.$remoteAgents.map { _ in () }.eraseToAnyPublisher(),
            windowState.$tabs.map { _ in () }.eraseToAnyPublisher(),
        ]
        // Publishers fire before their value lands; the delay reads after.
        observer = Publishers.MergeMany(changes)
            .debounce(for: .milliseconds(80), scheduler: DispatchQueue.main)
            .sink { [weak self] in
                MainActor.assumeIsolated { self?.refresh() }
            }
    }

    func refresh() {
        let next = windowState.agentMindmapNodes()
        if next != nodes { nodes = next }
    }
}

private enum AgentMindmapMetrics {
    static let space = "agentMindmap"
    static let dragThreshold: CGFloat = 4
    static let zoomReadoutWidth: CGFloat = 40
    static let wheelLine: CGFloat = 12
    static let clockSide: CGFloat = 18
    static let clockGap: CGFloat = 12
}

struct AgentMindmapPage: View {
    @ObservedObject var windowState: ChatWindowState
    @StateObject private var controller: AgentMindmapController
    @ObservedObject private var layout = AgentMindmapLayoutStore.shared
    @ObservedObject private var background = AgentMindmapBackgroundStore.shared
    @Environment(\.theme) private var theme

    /// Nil while the map fits the window.
    @State private var camera: AgentMindmapCamera?
    @State private var viewport: CGSize = .zero
    @State private var drag: Drag?
    @State private var panStart: AgentMindmapCamera?
    @State private var pinchStart: AgentMindmapCamera?
    /// The count of the last zoom request the page acted on.
    @State private var handledZoom = 0
    /// The agent and chat blinking for the current opening, and whether the
    /// blink is on this instant.
    @State private var arrival: AgentMindmapArrival?
    @State private var blinkOn = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Drag {
        let key: String
        let start: CGPoint
        var point: CGPoint
    }

    init(windowState: ChatWindowState) {
        self.windowState = windowState
        _controller = StateObject(wrappedValue: AgentMindmapController(windowState: windowState))
    }

    private var nodes: [AgentMindmapModel.Node] { controller.nodes }

    private var restingPositions: [String: CGPoint] {
        AgentMindmapLayout.positions(for: nodes.map(\.id), saved: layout.positions)
    }

    var body: some View {
        let resting = restingPositions
        VStack(spacing: theme.space.s0) {
            header(resting)
            GeometryReader { proxy in
                map(resting, in: proxy.size)
                    .onAppear { viewport = proxy.size }
                    .onChange(of: proxy.size) { _, size in viewport = size }
            }
        }
        .background(theme.surface.canvas)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: AppShortcut.agentMindmap.title))
        .accessibilityIdentifier("agentMindmap")
        // On the page, not the map: the map is rebuilt when its size settles,
        // which would cancel the blink halfway through.
        .task(id: windowState.agentMindmapArrival?.count) {
            handledZoom = windowState.agentMindmapZoom?.count ?? 0
            arrival = windowState.agentMindmapArrival
            await blink()
        }
    }

    // MARK: Header

    private func header(_ resting: [String: CGPoint]) -> some View {
        let zoom = shownCamera(resting, in: viewport).zoom
        let working = nodes.filter { $0.status == .working }.count
        return HStack(alignment: .center, spacing: theme.space.s8) {
            VStack(alignment: .leading, spacing: theme.space.s2) {
                HStack(spacing: theme.space.s8) {
                    Text(verbatim: AppShortcut.agentMindmap.title)
                        .textStyle(.title)
                        .foregroundStyle(theme.text.primary)
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                    if working > 0 {
                        StatusChip(L("\(working) running"), tone: .info, showsDot: true)
                            .fixedSize()
                    }
                }
                Text(verbatim: subtitle)
                    .textStyle(.caption)
                    .foregroundStyle(theme.text.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: theme.space.s8)
            backgroundMenu
            if layout.isCustomized {
                SettingsButton(.secondary, "Reset Layout", icon: "arrow.counterclockwise", size: .compact) {
                    withAnimation(theme.motion.springAnimation) {
                        layout.reset()
                        camera = nil
                    }
                }
                .fixedSize()
            }
            HStack(spacing: theme.space.s2) {
                SettingsIconButton("minus.magnifyingglass", help: L("Zoom Out (⌘−)"), size: .compact) {
                    stepZoom(1 / AgentMindmapCamera.zoomStep, resting)
                }
                .disabled(zoom <= AgentMindmapCamera.zoomRange.lowerBound)
                Text(verbatim: "\(Int((zoom * 100).rounded()))%")
                    .textStyle(.footnote, monospacedDigit: true, weight: 500)
                    .foregroundStyle(theme.text.secondary)
                    .frame(minWidth: AgentMindmapMetrics.zoomReadoutWidth)
                    .accessibilityIdentifier("agentMindmap.zoom")
                SettingsIconButton("plus.magnifyingglass", help: L("Zoom In (⌘+)"), size: .compact) {
                    stepZoom(AgentMindmapCamera.zoomStep, resting)
                }
                .disabled(zoom >= AgentMindmapCamera.zoomRange.upperBound)
                SettingsIconButton(
                    "arrow.up.left.and.down.right.magnifyingglass", help: L("Fit to Window (⌘0)"), size: .compact
                ) {
                    withAnimation(theme.motion.standard) { camera = nil }
                }
            }
            .fixedSize()
        }
        .padding(.horizontal, MainPageLayout.horizontalInset(theme))
        .padding(.top, theme.space.s12)
        .padding(.bottom, theme.space.s8)
    }

    /// Picks a background scene, or turns it off.
    private var backgroundMenu: some View {
        Menu {
            ForEach(AgentMindmapBackground.allCases) { choice in
                Button {
                    background.choose(choice)
                } label: {
                    if choice == background.background {
                        Label(choice.title, systemImage: "checkmark")
                    } else {
                        Text(verbatim: choice.title)
                    }
                }
            }
        } label: {
            Image(systemName: "photo")
                .glyphSize(.footnote, weight: .medium)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(Text(verbatim: L("Background")))
        .accessibilityLabel(Text(verbatim: L("Background")))
        .accessibilityValue(Text(verbatim: background.background.title))
        .accessibilityIdentifier("agentMindmap.background")
    }

    private var subtitle: String {
        let agents = nodes.count == 1 ? L("1 agent") : L("\(nodes.count) agents")
        let chatCount = nodes.reduce(0) { $0 + $1.chats.count }
        let chats = chatCount == 1 ? L("1 chat") : L("\(chatCount) chats")
        return [agents, chats, L("Drag an agent to move it")].joined(separator: " · ")
    }

    // MARK: Map

    private func map(_ resting: [String: CGPoint], in size: CGSize) -> some View {
        var positions = resting
        if let drag { positions[drag.key] = drag.point }
        let shown = shownCamera(resting, in: size)
        let placed = positions
        return ZStack {
            if background.background == .none {
                WorkflowCanvasGrid()
            } else {
                AgentMindmapBackgroundView(background: background.background)
            }
            Color.clear
                .contentShape(Rectangle())
                .gesture(panGesture(resting, in: size))
                .simultaneousGesture(doubleClickGesture(resting, in: size))
                .accessibilityHidden(true)
            AgentMindmapLinks(nodes: nodes, positions: placed, camera: shown)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            if nodes.count > 1 {
                hub
                    .scaleEffect(shown.zoom)
                    .position(shown.toScreen(.zero, in: size))
            }
            ForEach(nodes) { node in
                let point = placed[node.id] ?? .zero
                AgentMindmapCluster(
                    node: node,
                    isDragging: drag?.key == node.id,
                    background: background.background,
                    blinksAgent: blinkOn && arrival?.agentKey == node.id,
                    blinkingChat: blinkOn && arrival?.agentKey == node.id ? arrival?.chatId : nil,
                    onOpen: { windowState.openAgentFromAgentMindmap(node.scope) },
                    onDrag: { translation in
                        moveDrag(node.id, by: translation, resting: resting, in: size)
                    },
                    onDrop: { endDrag(resting) },
                    onOpenChat: { windowState.openChatFromAgentMindmap(id: $0) },
                    onShowAll: { windowState.showAllChatsFromAgentMindmap(node.scope) },
                    onAction: { windowState.runAgentMindmapAction($0, for: node.scope) },
                    onAutomations: { windowState.showAgentAutomationsFromAgentMindmap(node.scope) }
                )
                .scaleEffect(shown.zoom)
                .position(shown.toScreen(point, in: size))
                .zIndex(drag?.key == node.id ? 1 : 0)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .coordinateSpace(.named(AgentMindmapMetrics.space))
        .simultaneousGesture(pinchGesture(resting, in: size))
        .background(
            AgentMindmapScrollMonitor { delta, precise, command, location in
                scroll(delta, precise: precise, command: command, at: location, resting: resting, in: size)
            }
        )
        .onChange(of: windowState.agentMindmapZoom) { _, request in
            // A request the page missed while closed is not replayed.
            if let request, request.count > handledZoom { apply(request.command, resting) }
            handledZoom = request?.count ?? handledZoom
        }
    }

    /// Blinks the arrived-from agent, and its chat, on and off a few times.
    /// Reduce Motion holds them lit for the same span instead.
    private func blink() async {
        guard arrival != nil else { return }
        let step = Duration.milliseconds(220)
        if reduceMotion {
            blinkOn = true
            try? await Task.sleep(for: step * (2 * AgentMindmapArrival.blinks))
        } else {
            for _ in 0 ..< AgentMindmapArrival.blinks {
                blinkOn = true
                try? await Task.sleep(for: step)
                blinkOn = false
                if Task.isCancelled { break }
                try? await Task.sleep(for: step)
            }
        }
        blinkOn = false
        arrival = nil
    }

    private var hub: some View {
        Image(systemName: AppMenuSymbol.agentMindmap)
            .glyphSize(.large, weight: .medium)
            .foregroundStyle(theme.text.secondary)
            .frame(width: AgentMindmapLayout.hubDiameter, height: AgentMindmapLayout.hubDiameter)
            .background(Circle().fill(theme.surface.raised))
            .overlay(Circle().strokeBorder(theme.border.strong, lineWidth: theme.stroke.default))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    // MARK: Dragging agents

    private func moveDrag(_ key: String, by translation: CGSize, resting: [String: CGPoint], in size: CGSize) {
        let shown = shownCamera(resting, in: size)
        // Hold the camera still, or a fitted map would slide under the pointer.
        if camera == nil { camera = shown }
        let start: CGPoint
        if let drag, drag.key == key { start = drag.start } else { start = resting[key] ?? .zero }
        let point = AgentMindmapLayout.clamp(
            CGPoint(x: start.x + translation.width / shown.zoom, y: start.y + translation.height / shown.zoom))
        drag = Drag(key: key, start: start, point: point)
    }

    private func endDrag(_ resting: [String: CGPoint]) {
        guard let drag else { return }
        layout.move(drag.key, to: drag.point, keeping: resting)
        self.drag = nil
    }

    // MARK: Camera

    private func shownCamera(_ resting: [String: CGPoint], in size: CGSize) -> AgentMindmapCamera {
        camera ?? AgentMindmapCamera.fitting(AgentMindmapLayout.bounds(of: resting.values), in: size)
    }

    private func stepZoom(_ factor: CGFloat, _ resting: [String: CGPoint], around anchor: CGPoint? = nil) {
        let shown = shownCamera(resting, in: viewport)
        withAnimation(theme.motion.quick) {
            camera = shown.zoomed(to: shown.zoom * factor, around: anchor, in: viewport)
        }
    }

    /// ⌘+ zooms in, ⌘− zooms out, and ⌘0 fits the map back in the window.
    private func apply(_ command: AgentMindmapZoomRequest.Command, _ resting: [String: CGPoint]) {
        switch command {
        case .zoomIn: stepZoom(AgentMindmapCamera.zoomStep, resting)
        case .zoomOut: stepZoom(1 / AgentMindmapCamera.zoomStep, resting)
        case .resetView: withAnimation(theme.motion.standard) { camera = nil }
        }
    }

    /// A double-click on the background zooms in a step around that point.
    private func doubleClickGesture(_ resting: [String: CGPoint], in size: CGSize) -> some Gesture {
        SpatialTapGesture(count: 2, coordinateSpace: .named(AgentMindmapMetrics.space))
            .onEnded { value in stepZoom(AgentMindmapCamera.zoomStep, resting, around: value.location) }
    }

    private func panGesture(_ resting: [String: CGPoint], in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: AgentMindmapMetrics.dragThreshold)
            .onChanged { value in
                let start = panStart ?? shownCamera(resting, in: size)
                panStart = start
                camera = start.panned(by: value.translation)
            }
            .onEnded { _ in panStart = nil }
    }

    private func pinchGesture(_ resting: [String: CGPoint], in size: CGSize) -> some Gesture {
        MagnifyGesture()
            .onChanged { value in
                let start = pinchStart ?? shownCamera(resting, in: size)
                pinchStart = start
                camera = start.zoomed(to: start.zoom * value.magnification, around: value.startLocation, in: size)
            }
            .onEnded { _ in pinchStart = nil }
    }

    private func scroll(
        _ delta: CGSize, precise: Bool, command: Bool, at location: CGPoint, resting: [String: CGPoint], in size: CGSize
    ) -> Bool {
        guard !windowState.isCommandPalettePresented,
            ThemedAlertCenter.shared.active(for: .chat(windowState.windowId)) == nil
        else { return false }
        let shown = shownCamera(resting, in: size)
        switch AgentMindmapCamera.scroll(delta, precise: precise, command: command) {
        case .zoom(let factor):
            guard factor != 1 else { return true }
            camera = shown.zoomed(to: shown.zoom * factor, around: location, in: size)
        case .pan(let delta):
            camera = shown.panned(by: delta)
        }
        return true
    }
}

// MARK: - Links

/// The lines from the hub to each agent and from each agent to its clouds.
private struct AgentMindmapLinks: View {
    let nodes: [AgentMindmapModel.Node]
    let positions: [String: CGPoint]
    let camera: AgentMindmapCamera
    @Environment(\.theme) private var theme

    var body: some View {
        let links = nodes.map { node in
            Link(
                point: positions[node.id] ?? .zero,
                anchor: AgentMindmapLayout.linkAnchor(at: positions[node.id] ?? .zero, actionCount: node.actions.count),
                clouds: AgentMindmapLayout.cloudOffsets(count: node.cloudCount),
                live: node.shownChats.map(\.status),
                ink: theme.dataInk(seed: node.badge.colorSeed),
                status: node.status)
        }
        let info = theme.status.info.foreground
        let warning = theme.status.warning.foreground
        let width = max(1, CGFloat(theme.stroke.focus) * camera.zoom)
        let camera = camera
        return Canvas { context, size in
            let hub = camera.toScreen(.zero, in: size)
            func color(_ status: SessionActivityMonitor.Status?, _ ink: Color) -> Color {
                switch status {
                case .working?: info
                case .waitingForInput?: warning
                case nil: ink
                }
            }
            for link in links {
                let center = camera.toScreen(link.point, in: size)
                if links.count > 1 {
                    let end = camera.toScreen(link.anchor, in: size)
                    var path = Path()
                    path.move(to: hub)
                    let bend =
                        link.anchor == link.point
                        ? CGPoint(x: (hub.x + end.x) / 2, y: hub.y) : CGPoint(x: end.x, y: hub.y)
                    path.addQuadCurve(to: end, control: bend)
                    var layer = context
                    layer.opacity = link.status == nil ? 0.55 : 1
                    layer.stroke(
                        path, with: .color(color(link.status, link.ink)),
                        style: StrokeStyle(lineWidth: width * 1.5, lineCap: .round))
                }
                for (index, offset) in link.clouds.enumerated() {
                    let end = camera.toScreen(
                        CGPoint(x: link.point.x + offset.x, y: link.point.y + offset.y), in: size)
                    let status = index < link.live.count ? link.live[index] : nil
                    var path = Path()
                    path.move(to: center)
                    path.addQuadCurve(to: end, control: CGPoint(x: center.x, y: end.y))
                    var layer = context
                    layer.opacity = status == nil ? 0.4 : 1
                    layer.stroke(
                        path, with: .color(color(status, link.ink)),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                }
            }
        }
    }

    private struct Link {
        let point: CGPoint
        let anchor: CGPoint
        let clouds: [CGPoint]
        let live: [SessionActivityMonitor.Status?]
        let ink: Color
        let status: SessionActivityMonitor.Status?
    }
}

// MARK: - One agent

/// An agent with its clouds and quick actions, centered on its avatar.
private struct AgentMindmapCluster: View {
    let node: AgentMindmapModel.Node
    let isDragging: Bool
    /// The chosen background scene, or none.
    var background: AgentMindmapBackground = .none
    /// The map opened from this agent: its ring and name blink.
    var blinksAgent = false
    /// The chat the window was showing, when it belongs to this agent.
    var blinkingChat: UUID? = nil
    let onOpen: () -> Void
    let onDrag: (CGSize) -> Void
    let onDrop: () -> Void
    let onOpenChat: (UUID) -> Void
    let onShowAll: () -> Void
    let onAction: (AgentQuickAction) -> Void
    var onAutomations: () -> Void = {}

    @Environment(\.theme) private var theme
    @State private var isHovered = false
    /// Where the press that became a drag started.
    @State private var dragOrigin: CGPoint?

    private typealias Layout = AgentMindmapLayout

    var body: some View {
        let ink = theme.dataInk(seed: node.badge.colorSeed)
        let wash = theme.dataWash(seed: node.badge.colorSeed)
        let offsets = Layout.cloudOffsets(count: node.cloudCount)
        let chats = node.shownChats
        // A chat that did not fit blinks on the cloud that opens the rest.
        let chatIsHidden = blinkingChat.map { id in !chats.contains { $0.id == id } } ?? false
        let actionOffsets = Layout.actionOffsets(count: node.actions.count)
        let bounds = Layout.clusterBounds
        ZStack {
            ForEach(Array(offsets.enumerated()), id: \.offset) { index, offset in
                Group {
                    if index < chats.count {
                        let chat = chats[index]
                        AgentMindmapCloud(
                            title: chat.title, detail: Self.detail(chat), status: chat.status,
                            isPinned: chat.isPinned, ink: ink, wash: wash, help: chat.title,
                            blinks: chat.id == blinkingChat
                        ) { onOpenChat(chat.id) }
                    } else {
                        AgentMindmapCloud(
                            title: L("+\(node.hiddenChatCount) more"), detail: L("All chats"), status: nil,
                            isPinned: false, ink: ink, wash: wash, help: L("All \(node.chats.count) chats"),
                            blinks: chatIsHidden,
                            action: onShowAll)
                    }
                }
                .offset(x: offset.x, y: offset.y)
            }
            ForEach(Array(node.actions.enumerated()), id: \.offset) { index, action in
                AgentMindmapActionButton(action: action, ink: ink) { onAction(action) }
                    .offset(x: actionOffsets[index].x, y: actionOffsets[index].y)
            }
            handle
        }
        .frame(width: bounds.width, height: 2 * max(-bounds.minY, bounds.maxY))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: node.badge.name))
    }

    private static func detail(_ chat: AgentMindmapModel.Chat) -> String {
        chat.status.map(statusText) ?? compactRelativeAge(chat.updatedAt)
    }

    static func statusText(_ status: SessionActivityMonitor.Status) -> String {
        switch status {
        case .working: LCached("Working…")
        case .waitingForInput: LCached("Needs your input")
        }
    }

    private var statusLine: String {
        if let status = node.status { return Self.statusText(status) }
        if let origin = node.origin { return origin }
        switch node.chats.count {
        case 0: return L("No chats yet")
        case 1: return L("1 chat")
        default: return L("\(node.chats.count) chats")
        }
    }

    private var statusColor: Color {
        switch node.status {
        case .working?: theme.status.info.foreground
        case .waitingForInput?: theme.status.warning.foreground
        case nil: theme.text.tertiary
        }
    }

    /// The avatar and name: click to open the agent, drag to move it.
    private var handle: some View {
        ZStack {
            ZStack {
                if blinksAgent {
                    Circle()
                        .strokeBorder(theme.border.focus, lineWidth: theme.stroke.focus * 2)
                        .frame(width: Layout.ringDiameter, height: Layout.ringDiameter)
                } else if let status = node.status {
                    AgentMindmapGlow(status: status)
                } else if isHovered || isDragging {
                    Circle()
                        .strokeBorder(theme.border.strong, lineWidth: theme.stroke.focus)
                        .frame(width: Layout.ringDiameter, height: Layout.ringDiameter)
                }
                AgentAvatarView(
                    mascotId: node.badge.mascotId,
                    name: node.badge.name,
                    tint: theme.dataInk(seed: node.badge.colorSeed),
                    diameter: Layout.avatarDiameter,
                    customImageURL: node.badge.customImageURL,
                    monogramFontSize: 22,
                    borderWidth: 2,
                    followsLibrarySize: false
                )
                .background(Circle().fill(theme.surface.canvas))
                .scaleEffect(isDragging ? 1.08 : 1)
                .animation(theme.motion.quick, value: isDragging)
            }
            .frame(width: Layout.ringDiameter, height: Layout.ringDiameter)
            .contentShape(Circle())
            .modifier(handleInput)

            VStack(spacing: theme.space.s0) {
                Text(verbatim: node.badge.name)
                    .textStyle(.label, weight: 600)
                    .foregroundStyle(blinksAgent ? theme.border.focus : theme.text.primary)
                Text(verbatim: statusLine)
                    .textStyle(.footnote, weight: node.status == nil ? nil : 500)
                    .foregroundStyle(statusColor)
            }
            .lineLimit(1)
            .padding(.horizontal, theme.space.s6)
            .background {
                // On a scene, a plate behind the name keeps it readable.
                if background != .none {
                    RoundedRectangle(cornerRadius: theme.radius.small).fill(theme.surface.canvas)
                }
            }
            .contentShape(Rectangle())
            .modifier(handleInput)
            .frame(maxWidth: Layout.labelWidth)
            .offset(y: (Layout.nameY + Layout.statusY) / 2)
            if ChatWindowState.agentMindmapShowsAutomations(node.scope) {
                automationsButton
                    .offset(x: nameWidth / 2 + AgentMindmapMetrics.clockGap, y: Layout.nameY)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: node.badge.name))
        .accessibilityValue(Text(verbatim: blinksAgent ? L("Highlighted") : statusLine))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onOpen() }
        .accessibilityIdentifier("agentMindmap.agent.\(node.badge.name)")
    }

    /// Roughly how wide the name draws, to set the clock just past it.
    private var nameWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: theme.scaledTextStyle(.label).size, weight: .semibold)
        let width = (node.badge.name as NSString).size(withAttributes: [.font: font]).width
        return min(width, Layout.labelWidth)
    }

    /// Opens the agent's Automations list in Settings.
    private var automationsButton: some View {
        Button(action: onAutomations) {
            Image(systemName: "clock")
                .glyphSize(.footnote, weight: .medium)
                .foregroundStyle(theme.text.secondary)
                .frame(width: AgentMindmapMetrics.clockSide, height: AgentMindmapMetrics.clockSide)
                .background(Circle().fill(theme.surface.raised))
                .overlay(Circle().strokeBorder(theme.border.default, lineWidth: theme.stroke.default))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(Text(verbatim: L("Automations")))
        .accessibilityLabel(Text(verbatim: L("Automations for \(node.badge.name)")))
        .accessibilityIdentifier("agentMindmap.automations.\(node.badge.name)")
    }

    /// One gesture for click and drag, so dropping an agent never opens it.
    private var handleInput: AgentMindmapHandleInput<some Gesture> {
        let gesture = DragGesture(minimumDistance: 0, coordinateSpace: .named(AgentMindmapMetrics.space))
            .onChanged { value in
                let distance = hypot(value.translation.width, value.translation.height)
                guard dragOrigin == value.startLocation || distance >= AgentMindmapMetrics.dragThreshold else {
                    return
                }
                dragOrigin = value.startLocation
                onDrag(value.translation)
            }
            .onEnded { value in
                let moved = dragOrigin == value.startLocation
                dragOrigin = nil
                if moved { onDrop() } else { onOpen() }
            }
        return AgentMindmapHandleInput(gesture: gesture, isDragging: isDragging, isHovered: $isHovered)
    }
}

private struct AgentMindmapHandleInput<G: Gesture>: ViewModifier {
    let gesture: G
    let isDragging: Bool
    @Binding var isHovered: Bool

    func body(content: Content) -> some View {
        content
            .gesture(gesture)
            .onHover { isHovered = $0 }
            .pointerStyle(isDragging ? .grabActive : .grabIdle)
    }
}

// MARK: - Glow

/// The glowing circle around an agent with a live run. It breathes while
/// the run works and holds still while it waits on the person.
private struct AgentMindmapGlow: View {
    let status: SessionActivityMonitor.Status
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let period: Double = 1.8
    private static let lineWidth: CGFloat = 3

    var body: some View {
        let animates = status == .working && !reduceMotion
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animates)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            let phase = time.truncatingRemainder(dividingBy: Self.period) / Self.period
            let breath = animates ? 0.5 + 0.5 * sin(phase * 2 * .pi) : 0.7
            glow(breath: breath, turn: animates ? phase : nil)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func glow(breath: Double, turn: Double?) -> some View {
        let tone = status == .working ? theme.status.info : theme.status.warning
        let diameter = AgentMindmapLayout.ringDiameter
        return ZStack {
            Circle()
                .fill(tone.background)
                .frame(width: diameter, height: diameter)
            Circle()
                .stroke(tone.foreground, lineWidth: Self.lineWidth * 2.5)
                .frame(width: diameter, height: diameter)
                .blur(radius: 6 + 4 * breath)
                .opacity(0.55 + 0.45 * breath)
            Circle()
                .stroke(tone.foreground, lineWidth: Self.lineWidth)
                .frame(width: diameter, height: diameter)
                .shadow(color: tone.foreground, radius: 4 + 6 * breath)
            if let turn {
                Circle()
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [tone.background, tone.foreground]), center: .center),
                        lineWidth: Self.lineWidth + 1
                    )
                    .frame(width: diameter, height: diameter)
                    .rotationEffect(.degrees(turn * 360))
            }
        }
    }
}

// MARK: - Clouds

private struct AgentMindmapCloud: View {
    let title: String
    let detail: String
    let status: SessionActivityMonitor.Status?
    let isPinned: Bool
    let ink: Color
    let wash: Color
    let help: String
    /// The map opened from this chat: the cloud blinks.
    var blinks = false
    let action: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    private var edge: Color {
        if blinks { return theme.border.focus }
        switch status {
        case .working?: return theme.status.info.foreground
        case .waitingForInput?: return theme.status.warning.foreground
        case nil: return isHovered ? ink : theme.border.default
        }
    }

    private var fill: Color {
        switch status {
        case .working?: theme.status.info.background
        case .waitingForInput?: theme.status.warning.background
        case nil: wash
        }
    }

    var body: some View {
        let size = AgentMindmapLayout.cloudSize
        Button(action: action) {
            VStack(spacing: theme.space.s0) {
                Text(verbatim: title)
                    .textStyle(.footnote, weight: 500)
                    .foregroundStyle(theme.text.primary)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: theme.space.s2) {
                    if isPinned {
                        Image(systemName: "pin.fill")
                            .glyphSize(.tiny)
                            .rotationEffect(.degrees(45))
                            .accessibilityLabel(Text(verbatim: LCached("Pinned")))
                    }
                    Text(verbatim: detail)
                        .textStyle(.micro)
                }
                .foregroundStyle(status == nil ? theme.text.secondary : edge)
                .lineLimit(1)
            }
            .padding(.horizontal, theme.space.s14)
            .padding(.top, theme.space.s8)
            .frame(width: size.width, height: size.height)
            .background {
                ZStack {
                    AgentMindmapCloudShape().fill(theme.surface.canvas)
                    AgentMindmapCloudShape().fill(theme.surface.raised)
                    AgentMindmapCloudShape().fill(fill)
                        .opacity(status != nil || isHovered ? 1 : 0.6)
                    AgentMindmapCloudShape()
                        .stroke(edge, lineWidth: status == nil && !blinks ? theme.stroke.default : theme.stroke.focus)
                }
            }
            .contentShape(AgentMindmapCloudShape())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(theme.motion.quick, value: isHovered)
        .pointerStyle(.link)
        .help(Text(verbatim: help))
        .accessibilityElement(children: .combine)
    }
}

/// A cloud: a pill with puffs along its top.
struct AgentMindmapCloudShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        func puff(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> Path {
            Path(ellipseIn: CGRect(x: rect.minX + x * w, y: rect.minY + y * h, width: width * w, height: height * h))
        }
        let base = CGRect(x: rect.minX, y: rect.minY + 0.2 * h, width: w, height: 0.8 * h)
        var path = Path(roundedRect: base, cornerSize: CGSize(width: base.height / 2, height: base.height / 2))
        path = path.union(puff(0.08, 0.08, 0.36, 0.6))
        path = path.union(puff(0.30, 0.0, 0.42, 0.7))
        path = path.union(puff(0.58, 0.08, 0.34, 0.6))
        return path
    }
}

// MARK: - Quick actions

private struct AgentMindmapActionButton: View {
    let action: AgentQuickAction
    let ink: Color
    let run: () -> Void

    @Environment(\.theme) private var theme
    @State private var isHovered = false

    var body: some View {
        let size = AgentMindmapLayout.actionSize
        Button(action: run) {
            HStack(spacing: theme.space.s4) {
                Image(systemName: action.icon)
                    .glyphSize(.footnote, weight: .medium)
                    .foregroundStyle(ink)
                    .accessibilityHidden(true)
                Text(verbatim: action.text)
                    .textStyle(.footnote, weight: 500)
                    .foregroundStyle(isHovered ? theme.text.primary : theme.text.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, theme.space.s8)
            .frame(width: size.width, height: size.height)
            .background {
                ZStack {
                    Capsule().fill(theme.surface.canvas)
                    Capsule().fill(theme.action.secondary[isHovered ? .hover : .default].background)
                    Capsule().strokeBorder(
                        isHovered ? theme.border.strong : theme.action.border, lineWidth: theme.stroke.default)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .animation(theme.motion.quick, value: isHovered)
        .pointerStyle(.link)
        .help(Text(verbatim: action.prompt))
    }
}

// MARK: - Scrolling

/// Hands scroll wheel and trackpad scrolling over the map to the camera.
/// The callback gets the delta, whether it is precise, whether ⌘ is held,
/// and the pointer, in the map's coordinates.
private struct AgentMindmapScrollMonitor: NSViewRepresentable {
    let onScroll: (CGSize, Bool, Bool, CGPoint) -> Bool

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.onScroll = onScroll
    }

    static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
        view.stop()
    }

    final class MonitorView: NSView {
        var onScroll: (CGSize, Bool, Bool, CGPoint) -> Bool = { _, _, _, _ in false }
        private var monitor: Any?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                let consumed = MainActor.assumeIsolated { self?.consumes(event) ?? false }
                return consumed ? nil : event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func consumes(_ event: NSEvent) -> Bool {
            guard let window, event.window === window else { return false }
            let location = convert(event.locationInWindow, from: nil)
            guard bounds.contains(location) else { return false }
            let precise = event.hasPreciseScrollingDeltas
            let scale = precise ? 1 : AgentMindmapMetrics.wheelLine
            let delta = CGSize(width: event.scrollingDeltaX * scale, height: event.scrollingDeltaY * scale)
            let command = event.modifierFlags.contains(.command)
            return onScroll(delta, precise, command, location)
        }
    }
}
