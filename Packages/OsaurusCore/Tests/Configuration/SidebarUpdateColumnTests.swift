//
//  SidebarUpdateColumnTests.swift
//  osaurusTests
//
//  The left sidebar shows a small update column only while an app update
//  is available. The column keeps the existing install action, and the
//  no-update state adds nothing.
//

import AppKit
import SwiftUI
import Testing

@testable import OsaurusCore

@MainActor
@Suite(.serialized)
struct SidebarUpdateColumnTests {
    @MainActor private final class Probe {
        var clicks = 0
        var contentMinX: CGFloat?
        var hostWidth: CGFloat?
    }

    private static let theme: ThemeProtocol = CustomizableTheme.dark()

    @Test func contentWidthShrinksOnlyWhenAnUpdateIsAvailable() {
        let total: CGFloat = 240
        let column = SidebarUpdateColumnLayout.width(for: Self.theme)
        #expect(column > 0)
        #expect(
            SidebarLeadingUpdateColumn<EmptyView>.contentWidth(
                totalWidth: total, updateAvailable: false, theme: Self.theme) == total)
        #expect(
            SidebarLeadingUpdateColumn<EmptyView>.contentWidth(
                totalWidth: total, updateAvailable: true, theme: Self.theme) == total - column)
    }

    @Test func noUpdateLeavesTheSidebarUnchanged() throws {
        let probe = Probe()
        let host = hostView(updateAvailable: false, probe: probe)
        defer { host.window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        let minX = try #require(probe.contentMinX)
        #expect(minX < 2, "content starts at \(minX); the update column should be absent")
        #expect(probe.clicks == 0)
    }

    @Test func updateAvailableInsertsASmallLeadingColumn() throws {
        let probe = Probe()
        let host = hostView(updateAvailable: true, probe: probe)
        defer { host.window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        let minX = try #require(probe.contentMinX)
        let column = SidebarUpdateColumnLayout.width(for: Self.theme)
        #expect(minX >= column - 1, "content starts at \(minX); expected the \(column)pt update column")
        #expect(minX <= column + 1)
    }

    @Test func debugSimulationForcesBothPublishedStates() {
        let updater = UpdaterViewModel()
        updater.developerForceUpdateAvailable(true)
        #expect(updater.updateAvailable)
        #expect(updater.availableVersion == "debug")
        updater.developerForceUpdateAvailable(false)
        #expect(!updater.updateAvailable)
        #expect(updater.availableVersion == nil)
        updater.applyDebugLaunchSimulation(
            arguments: ["osaurus", "-SimulateAppUpdateAvailable"], environment: [:])
        #expect(updater.updateAvailable)
        updater.applyDebugLaunchSimulation(
            arguments: ["osaurus", "-SimulateAppUpdateUnavailable"], environment: [:])
        #expect(!updater.updateAvailable)
        updater.applyDebugLaunchSimulation(
            arguments: ["osaurus"], environment: ["OSAURUS_SIMULATE_UPDATE_AVAILABLE": "1"])
        #expect(updater.updateAvailable)
    }

    private func hostView(updateAvailable: Bool, probe: Probe) -> (view: NSHostingView<AnyView>, window: NSWindow) {
        let root = AnyView(
            SidebarLeadingUpdateColumn(
                updateAvailable: updateAvailable,
                availableVersion: updateAvailable ? "1.2.3" : nil,
                totalWidth: 240,
                action: { probe.clicks += 1 }
            ) {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            probe.contentMinX = proxy.frame(in: .named("sidebarUpdateHost")).minX
                            probe.hostWidth = proxy.size.width
                        }
                        .onChange(of: proxy.frame(in: .named("sidebarUpdateHost")).minX) { _, x in
                            probe.contentMinX = x
                        }
                }
            }
            .coordinateSpace(name: "sidebarUpdateHost")
            .environment(\.theme, Self.theme)
            .frame(width: 240, height: 400)
        )
        let view = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 240, height: 400),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = view
        window.orderFrontRegardless()
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }
}
