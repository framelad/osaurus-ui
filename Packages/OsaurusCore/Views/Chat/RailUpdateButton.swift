//
//  RailUpdateButton.swift
//  osaurus
//
//  Compact update control on the main window's icon rail. Shown only while
//  an app update is available, just above the lower group of rail icons.
//  Same fill, icon, and install action as `SidebarUpdateButton`.
//

import SwiftUI

enum RailUpdateButtonLayout {
    /// Matches the other rail icons.
    static func width(for theme: ThemeProtocol) -> CGFloat { theme.space.s32 }
    /// A little taller than a normal 32pt rail icon, still sized to the rail.
    static func height(for theme: ThemeProtocol) -> CGFloat { theme.space.s40 }

    static func tooltip(availableVersion: String?) -> String {
        let install = L("Install the latest update")
        guard let availableVersion, !availableVersion.isEmpty else { return install }
        return "\(install) · v\(availableVersion)"
    }
}

/// Upright update button for the icon rail. Hidden by `RailUpdateButtonHost`
/// when no update is available.
struct RailUpdateButton: View {
    @Environment(\.theme) private var theme

    let availableVersion: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.circle.fill")
                .glyphSize(.medium, weight: .medium)
                .foregroundColor(
                    isHovering ? theme.action.primary.hover.foreground : theme.action.primary.default.foreground
                )
                .frame(
                    width: RailUpdateButtonLayout.width(for: theme),
                    height: RailUpdateButtonLayout.height(for: theme)
                )
                .background(
                    RoundedRectangle(cornerRadius: theme.radius.medium)
                        .fill(
                            isHovering
                                ? theme.action.primary.hover.background : theme.action.primary.default.background)
                )
                .contentShape(RoundedRectangle(cornerRadius: theme.radius.medium))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(theme.motion.quick) {
                isHovering = hovering
            }
        }
        .help(Text(verbatim: RailUpdateButtonLayout.tooltip(availableVersion: availableVersion)))
        .accessibilityLabel(Text("Update Available", bundle: .module))
        .accessibilityValue(availableVersion.map { Text(verbatim: "v\($0)") } ?? Text(verbatim: ""))
        .accessibilityIdentifier("rail.updateButton")
        .accessibilityAddTraits(.isButton)
    }
}

/// Observes the live updater and inserts `RailUpdateButton` on the icon
/// rail only while an update is available. Shows nothing otherwise.
struct RailUpdateButtonHost: View {
    var body: some View {
        if let updater = AppDelegate.shared?.updater {
            RailUpdateButtonObservingHost(updater: updater)
        }
    }
}

private struct RailUpdateButtonObservingHost: View {
    @ObservedObject var updater: UpdaterViewModel

    var body: some View {
        if updater.updateAvailable {
            RailUpdateButton(availableVersion: updater.availableVersion, action: updater.checkForUpdates)
        }
    }
}
