//
//  SidebarUpdateColumnTests.swift
//  osaurusTests
//
//  The icon rail shows a compact update button only while an app update
//  is available. The button keeps the existing install action, and the
//  no-update state adds nothing.
//

import AppKit
import SwiftUI
import Testing

@testable import OsaurusCore

@MainActor
@Suite(.serialized)
struct SidebarUpdateColumnTests {
    private static let theme: ThemeProtocol = CustomizableTheme.dark()

    @Test func buttonIsRailSizedAndTallerThanARailIcon() {
        let width = RailUpdateButtonLayout.width(for: Self.theme)
        let height = RailUpdateButtonLayout.height(for: Self.theme)
        #expect(width == CGFloat(Self.theme.space.s32))
        #expect(height == CGFloat(Self.theme.space.s40))
        #expect(height > width)
        #expect(width <= ChatShellLayout.railWidth)
    }

    @Test func tooltipIncludesTheAvailableVersion() {
        #expect(RailUpdateButtonLayout.tooltip(availableVersion: nil) == "Install the latest update")
        #expect(RailUpdateButtonLayout.tooltip(availableVersion: "1.2.3").contains("v1.2.3"))
        #expect(RailUpdateButtonLayout.tooltip(availableVersion: "1.2.3").contains("Install the latest update"))
    }

    @Test func noUpdateLeavesTheRailUnchanged() throws {
        let host = hostView(updateAvailable: false)
        defer { host.window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        let height = host.view.fittingSize.height
        #expect(height < 2, "rail update host height is \(height); the button should be absent")
    }

    @Test func updateAvailableInsertsACompactRailButton() throws {
        let host = hostView(updateAvailable: true)
        defer { host.window.orderOut(nil) }
        host.view.layoutSubtreeIfNeeded()
        let size = host.view.fittingSize
        let width = RailUpdateButtonLayout.width(for: Self.theme)
        let height = RailUpdateButtonLayout.height(for: Self.theme)
        #expect(abs(size.width - width) <= 1, "button width is \(size.width); expected \(width)")
        #expect(abs(size.height - height) <= 1, "button height is \(size.height); expected \(height)")
        #expect(size.height > Self.theme.space.s32)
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

    private func hostView(updateAvailable: Bool) -> (view: NSHostingView<AnyView>, window: NSWindow) {
        let root = AnyView(
            Group {
                if updateAvailable {
                    RailUpdateButton(availableVersion: "1.2.3", action: {})
                }
            }
            .environment(\.theme, Self.theme)
        )
        let view = NSHostingView(rootView: root)
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 44, height: 80),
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
