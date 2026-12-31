//
//  AgentChatsPopupController.swift
//  osaurus
//
//  Window state for the agent chats popup, and the overlay that draws it
//  beside the agent. The sidebar owns the list; this overlay sits outside
//  the clipped sidebar column so the popup can open beside the agent.
//

import AppKit
import SwiftUI

@MainActor
final class AgentChatsPopupController: ObservableObject {
    @Published private(set) var model = AgentChatsPopupModel()
    /// Agent row frames in the chat shell's coordinate space.
    @Published var frames: [AgentChatsPopupTarget: CGRect] = [:]
    /// Bumped when the sidebar republishes the popup's list.
    @Published private(set) var contentGeneration = 0
    /// Last laid-out popup frame, for hover and click-away hit testing.
    var presentedFrame: CGRect = .zero

    private var contentBuilder: (AgentChatsPopupTarget) -> AnyView = { _ in AnyView(EmptyView()) }
    private var hoverClose: DispatchWorkItem?

    var isPresented: Bool { model.isOpen }

    func publishContent(_ builder: @escaping (AgentChatsPopupTarget) -> AnyView) {
        contentBuilder = builder
        contentGeneration &+= 1
    }

    func content(for target: AgentChatsPopupTarget) -> AnyView {
        contentBuilder(target)
    }

    func updateFrames(_ frames: [AgentChatsPopupTarget: CGRect]) {
        if self.frames != frames { self.frames = frames }
    }

    func hoverBegan(_ target: AgentChatsPopupTarget) {
        hoverClose?.cancel()
        hoverClose = nil
        var next = model
        next.hoverBegan(target)
        commit(next)
    }

    func hoverEndedAgent() {
        scheduleHoverClose { model in
            model.hoverEndedAgent()
        }
    }

    func popupPointer(inside: Bool) {
        if inside {
            hoverClose?.cancel()
            hoverClose = nil
            var next = model
            next.popupPointer(inside: true)
            commit(next)
        } else {
            scheduleHoverClose { model in
                model.popupPointer(inside: false)
            }
        }
    }

    func clickAgent(_ target: AgentChatsPopupTarget) {
        hoverClose?.cancel()
        hoverClose = nil
        var next = model
        next.clickAgent(target)
        commit(next)
    }

    func dismiss() {
        hoverClose?.cancel()
        hoverClose = nil
        guard model.isOpen else { return }
        var next = model
        next.dismiss()
        commit(next)
        presentedFrame = .zero
    }

    /// True when a click landed on the open popup or on its agent row.
    func containsInteraction(_ point: CGPoint) -> Bool {
        if presentedFrame.insetBy(dx: -2, dy: -2).contains(point) { return true }
        guard let target = model.target, let frame = frames[target] else { return false }
        return frame.insetBy(dx: -2, dy: -2).contains(point)
    }

    /// Hover tracking from the window pointer. SwiftUI `onHover` can miss the
    /// exit from the popup, so a hover popup also closes from this path once
    /// the pointer is on neither the agent name nor the popup.
    func pointerMoved(_ point: CGPoint) {
        guard model.mode == .hover, let target = model.target, let agent = frames[target] else { return }
        let popupFrame = presentedFrame
        if AgentChatsPopupPlacement.pointerKeepsHover(point, agent: agent, popup: popupFrame) {
            hoverClose?.cancel()
            hoverClose = nil
            var next = model
            next.pointerOnAgent = agent.insetBy(
                dx: -AgentChatsPopupPlacement.hoverSlop,
                dy: -AgentChatsPopupPlacement.hoverSlop
            ).contains(point)
            next.pointerOnPopup = popupFrame.insetBy(
                dx: -AgentChatsPopupPlacement.hoverSlop,
                dy: -AgentChatsPopupPlacement.hoverSlop
            ).contains(point)
            commit(next)
            return
        }
        scheduleHoverClose { model in
            model.hoverEndedAgent()
            model.popupPointer(inside: false)
        }
    }

    private func scheduleHoverClose(_ apply: @escaping (inout AgentChatsPopupModel) -> Void) {
        hoverClose?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var next = self.model
            apply(&next)
            self.commit(next)
        }
        hoverClose = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
    }

    private func commit(_ next: AgentChatsPopupModel) {
        if model != next { model = next }
    }
}

/// Draws the open agent's chats beside that agent.
struct AgentChatsPopupHost: View {
    @ObservedObject var popup: AgentChatsPopupController
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var measuredHeight: CGFloat = 120

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                // Size the shell without intercepting clicks. Click-away is the
                // event monitor, so empty overlay space stays click-through.
                Color.clear.allowsHitTesting(false)
                if let target = popup.model.target, popup.model.isOpen, let anchor = popup.frames[target] {
                    let size = CGSize(
                        width: AgentChatsPopupPlacement.width,
                        height: min(max(measuredHeight, 44), AgentChatsPopupPlacement.maxHeight)
                    )
                    let placed = AgentChatsPopupPlacement.frame(
                        anchor: anchor,
                        size: size,
                        bounds: CGRect(origin: .zero, size: proxy.size).insetBy(dx: 8, dy: 8)
                    )
                    popup.content(for: target)
                        .id(popup.contentGeneration)
                        .frame(width: AgentChatsPopupPlacement.width, alignment: .topLeading)
                        .frame(maxHeight: AgentChatsPopupPlacement.maxHeight, alignment: .top)
                        .background {
                            GeometryReader { card in
                                Color.clear.preference(key: AgentChatsPopupHeightKey.self, value: card.size.height)
                            }
                        }
                        .onPreferenceChange(AgentChatsPopupHeightKey.self) { height in
                            if height > 0, abs(height - measuredHeight) > 0.5 { measuredHeight = height }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: theme.radius.large, style: .continuous))
                        .settingsChrome(.overlay)
                        .themeElevation(theme.elevation.overlay)
                        .onHover { popup.popupPointer(inside: $0) }
                        .background {
                            GeometryReader { card in
                                Color.clear
                                    .onAppear { popup.presentedFrame = card.frame(in: .named("chatShell")) }
                                    .onChange(of: card.frame(in: .named("chatShell"))) { _, frame in
                                        popup.presentedFrame = frame
                                    }
                            }
                        }
                        .offset(x: placed.frame.minX, y: placed.frame.minY)
                        .transition(slide(opensOnLeft: placed.opensOnLeft))
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("agentChatsPopup")
                }
            }
        }
        .animation(reduceMotion ? nil : theme.motion.quick, value: popup.model.target)
        .animation(reduceMotion ? nil : theme.motion.quick, value: popup.model.mode)
        .background { AgentChatsPopupDismissMonitor(popup: popup) }
    }

    private func slide(opensOnLeft: Bool) -> AnyTransition {
        if reduceMotion { return .opacity }
        return .move(edge: opensOnLeft ? .trailing : .leading).combined(with: .opacity)
    }
}

private struct AgentChatsPopupHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

/// Click-away closes the popup. The click still reaches the control under it.
private struct AgentChatsPopupDismissMonitor: NSViewRepresentable {
    let popup: AgentChatsPopupController

    func makeNSView(context: Context) -> AgentChatsPopupDismissView {
        let view = AgentChatsPopupDismissView()
        view.popup = popup
        return view
    }

    func updateNSView(_ view: AgentChatsPopupDismissView, context: Context) {
        view.popup = popup
        view.syncMonitor()
    }

    static func dismantleNSView(_ view: AgentChatsPopupDismissView, coordinator: ()) {
        view.stopMonitor()
    }
}

private final class AgentChatsPopupDismissView: NSView {
    var popup: AgentChatsPopupController?
    private var monitor: Any?

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        syncMonitor()
    }

    func syncMonitor() {
        guard window != nil else {
            stopMonitor()
            return
        }
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .mouseMoved, .keyDown]) { [weak self] event in
            guard let self, let popup = self.popup, popup.isPresented, let window = self.window else { return event }
            if event.type == .keyDown {
                // Escape closes the popup even when the chat key monitor
                // does not see this window as key.
                if event.keyCode == 53, event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty {
                    popup.dismiss()
                    return nil
                }
                return event
            }
            let point = self.convert(event.locationInWindow, from: nil)
            if event.type == .mouseMoved {
                if event.window === window || event.window == nil {
                    popup.pointerMoved(point)
                }
                return event
            }
            guard event.window === window else {
                popup.dismiss()
                return event
            }
            if !popup.containsInteraction(point) {
                popup.dismiss()
            }
            return event
        }
    }

    func stopMonitor() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
