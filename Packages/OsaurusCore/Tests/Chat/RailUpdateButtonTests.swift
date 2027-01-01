//
//  RailUpdateButtonTests.swift
//  osaurusTests
//
//  The icon rail shows a compact update button only while an app update
//  is available. With no update, the rail gains nothing.
//

import AppKit
import SwiftUI
import Testing

@testable import OsaurusCore

@MainActor
@Suite(.serialized)
struct RailUpdateButtonTests {
    private static let theme: ThemeProtocol = CustomizableTheme.dark()
    private static let railIconSide: CGFloat = 32

    @Test func buttonIsRailSizedAndTallerThanARailIcon() {
        let width = RailUpdateButtonLayout.width(for: Self.theme)
        let height = RailUpdateButtonLayout.height(for: Self.theme)
        #expect(width == Self.railIconSide)
        #expect(width <= ChatShellLayout.railWidth)
        #expect(height > Self.railIconSide)
        #expect(height <= Self.railIconSide * 1.5, "the button stays compact")
    }

    @Test func tooltipIncludesTheAvailableVersion() {
        let install = L("Install the latest update")
        #expect(RailUpdateButtonLayout.tooltip(availableVersion: nil) == install)
        #expect(RailUpdateButtonLayout.tooltip(availableVersion: "") == install)
        let tooltip = RailUpdateButtonLayout.tooltip(availableVersion: "1.2.3")
        #expect(tooltip.contains("v1.2.3"))
        #expect(tooltip.contains(install))
    }

    @Test func railFollowsTheUpdatersAvailability() async throws {
        let updater = UpdaterViewModel()
        updater.updateAvailable = false
        updater.availableVersion = nil
        let spacing = CGFloat(Self.theme.space.s8)
        let bare = Self.railIconSide
        let shown = bare + spacing + RailUpdateButtonLayout.height(for: Self.theme)

        let host = NSHostingView(
            rootView: VStack(spacing: spacing) {
                RailUpdateButtonObservingHost(updater: updater)
                Color.clear.frame(width: Self.railIconSide, height: Self.railIconSide)
            }
            .environment(\.theme, Self.theme)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -4000, y: -4000, width: 44, height: 120),
            styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.close() }

        func settledHeight(expecting expected: CGFloat) async throws -> CGFloat {
            for _ in 0..<40 {
                host.layoutSubtreeIfNeeded()
                if abs(host.fittingSize.height - expected) <= 1 { break }
                try await Task.sleep(for: .milliseconds(25))
            }
            return host.fittingSize.height
        }

        let before = try await settledHeight(expecting: bare)
        #expect(abs(before - bare) <= 1, "rail is \(before)pt tall with no update")

        updater.updateAvailable = true
        updater.availableVersion = "1.2.3"
        let during = try await settledHeight(expecting: shown)
        #expect(abs(during - shown) <= 1, "rail is \(during)pt tall with an update")
        #expect(abs(host.fittingSize.width - RailUpdateButtonLayout.width(for: Self.theme)) <= 1)

        updater.updateAvailable = false
        updater.availableVersion = nil
        let after = try await settledHeight(expecting: bare)
        #expect(abs(after - bare) <= 1, "rail is \(after)pt tall once the update clears")
    }

    #if DEBUG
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
            updater.developerForceUpdateAvailable(nil)
            #expect(updater.debugForcedUpdateAvailability == nil)
        }
    #endif
}
