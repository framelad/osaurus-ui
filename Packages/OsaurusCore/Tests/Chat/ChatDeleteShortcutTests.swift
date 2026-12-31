//
//  ChatDeleteShortcutTests.swift
//  OsaurusCoreTests
//
//  ⇧⌘⌫ asks with the existing Delete Conversation dialog, leaves the
//  chat on Cancel, and on Delete moves to a remaining tab or a blank
//  chat. From the ⌘K palette it deletes the highlighted chat and keeps
//  the palette open on the refreshed results.
//

import Foundation
import Testing

@testable import OsaurusCore

@Suite(.serialized)
@MainActor
struct ChatDeleteShortcutTests {

    private func stored(_ title: String) -> ChatSessionData {
        let data = ChatSessionData(
            id: UUID(),
            title: title,
            turns: [ChatTurnData(role: .user, content: "\(title) question")],
            agentId: Agent.defaultId
        )
        ChatSessionsManager.shared.save(data)
        return data
    }

    private func withConfirmationRequired(_ body: () throws -> Void) rethrows {
        let previous = DeleteConfirmationPreference.shared.skip
        DeleteConfirmationPreference.shared.skip = false
        defer { DeleteConfirmationPreference.shared.skip = previous }
        try body()
    }

    private func dismissAlert(on window: ChatWindowState) {
        let scope = ThemedAlertScope.chat(window.windowId)
        if let request = ThemedAlertCenter.shared.active(for: scope) {
            request.onDismiss()
        }
    }

    @Test func shortcutAsks_cancelKeepsTheChat_deleteRemovesIt() async throws {
        try await ChatHistoryTestStorage.run {
            try withConfirmationRequired {
                let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
                defer {
                    dismissAlert(on: window)
                    window.cleanup()
                }
                let chat = stored("Keep or delete")
                defer { ChatSessionsManager.shared.delete(id: chat.id) }
                window.loadSession(chat)
                #expect(window.availableWindowShortcuts.contains(.deleteChat))

                window.requestDeleteChatFromShortcut()
                let first = try #require(ThemedAlertCenter.shared.active(for: .chat(window.windowId)))
                #expect(first.title == "Delete Conversation?")
                #expect(ChatSessionsManager.shared.session(for: chat.id) != nil)

                first.buttons.first { $0.role == .cancel }?.action()
                first.onDismiss()
                #expect(ThemedAlertCenter.shared.active(for: .chat(window.windowId)) == nil)
                #expect(window.session.sessionId == chat.id)
                #expect(ChatSessionsManager.shared.session(for: chat.id) != nil)

                window.requestDeleteChatFromShortcut()
                let second = try #require(ThemedAlertCenter.shared.active(for: .chat(window.windowId)))
                second.buttons.first { $0.role == .destructive }?.action()
                second.onDismiss()
                #expect(ChatSessionsManager.shared.session(for: chat.id) == nil)
                #expect(window.session.sessionId == nil)
                #expect(window.session.turns.isEmpty, "the last chat leaves a blank one")
            }
        }
    }

    @Test func deletingTheOpenChatMovesToARemainingTab() async throws {
        try await ChatHistoryTestStorage.run {
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer {
                dismissAlert(on: window)
                window.cleanup()
            }
            let first = stored("Stay")
            let second = stored("Gone")
            defer {
                ChatSessionsManager.shared.delete(id: first.id)
                ChatSessionsManager.shared.delete(id: second.id)
            }
            window.loadSession(first)
            window.openSessionInNewTab(second)
            #expect(window.session.sessionId == second.id)
            #expect(window.stripTabs.count == 2)

            window.performChatDeletion(id: second.id, keepingPalette: false)
            #expect(ChatSessionsManager.shared.session(for: second.id) == nil)
            #expect(window.session.sessionId == first.id)
            #expect(window.stripTabs.count == 1)
        }
    }

    @Test func paletteDeleteAsks_cancelKeepsPalette_confirmRefreshes() async throws {
        try await ChatHistoryTestStorage.run {
            try withConfirmationRequired {
                let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
                defer {
                    dismissAlert(on: window)
                    window.cleanup()
                }
                let marker = "Del\(UUID().uuidString.prefix(8))"
                let keep = stored("\(marker) keep")
                let drop = stored("\(marker) drop")
                defer {
                    ChatSessionsManager.shared.delete(id: keep.id)
                    ChatSessionsManager.shared.delete(id: drop.id)
                }

                window.showCommandPalette()
                let controller = CommandPaletteController()
                controller.start(in: window, window: nil)
                defer { controller.stop() }
                controller.query = marker
                let chats = controller.items.compactMap { item -> CommandPaletteModel.Chat? in
                    if case .chat(let chat) = item { return chat }
                    return nil
                }
                #expect(Set(chats.map(\.id)) == [keep.id, drop.id])

                if controller.highlightedId != "chat:\(drop.id.uuidString)" {
                    controller.move(by: 1)
                }
                #expect(window.chatDeleteTarget()?.id == drop.id)

                window.requestDeleteChatFromShortcut()
                #expect(window.isCommandPalettePresented)
                let asked = try #require(ThemedAlertCenter.shared.active(for: .chat(window.windowId)))
                asked.buttons.first { $0.role == .cancel }?.action()
                asked.onDismiss()
                #expect(window.isCommandPalettePresented)
                #expect(ChatSessionsManager.shared.session(for: drop.id) != nil)
                #expect(controller.items.contains { $0.id == "chat:\(drop.id.uuidString)" })

                window.requestDeleteChatFromShortcut()
                let again = try #require(ThemedAlertCenter.shared.active(for: .chat(window.windowId)))
                again.buttons.first { $0.role == .destructive }?.action()
                again.onDismiss()
                #expect(window.isCommandPalettePresented)
                #expect(ChatSessionsManager.shared.session(for: drop.id) == nil)
                #expect(!controller.items.contains { $0.id == "chat:\(drop.id.uuidString)" })
                #expect(controller.items.contains { $0.id == "chat:\(keep.id.uuidString)" })
            }
        }
    }

    @Test func paletteOffersDeleteChat() async throws {
        try await ChatHistoryTestStorage.run {
            let window = ChatWindowState(windowId: UUID(), agentId: Agent.defaultId)
            defer { window.cleanup() }
            let chat = stored("Listed")
            defer { ChatSessionsManager.shared.delete(id: chat.id) }
            window.loadSession(chat)
            let actions = window.commandPaletteActions()
            #expect(actions.contains { $0.command.id == AppShortcut.deleteChat.rawValue })
        }
    }
}
